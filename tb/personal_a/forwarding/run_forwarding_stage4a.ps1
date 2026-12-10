param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit sources first; worktree must be clean'}
$rtl=@(
'rtl/common/pc_if_controller.v','rtl/common/pipeline_control_unit.v','rtl/memory_cache/icache_if_adapter.v','rtl/memory_cache/icache_2way_latency.v',
'rtl/fpga/imem_bram.v','rtl/fpga/pipeline_cpu_fpga.v','tb/pipeline_cpu/v09_commit_scoreboard.v',
'rtl/common/if_id_reg.v','rtl/common/id_ex_reg.v','rtl/common/ex_mem_reg.v','rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v','rtl/common/load_store_decode_b25.v','rtl/common/regfile.v','rtl/common/forwarding_unit.v','rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v','rtl/memory_cache/dmem_latency.v','rtl/alu_branch/alu.v','rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v','rtl_test_only/mdu_decode_v08.v','rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
 'tb/personal_a/forwarding/tb_a_forwarding_isa45.v')
$files=@($rtl | ForEach-Object {(Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path})
$rom=Join-Path $Repo 'tb/personal_a/programs/v09_isa45_full.mem'
$gold=Join-Path $Repo 'tb/personal_a/golden_v09_isa45.csv'
$retire=Join-Path $PSScriptRoot 'golden_isa45_retire.csv'
$hashFiles=$files+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),$rom,$gold,$retire,$PSCommandPath)
foreach($tool in @('xvlog','xelab','xsim')){if(!(Test-Path -LiteralPath (Join-Path $VivadoBin "$tool.bat"))){throw "Missing $tool"}}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_forwarding_stage4a_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short --branch | Set-Content (Join-Path $run 'git_status.txt')
$hashes=@($hashFiles | ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$hashes | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
foreach($f in @($rom,$gold,$retire)){Copy-Item -LiteralPath $f -Destination $run}
$g=@(Import-Csv (Join-Path $run 'golden_v09_isa45.csv'))
$r=@(Import-Csv (Join-Path $run 'golden_isa45_retire.csv'))
if($r.Count -ne 77 -or $g.Count -ne 79){throw 'Golden count mismatch'}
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
try {
    foreach($mode in 1,0){
        $dir=Join-Path $run "mode$mode"
        New-Item -ItemType Directory -Path $dir | Out-Null
        Copy-Item -LiteralPath (Join-Path $run 'v09_isa45_full.mem') -Destination $dir
        Push-Location -LiteralPath $dir
        try {
            $inc=@();foreach($d in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $d))}
            Invoke-XTool 'xvlog' (@('-sv')+$inc+$files) 'compile.console.txt'
            Invoke-XTool 'xelab' @('tb_a_forwarding_isa45','-s','fwd4_sim','-timescale','1ns/1ps','-generic_top',('"MODE={0}"' -f $mode)) 'elab.txt'
            Invoke-XTool 'xsim' @('fwd4_sim','-runall') 'sim.txt'
            $txt=Get-Content -LiteralPath 'sim.txt' -Raw
            if($txt -notmatch '(?m)^ALL TESTS PASSED \(V0\.9 FPGA CPU ISA45 instruction regression; load-use directed coverage separate\)\s*$'){throw "Missing ISA45 PASS mode=$mode"}
            if($txt -notmatch '(?m)^V09 ISA45 RESULT TYPES=45/45 WB=59/59 STORE=5/5 BR=15/15 REDIRECT=9 MDU=7/7 DMEM=13/13 LOAD_USE=\d+ CACHE_HIT=\d+ CACHE_MISS=\d+ OTHER_ERRORS=0 SB_ERRORS=0\s*$'){throw "ISA45 count mismatch mode=$mode"}
            $actual=@(Import-Csv 'isa45_events.csv')
            foreach($type in 'WB','STORE','BR'){
                $a=@($actual | Where-Object {$_.event -eq $type});$b=@($g | Where-Object {$_.event -eq $type})
                if($a.Count -ne $b.Count){throw "$type count mismatch mode=$mode"}
                for($i=0;$i -lt $b.Count;$i++){
                    if($a[$i].pc -ne $b[$i].pc -or $a[$i].field1 -ne $b[$i].field1 -or $a[$i].field2 -ne $b[$i].field2){throw "$type golden mismatch mode=$mode index=$i"}
                }
            }
            if($actual.Count -ne $g.Count){throw 'Unexpected extra architectural event'}
            $rr=@([regex]::Matches($txt,"(?m)^FWD4 RETIRE MODE=$mode INDEX=(\d+) PC=([0-9a-fA-F]{8}) CYCLE=(\d+)\s*$"))
            if($rr.Count -ne 77){throw 'Retirement trace count mismatch'}
            $last=0
            for($i=0;$i -lt 77;$i++){
                $v=$rr[$i].Groups
                if([int]$v[1].Value -ne $i -or $v[2].Value -ne $r[$i].PC -or [int]$v[3].Value -le $last){throw "Retirement trace mismatch mode=$mode index=$i"}
                $last=[int]$v[3].Value
            }
            $m=@([regex]::Matches($txt,"(?m)^FWD4 RESULT MODE=$mode RETIRED=77 CYCLES=(\d+) RAW_STALL=(\d+) LOAD_BUBBLE=(\d+) OVERLAP=(\d+) MEM_HOLD=(\d+) MDU_HOLD=(\d+) IF_HOLD=(\d+) FWD_MEM=(\d+) FWD_WB=(\d+) SHADOW=(\d+) CACHE_HIT=(\d+) CACHE_MISS=(\d+) REFILL_WORDS=(\d+) BACKING=(\d+)\s*$"))
            if($m.Count -ne 1){throw 'Missing or repeated performance result'}
            $v=$m[0].Groups
            if([int]$v[1].Value -ne $last){throw 'Cycle boundary mismatch'}
            if($mode -eq 1 -and [int]$v[2].Value -ne 0){throw 'ON interlock unexpectedly active'}
            if($mode -eq 0 -and ([int]$v[8].Value -ne 0 -or [int]$v[9].Value -ne 0 -or [int]$v[10].Value -ne 0)){throw 'OFF forwarding unexpectedly active'}
            $warnings=@(Select-String -Path 'compile.console.txt','elab.txt','sim.txt' -Pattern 'WARNING:').Count
            $results += [pscustomobject]@{Mode=$mode;Instructions=77;WB=59;Store=5;Branch=15;Cycles=$last;CPI=[math]::Round($last/77,4);RawStall=[int]$v[2].Value;LoadBubble=[int]$v[3].Value;Overlap=[int]$v[4].Value;MemHold=[int]$v[5].Value;MduHold=[int]$v[6].Value;IfHold=[int]$v[7].Value;FwdMem=[int]$v[8].Value;FwdWb=[int]$v[9].Value;Shadow=[int]$v[10].Value;CacheHit=[int]$v[11].Value;CacheMiss=[int]$v[12].Value;RefillWords=[int]$v[13].Value;Backing=[int]$v[14].Value;Warnings=$warnings;Status='PASS'}
            Write-Host "FWD4 MODE=$mode VERIFIED PASS RETIRED=77 WB=59 STORE=5 BR=15 WARNINGS=$warnings"
        } finally {Pop-Location}
    }
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw 'Source changed during run'}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')
    $on=$results | Where-Object Mode -eq 1;$off=$results | Where-Object Mode -eq 0
    $comparison=[pscustomobject]@{Workload='ISA45_full_cache';Instructions=77;OnCycles=$on.Cycles;OffCycles=$off.Cycles;Saved=$off.Cycles-$on.Cycles;Speedup=[math]::Round($off.Cycles/$on.Cycles,4);CycleReductionPct=[math]::Round(100*($off.Cycles-$on.Cycles)/$off.Cycles,2)}
    $comparison | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'comparison.csv')
    $results | Format-List | Out-Host
    $comparison | Format-Table -AutoSize | Out-Host
    Write-Host 'FWD STAGE4A VERIFIED PASS MODES=2/2 TYPES=45/45 EACH RETIRED=154 WB=118 STORE=10 BR=30 ERRORS=0'
} finally {Write-Host "Evidence: $run"}
