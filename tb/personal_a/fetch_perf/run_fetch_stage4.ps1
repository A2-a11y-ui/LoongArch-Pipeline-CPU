param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage2Evidence='D:\CPU_Project\review_evidence\a_fetch_stage2_20261210_124849_828',
    [string]$Stage3Evidence='D:\CPU_Project\review_evidence\a_fetch_stage3_20261210_130307_263',
    [string]$Part='xc7a35tcsg324-1'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$Stage2Evidence=(Resolve-Path -LiteralPath $Stage2Evidence).Path
$Stage3Evidence=(Resolve-Path -LiteralPath $Stage3Evidence).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit scripts first; worktree must be clean'}
foreach($ev in @($Stage2Evidence,$Stage3Evidence)){
    $h=(Get-Content -LiteralPath (Join-Path $ev 'git_head.txt') -Raw).Trim()
    & git -C $Repo merge-base --is-ancestor $h $head
    if($LASTEXITCODE -ne 0){throw "Evidence HEAD not ancestor: $ev"}
}
$s2=@(Import-Csv (Join-Path $Stage2Evidence 'summary.csv'))
$s3=@(Import-Csv (Join-Path $Stage3Evidence 'summary.csv'))
$groups=@('G00','G01','G10','G11')
if($s2.Count -ne 4 -or $s3.Count -ne 12){throw 'Incomplete simulation summaries'}
$expected=@{'ISA45'= @(836,836,696,685);'P08_raw_loop'=@(747,747,545,417);'P09_array_sum'=@(872,872,713,635);'P10_mixed_loop'=@(801,801,694,634)}
$inst=@{'ISA45'=77;'P08_raw_loop'=197;'P09_array_sum'=136;'P10_mixed_loop'=97}
$sim=@()
foreach($w in @('ISA45','P08_raw_loop','P09_array_sum','P10_mixed_loop')){
    for($i=0;$i -lt 4;$i++){
        $g=$groups[$i]
        if($w -eq 'ISA45'){$r=@($s2|Where-Object Group -eq $g)}else{$r=@($s3|Where-Object {$_.Group -eq $g -and $_.Workload -eq $w})}
        if($r.Count -ne 1 -or $r[0].Status -ne 'PASS' -or [int]$r[0].Instructions -ne $inst[$w] -or [int]$r[0].Cycles -ne $expected[$w][$i] -or [int]$r[0].Warnings -ne 0){throw "Simulation evidence mismatch $w $g"}
        $sim += [pscustomobject]@{Workload=$w;Group=$g;Instructions=[int]$r[0].Instructions;Cycles=[int]$r[0].Cycles;CPI=[double]$r[0].CPI;TimeAt100MHzUs=([int]$r[0].Cycles/100.0)}
    }
}
$rtl=@(
    'rtl/common/pc_if_controller.v',
    'rtl/common/pipeline_control_unit.v',
    'rtl/memory_cache/icache_if_adapter.v',
    'rtl/memory_cache/icache_2way_latency.v',
    'rtl/fpga/imem_bram.v',
    'rtl_test_only/pipeline_cpu_fpga_fetch_a.v',
    'rtl_test_only/icache_if_adapter_fast_a.v',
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
    'rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v'
)
$prior2=@(Import-Csv (Join-Path $Stage2Evidence 'sources.csv'))
$prior3=@(Import-Csv (Join-Path $Stage3Evidence 'sources.csv'))
$verified=@()
foreach($rel in $rtl+@('rtl/common/cpu_defs.vh','tb/personal_a/programs/v09_isa45_full.mem')){
    $full=(Resolve-Path -LiteralPath (Join-Path $Repo $rel)).Path
    $hash=(Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash
    $old=@($prior2|Where-Object File -eq $full)
    if($old.Count -ne 1 -or $old[0].SHA256 -ne $hash){throw "Stage2 source mismatch: $rel"}
    if($rel -notlike '*.mem'){
        $old=@($prior3|Where-Object File -eq $full)
        if($old.Count -ne 1 -or $old[0].SHA256 -ne $hash){throw "Stage3 source mismatch: $rel"}
    }
    $verified += [pscustomobject]@{File=$full;SHA256=$hash}
}
$tcl=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'synth_fetch_stage4.tcl')).Path
foreach($f in @($tcl,$PSCommandPath)){$verified += [pscustomobject]@{File=$f;SHA256=(Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash}}
$vivado=Join-Path $VivadoBin 'vivado.bat'
if(!(Test-Path -LiteralPath $vivado)){throw 'Vivado missing'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_fetch_stage4_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run|Out-Null
$head|Set-Content (Join-Path $run 'git_head.txt')
$Stage2Evidence|Set-Content (Join-Path $run 'stage2_evidence.txt')
$Stage3Evidence|Set-Content (Join-Path $run 'stage3_evidence.txt')
$verified|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
$sim|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'simulation_cycles.csv')
Copy-Item (Join-Path $Stage2Evidence 'summary.csv') (Join-Path $run 'stage2_summary.csv')
Copy-Item (Join-Path $Stage3Evidence 'summary.csv') (Join-Path $run 'stage3_summary.csv')
$rows=@()
try{
    foreach($g in $groups){
        $fast=[int]$g.Substring(1,1);$mode=[int]$g.Substring(2,1)
        $dir=Join-Path $run $g
        New-Item -ItemType Directory -Path $dir|Out-Null
        $rom=Join-Path $Repo 'tb/personal_a/programs/v09_isa45_full.mem'
        Copy-Item -LiteralPath $rom -Destination $dir
        if((Get-FileHash -LiteralPath (Join-Path $dir 'v09_isa45_full.mem') -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash){throw 'ROM copy mismatch'}
        Push-Location -LiteralPath $dir
        try{
            $oldPref=$ErrorActionPreference
            try{
                $ErrorActionPreference='Continue'
                & $vivado -mode batch -source $tcl -notrace -tclargs $Repo "$fast" "$mode" $Part 2>&1|ForEach-Object {$_.ToString()}|Tee-Object -FilePath 'flow.console.txt'|ForEach-Object {Write-Host $_}
                $code=$LASTEXITCODE
            }finally{$ErrorActionPreference=$oldPref}
            if($code -ne 0){throw "Vivado exit=$code group=$g"}
            $log=Get-Content -LiteralPath 'flow.console.txt' -Raw
            if($log -match '(?im)^\s*ERROR:' -or $log -notmatch "(?m)^FETCH4 FLOW COMPLETE FAST=$fast MODE=$mode PART=$Part\s*$"){throw "Flow error or missing marker $g"}
            foreach($stage in @('synth','routed','postroute')){
                foreach($name in @("$stage.dcp","${stage}_utilization.rpt","${stage}_timing_summary.rpt","${stage}_setup_paths.rpt","${stage}_hold_paths.rpt")){
                    if(!(Test-Path -LiteralPath $name)){throw "Missing $g $name"}
                }
                if($stage -ne 'synth'){foreach($name in @("${stage}_route_status.rpt","${stage}_drc.rpt")){if(!(Test-Path -LiteralPath $name)){throw "Missing $g $name"}}}
            }
            $m=@(Import-Csv 'metrics.csv')
            if($m.Count -ne 3 -or @($m|Where-Object {$_.Mode -ne "$mode" -or $_.Fast -ne "$fast" -or $_.Part -ne $Part}).Count -ne 0 -or (($m.Stage|Sort-Object) -join ',') -ne 'postroute,routed,synth'){throw "Metric rows invalid $g"}
            foreach($r in $m){$rows += $r|Select-Object @{Name='Group';Expression={$g}},*}
        }finally{Pop-Location}
    }
    foreach($h in $verified){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw "Source changed: $($h.File)"}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed'}
    $rows|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')
    $rows|Format-Table -AutoSize|Out-Host
    $dest=Join-Path $run 'reports'
    New-Item -ItemType Directory -Path $dest|Out-Null
    foreach($g in $groups){
        $target=Join-Path $dest $g
        New-Item -ItemType Directory -Path $target|Out-Null
        Get-ChildItem (Join-Path $run $g) -File|Where-Object {$_.Extension -eq '.rpt' -or $_.Name -in @('metrics.csv','flow.console.txt','comparison_clock.xdc')}|Copy-Item -Destination $target
    }
    Get-ChildItem $run -File|Where-Object {$_.Extension -in @('.csv','.txt')}|Copy-Item -Destination $dest
    Copy-Item -LiteralPath $tcl,$PSCommandPath -Destination $dest
    Compress-Archive -Path "$dest\*" -DestinationPath (Join-Path $run 'fetch_stage4_reports.zip') -Force
    Write-Host 'FETCH STAGE4 FLOW COMPLETE GROUPS=4/4; REVIEW TIMING AND DRC; NOT A TIMING PASS MARKER'
    Write-Host (Join-Path $run 'fetch_stage4_reports.zip')
}finally{Write-Host "Evidence: $run"}
