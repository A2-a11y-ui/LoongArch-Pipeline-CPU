param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit stage2 sources; worktree must be clean'}
$rtl=@(
'rtl/common/if_id_reg.v','rtl/common/id_ex_reg.v','rtl/common/ex_mem_reg.v','rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v','rtl/common/load_store_decode_b25.v','rtl/common/regfile.v','rtl/common/forwarding_unit.v','rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v','rtl/memory_cache/dmem_latency.v','rtl/alu_branch/alu.v','rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v','rtl_test_only/mdu_decode_v08.v','rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
 'tb/personal_a/forwarding/tb_a_forwarding_complex.v')
$files=@($rtl | ForEach-Object { (Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path })
$hashFiles=$files + @((Join-Path $Repo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'golden_complex.csv'),$PSCommandPath)
foreach($tool in @('xvlog','xelab','xsim')){if(!(Test-Path -LiteralPath (Join-Path $VivadoBin "$tool.bat"))){throw "Missing $tool"}}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_forwarding_stage2_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short --branch | Set-Content (Join-Path $run 'git_status.txt')
$hashes=@($hashFiles | ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$hashes | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'golden_complex.csv') -Destination $run
$gold=@(Import-Csv (Join-Path $run 'golden_complex.csv'))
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
    foreach($case in 3,4,5){
        $snap="fwd2_case$case"
        Invoke-XTool 'xelab' @('tb_a_forwarding_complex','-s',$snap,'-timescale','1ns/1ps','-generic_top',('"CASE_ID={0}"' -f $case)) "$snap.elab.txt"
        Invoke-XTool 'xsim' @($snap,'-runall') "$snap.sim.txt"
        $text=Get-Content -LiteralPath "$snap.sim.txt" -Raw
        $g=@($gold | Where-Object {$_.Case -eq "$case" -and $_.WBValid -eq '1'})
        $inst=@($gold | Where-Object {$_.Case -eq "$case" -and $_.Executed -eq '1'}).Count
        foreach($mode in 1,0){
            $wb=@([regex]::Matches($text,"(?m)^FWD2 WB CASE=$case MODE=$mode PC=([0-9a-fA-F]{8}) RD=(\d+) DATA=([0-9a-fA-F]{8}) CYCLE=(\d+)\s*$"))
            if($wb.Count -ne $g.Count){throw "WB count mismatch case=$case mode=$mode"}
            for($i=0;$i -lt $g.Count;$i++){
                if($wb[$i].Groups[1].Value -ne $g[$i].PC -or [int]$wb[$i].Groups[2].Value -ne [int]$g[$i].Rd -or $wb[$i].Groups[3].Value -ne $g[$i].ExpectedWBData){throw "CSV golden mismatch case=$case mode=$mode index=$i"}
            }
            $m=@([regex]::Matches($text,"(?m)^FWD2 RESULT CASE=$case MODE=$mode INST=(\d+) WB=(\d+) CYCLES=(\d+) RAW_STALL=(\d+) LOAD_BUBBLE=(\d+) OVERLAP=(\d+) MEM_HOLD=(\d+) MDU_HOLD=(\d+) FWD_MEM=(\d+) FWD_WB=(\d+) SHADOW=(\d+) REQ=(\d+) RESP=(\d+) STORE=(\d+) BR=(\d+) REDIRECT=(\d+) WRONG_ID=(\d+) MSTART=(\d+) MRESULT=(\d+) ERRORS=0\s*$"))
            if($m.Count -ne 1){throw "Missing or repeated result case=$case mode=$mode"}
            $v=@(1..19 | ForEach-Object {[int]$m[0].Groups[$_].Value})
            if($v[0] -ne $inst -or $v[1] -ne $g.Count -or $v[2] -le 0 -or $v[2] -ne [int]$wb[-1].Groups[4].Value){throw "Bad instruction/WB/cycle count"}
            $wantMem=if($case -eq 3){4}else{0}
            $wantStore=if($case -eq 3){2}else{0}
            $wantBr=if($case -eq 4){3}else{0}
            $wantRed=if($case -eq 4){2}else{0}
            $wantMdu=if($case -eq 5){4}else{0}
            if($v[11] -ne $wantMem -or $v[12] -ne $wantMem -or $v[13] -ne $wantStore -or $v[14] -ne $wantBr -or $v[15] -ne $wantRed -or $v[16] -ne $wantRed -or $v[17] -ne $wantMdu -or $v[18] -ne $wantMdu){throw "Transaction counts mismatch"}
            if($mode -eq 0 -and ($v[3] -eq 0 -or $v[8] -ne 0 -or $v[9] -ne 0 -or $v[10] -ne 0)){throw 'OFF mode invalid'}
            if($mode -eq 1 -and $v[3] -ne 0){throw 'ON interlock active'}
            if($v[5] -gt $v[3] -or $v[5] -gt $v[4]){throw 'Invalid stall overlap'}
            if($case -eq 3 -and ($v[4] -lt 2 -or $v[6] -eq 0 -or ($mode -eq 1 -and $v[10] -eq 0))){throw 'Missing load/shadow coverage'}
            if($case -eq 5 -and $v[7] -eq 0){throw 'Missing MDU hold coverage'}
            $results += [pscustomobject]@{Case=$case;Workload=@('memory_shadow','branch_flush','mdu_dependencies')[$case-3];Mode=$mode;Instructions=$v[0];WB=$v[1];Cycles=$v[2];CPI=[math]::Round($v[2]/$v[0],4);RawStall=$v[3];LoadBubble=$v[4];Overlap=$v[5];MemHold=$v[6];MduHold=$v[7];FwdMem=$v[8];FwdWb=$v[9];Shadow=$v[10];Req=$v[11];Resp=$v[12];Store=$v[13];Branch=$v[14];Redirect=$v[15];WrongId=$v[16];MduStart=$v[17];MduResult=$v[18];Status='PASS'}
        }
        if($text -notmatch "(?m)^FWD2 CASE=$case VERIFIED PASS\s*$"){throw "Missing CASE PASS $case"}
    }
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw 'Source changed during run'}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 'summary.csv'
    $comparisons=@(foreach($case in 3,4,5){
        $on=$results | Where-Object {$_.Case -eq $case -and $_.Mode -eq 1}
        $off=$results | Where-Object {$_.Case -eq $case -and $_.Mode -eq 0}
        [pscustomobject]@{Case=$case;Workload=$on.Workload;OnCycles=$on.Cycles;OffCycles=$off.Cycles;Saved=$off.Cycles-$on.Cycles;Speedup=[math]::Round($off.Cycles/$on.Cycles,4);CycleReductionPct=[math]::Round(100*($off.Cycles-$on.Cycles)/$off.Cycles,2)}
    })
    $comparisons | Export-Csv -NoTypeInformation -Encoding UTF8 'comparison.csv'
    $results | Format-List | Out-Host
    $comparisons | Format-Table -AutoSize | Out-Host
    $warnings=@(Select-String -Path @((Get-ChildItem -File -Filter '*.txt' | Where-Object {$_.Name -match '(compile\.console|\.elab|\.sim)\.txt$'}).FullName) -Pattern 'WARNING:').Count
    Write-Host "WARNING COUNT=$warnings"
    Write-Host 'FWD STAGE2 VERIFIED PASS CASES=3/3 MODES=6/6 INST=54 WB=44 STORE=4 BR=6 REDIRECT=4 DMEM_REQ=8 DMEM_RESP=8 MDU_START=8 MDU_RESULT=8 ERRORS=0'
} finally {Pop-Location; Write-Host "Evidence: $run"}
