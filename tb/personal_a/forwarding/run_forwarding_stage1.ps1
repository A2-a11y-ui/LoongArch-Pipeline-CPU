param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit stage1 sources; worktree must be clean'}
$rtl=@(
'rtl/common/if_id_reg.v','rtl/common/id_ex_reg.v','rtl/common/ex_mem_reg.v','rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v','rtl/common/load_store_decode_b25.v','rtl/common/regfile.v','rtl/common/forwarding_unit.v','rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v','rtl/memory_cache/dmem_latency.v','rtl/alu_branch/alu.v','rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v','rtl_test_only/mdu_decode_v08.v','rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
 'tb/personal_a/forwarding/tb_a_forwarding_stream.v')
$files=@($rtl | ForEach-Object { (Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path })
$hashFiles=$files + @((Join-Path $Repo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'golden_stream.csv'),$PSCommandPath)
foreach($tool in @('xvlog','xelab','xsim')){if(!(Test-Path -LiteralPath (Join-Path $VivadoBin "$tool.bat"))){throw "Missing $tool"}}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_forwarding_stage1_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short --branch | Set-Content (Join-Path $run 'git_status.txt')
$hashes=@($hashFiles | ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$hashes | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'golden_stream.csv') -Destination $run
$gold=@(Import-Csv (Join-Path $run 'golden_stream.csv'))
function Invoke-XTool([string]$Tool,[string[]]$Arguments,[string]$Log){
    $old=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        & (Join-Path $VivadoBin "$Tool.bat") @Arguments 2>&1 | ForEach-Object {$_.ToString()} | Tee-Object -FilePath $Log | ForEach-Object {Write-Host $_}
        $code=$LASTEXITCODE
    } finally {$ErrorActionPreference=$old}
    if($code -ne 0){throw "$Tool exit=$code; see $Log"}
    if((Get-Content -LiteralPath $Log -Raw) -match '(?im)^\s*(ERROR:|FATAL\b|FAIL\b)'){throw "$Tool error marker; see $Log"}
}
$results=@()
Push-Location -LiteralPath $run
try {
    $inc=@()
    foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
    Invoke-XTool 'xvlog' (@('-sv')+$inc+$files) 'compile.console.txt'
    foreach($case in 0,1,2){
        $snap="fwd_case$case"
        Invoke-XTool 'xelab' @('tb_a_forwarding_stream','-s',$snap,'-timescale','1ns/1ps','-generic_top',('"CASE_ID={0}"' -f $case)) "$snap.elab.txt"
        Invoke-XTool 'xsim' @($snap,'-runall') "$snap.sim.txt"
        $text=Get-Content -LiteralPath "$snap.sim.txt" -Raw
        $g=@($gold | Where-Object {$_.Case -eq "$case" -and $_.WBValid -eq '1'})
        $cycles=@{}
        foreach($mode in 1,0){
            $wb=@([regex]::Matches($text,"(?m)^FWD WB CASE=$case MODE=$mode PC=([0-9a-fA-F]{8}) RD=(\d+) DATA=([0-9a-fA-F]{8}) CYCLE=(\d+)\s*$"))
            if($wb.Count -ne $g.Count){throw "WB count mismatch case=$case mode=$mode"}
            for($i=0;$i -lt $g.Count;$i++){
                if($wb[$i].Groups[1].Value -ne $g[$i].PC -or [int]$wb[$i].Groups[2].Value -ne [int]$g[$i].Rd -or $wb[$i].Groups[3].Value -ne $g[$i].ExpectedWBData){throw "CSV golden mismatch case=$case mode=$mode index=$i"}
            }
            $m=@([regex]::Matches($text,"(?m)^FWD RESULT CASE=$case MODE=$mode INST=(\d+) WB=(\d+) CYCLES=(\d+) RAW_STALL=(\d+) FWD_MEM_OPS=(\d+) FWD_WB_OPS=(\d+) WB_ID_OPS=(\d+) RAW_DIAG=(\d+) ERRORS=0\s*$"))
            if($m.Count -ne 1){throw "Missing or repeated result case=$case mode=$mode"}
            $v=$m[0].Groups
            $wantStall=if($mode -eq 1){0}else{@(0,30,17)[$case]}
            if([int]$v[1].Value -ne 16 -or [int]$v[2].Value -ne $g.Count -or [int]$v[3].Value -ne (20+$wantStall) -or [int]$v[4].Value -ne $wantStall){throw "Unexpected result case=$case mode=$mode"}
            $cy=[int]$v[3].Value; $cycles[$mode]=$cy
            $results += [pscustomobject]@{Case=$case;Workload=@('independent','raw_chain','mixed')[$case];Mode=$mode;Instructions=16;WB=$g.Count;Cycles=$cy;CPI=[math]::Round($cy/16,4);RawStall=[int]$v[4].Value;FwdMemOperands=[int]$v[5].Value;FwdWbOperands=[int]$v[6].Value;WbIdOperands=[int]$v[7].Value;RawDiagnostic=[int]$v[8].Value;Status='PASS'}
        }
        $saved=$cycles[0]-$cycles[1]
        if($text -notmatch "(?m)^FWD STREAM CASE=$case VERIFIED PASS ON=$($cycles[1]) OFF=$($cycles[0]) SAVED=$saved\s*$"){throw "Missing comparison PASS case=$case"}
    }
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw 'Source changed during run'}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 'summary.csv'
    $comparisons=@(foreach($case in 0,1,2){
        $on=$results | Where-Object {$_.Case -eq $case -and $_.Mode -eq 1}
        $off=$results | Where-Object {$_.Case -eq $case -and $_.Mode -eq 0}
        [pscustomobject]@{Case=$case;Workload=$on.Workload;OnCycles=$on.Cycles;OffCycles=$off.Cycles;Saved=$off.Cycles-$on.Cycles;Speedup=[math]::Round($off.Cycles/$on.Cycles,4);CycleReductionPct=[math]::Round(100*($off.Cycles-$on.Cycles)/$off.Cycles,2)}
    })
    $comparisons | Export-Csv -NoTypeInformation -Encoding UTF8 'comparison.csv'
    $results | Format-Table -AutoSize | Out-Host
    $comparisons | Format-Table -AutoSize | Out-Host
    $warnings=@(Select-String -Path @((Get-ChildItem -File -Filter '*.txt' | Where-Object {$_.Name -match '(compile\.console|\.elab|\.sim)\.txt$'}).FullName) -Pattern 'WARNING:').Count
    Write-Host "WARNING COUNT=$warnings"
    Write-Host 'FWD STAGE1 VERIFIED PASS CASES=3/3 MODES=6/6 INST=96 WB=94 ERRORS=0'
} finally {Pop-Location; Write-Host "Evidence: $run"}
