param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage4Evidence='D:\CPU_Project\review_evidence\a_forwarding_stage4a_20261210_092950_718',
    [string]$Part='xc7a35tcsg324-1'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$Stage4Evidence=(Resolve-Path -LiteralPath $Stage4Evidence).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit files first; worktree must be clean'}
$priorHead=(Get-Content -LiteralPath (Join-Path $Stage4Evidence 'git_head.txt') -Raw).Trim()
& git -C $Repo merge-base --is-ancestor $priorHead $head
if($LASTEXITCODE -ne 0){throw 'Stage4 evidence HEAD is not an ancestor of current HEAD'}
$prior=@(Import-Csv -LiteralPath (Join-Path $Stage4Evidence 'sources.csv'))
$comp=@(Import-Csv -LiteralPath (Join-Path $Stage4Evidence 'summary.csv'))
if($comp.Count -ne 2 -or @($comp | Where-Object {$_.Status -ne 'PASS' -or [int]$_.Instructions -ne 77}).Count -ne 0 -or @($comp.Mode | Sort-Object -Unique).Count -ne 2){throw 'Stage4 PASS evidence incomplete'}
$rtl=@(
'rtl/common/pc_if_controller.v',
'rtl/common/pipeline_control_unit.v',
'rtl/memory_cache/icache_if_adapter.v',
'rtl/memory_cache/icache_2way_latency.v',
'rtl/fpga/imem_bram.v',
'rtl/fpga/pipeline_cpu_fpga.v',
'rtl/common/if_id_reg.v',
'rtl/common/id_ex_reg.v',
'rtl/common/ex_mem_reg.v',
'rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v',
'rtl/common/load_store_decode_b25.v',
'rtl/common/regfile.v',
'rtl/common/forwarding_unit.v',
'rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v',
'rtl/memory_cache/dmem_latency.v',
'rtl/alu_branch/alu.v',
'rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v',
'rtl_test_only/mdu_decode_v08.v',
'rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
'rtl/common/cpu_defs.vh','tb/personal_a/programs/v09_isa45_full.mem')
$verified=@()
foreach($rel in $rtl){
    $full=(Resolve-Path -LiteralPath (Join-Path $Repo $rel)).Path
    $old=@($prior | Where-Object {$_.File -eq $full})
    $hash=(Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash
    if($old.Count -ne 1 -or $old[0].SHA256 -ne $hash){throw "Stage4 source hash mismatch or missing: $rel"}
    $verified += [pscustomobject]@{File=$full;SHA256=$hash}
}
$tcl=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'synth_forwarding_stage5.tcl')).Path
foreach($f in @($tcl,$PSCommandPath)){
    $verified += [pscustomobject]@{File=$f;SHA256=(Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash}
}
$vivado=Join-Path $VivadoBin 'vivado.bat'
if(!(Test-Path -LiteralPath $vivado)){throw "Vivado not found: $vivado"}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_forwarding_stage5_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
$priorHead | Set-Content (Join-Path $run 'stage4_head.txt')
$Stage4Evidence | Set-Content (Join-Path $run 'stage4_evidence.txt')
& git -C $Repo status --short --branch | Set-Content (Join-Path $run 'git_status.txt')
$verified | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
$rows=@()
try{
    foreach($mode in 1,0){
        $dir=Join-Path $run "mode$mode"
        New-Item -ItemType Directory -Path $dir | Out-Null
        $rom=Join-Path $Repo 'tb/personal_a/programs/v09_isa45_full.mem'
        Copy-Item -LiteralPath $rom -Destination $dir
        if((Get-FileHash -LiteralPath (Join-Path $dir 'v09_isa45_full.mem') -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash){throw 'Copied ROM hash mismatch'}
        Push-Location -LiteralPath $dir
        try{
            $oldPref=$ErrorActionPreference
            try{
                $ErrorActionPreference='Continue'
                & $vivado -mode batch -source $tcl -notrace -tclargs $Repo "$mode" $Part 2>&1 | ForEach-Object {$_.ToString()} | Tee-Object -FilePath 'flow.console.txt' | ForEach-Object {Write-Host $_}
                $code=$LASTEXITCODE
            } finally {$ErrorActionPreference=$oldPref}
            if($code -ne 0){throw "Vivado exit=$code mode=$mode"}
            $log=Get-Content -LiteralPath 'flow.console.txt' -Raw
            if($log -match '(?im)^\s*ERROR:' -or $log -notmatch "(?m)^FWD5 FLOW COMPLETE MODE=$mode PART=$Part\s*$"){throw "Flow error or completion marker missing mode=$mode"}
            foreach($name in @('synth.dcp','routed.dcp','route_status.rpt','routed_drc.rpt','synth_utilization.rpt','routed_utilization.rpt','routed_timing_summary.rpt','metrics.csv')){
                if(!(Test-Path -LiteralPath $name)){throw "Missing report: $name"}
            }
            $m=@(Import-Csv -LiteralPath 'metrics.csv')
            if($m.Count -ne 2 -or @($m|Where-Object {$_.Mode -ne "$mode" -or $_.Part -ne $Part}).Count -ne 0 -or @($m|Where-Object Stage -eq 'synth').Count -ne 1 -or @($m|Where-Object Stage -eq 'routed').Count -ne 1){throw 'Metric rows invalid'}
            $rows += $m
        } finally {Pop-Location}
    }
    foreach($h in $verified){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw "Input changed: $($h.File)"}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $rows | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')
    $rows | Format-Table -AutoSize | Out-Host
    Write-Host 'FWD STAGE5 FLOW COMPLETE MODES=2/2; REVIEW ROUTE STATUS, UTILIZATION AND TIMING REPORTS'
} finally {Write-Host "Evidence: $run"}
