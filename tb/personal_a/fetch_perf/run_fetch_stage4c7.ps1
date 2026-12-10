param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage4C6IsaEvidence='D:\CPU_Project\review_evidence\a_fetch_stage4c6_isa45_20261210_175557_952',
    [string]$Stage4C6BenchEvidence='D:\CPU_Project\review_evidence\a_fetch_stage4c6_bench_20261210_175741_036'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$Stage4C6IsaEvidence=(Resolve-Path -LiteralPath $Stage4C6IsaEvidence).Path
$Stage4C6BenchEvidence=(Resolve-Path -LiteralPath $Stage4C6BenchEvidence).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit scripts first; worktree must be clean'}
& git -C $Repo merge-base --is-ancestor c0be602 $head
if($LASTEXITCODE -ne 0){throw 'Expected Stage4C5 commit c0be602 in ancestry'}
$part='xc7a35tcsg324-1'
$groups=@('G21V','G31V')
$rtl=@(
    'rtl/common/pc_if_controller.v',
    'rtl/common/pipeline_control_unit.v',
    'rtl/memory_cache/icache_if_adapter.v',
    'rtl/memory_cache/icache_2way_latency.v',
    'rtl/fpga/imem_bram.v',
    'rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v',
    'rtl_test_only/icache_if_adapter_fast_a.v',
    'rtl_test_only/icache_if_adapter_credit_a.v',
    'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v',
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
$rom=Join-Path $Repo 'tb/personal_a/programs/v09_isa45_full.mem'
$header=Join-Path $Repo 'rtl/common/cpu_defs.vh'
$compiled=@($rtl|ForEach-Object {(Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path})+@($header)
$candidate=Join-Path $Repo 'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v'
$normalized=[Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText($candidate).Replace("`r`n","`n"))
$sha=[Security.Cryptography.SHA256]::Create()
try{$candidateHash=([BitConverter]::ToString($sha.ComputeHash($normalized))).Replace('-','')}finally{$sha.Dispose()}
if($candidateHash -ne 'B27B477AEA84327CF5D02164A7B036372690E3CFEA1279CF5F4C92CAE9CE772A'){throw 'Validated IFID candidate hash mismatch'}
$unitLog=Get-Content -LiteralPath (Join-Path $Stage4C6IsaEvidence 'ifid_unit/sim.txt') -Raw
if($unitLog -notmatch '(?m)^FETCH4C6 IFID VERIFIED PASS STEPS=16384 VALID=836 FLUSH=3072 FLUSH_STALL=1536 INVALID_NONZERO=2812 ERRORS=0\s*$'){throw 'Missing IFID unit PASS'}
$verified=@()
foreach($ev in @($Stage4C6IsaEvidence,$Stage4C6BenchEvidence)){
    $priorHead=(Get-Content (Join-Path $ev 'git_head.txt') -Raw).Trim()
    & git -C $Repo merge-base --is-ancestor $priorHead $head
    if($LASTEXITCODE -ne 0){throw "Evidence HEAD not ancestor: $ev"}
    $prior=@(Import-Csv (Join-Path $ev 'sources.csv'))
    foreach($r in $prior){
        if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Validated source changed: $($r.File)"}
    }
    $required=$compiled
    if($ev -eq $Stage4C6IsaEvidence){$required+=@($rom)}
    foreach($f in $required){
        $old=@($prior|Where-Object File -eq $f)
        if($old.Count -ne 1){throw "Missing verified synthesis input: $f in $ev"}
    }
}
$isaHead=(Get-Content (Join-Path $Stage4C6IsaEvidence 'git_head.txt') -Raw).Trim()
$benchHead=(Get-Content (Join-Path $Stage4C6BenchEvidence 'git_head.txt') -Raw).Trim()
if($isaHead -ne $benchHead){throw 'Stage4C6 simulation heads differ'}
$s2=@(Import-Csv (Join-Path $Stage4C6IsaEvidence 'summary.csv'))
$s3=@(Import-Csv (Join-Path $Stage4C6BenchEvidence 'summary.csv'))
if($s2.Count -ne 2 -or $s3.Count -ne 6){throw 'Incomplete simulation summaries'}
$expected=@{'ISA45'=@(660,662);'P08_raw_loop'=@(417,480);'P09_array_sum'=@(624,654);'P10_mixed_loop'=@(634,662)}
$inst=@{'ISA45'=77;'P08_raw_loop'=197;'P09_array_sum'=136;'P10_mixed_loop'=97}
$wb=@{'ISA45'=59;'P08_raw_loop'=133;'P09_array_sum'=87;'P10_mixed_loop'=60}
$store=@{'ISA45'=5;'P08_raw_loop'=0;'P09_array_sum'=17;'P10_mixed_loop'=1}
$branch=@{'ISA45'=15;'P08_raw_loop'=64;'P09_array_sum'=32;'P10_mixed_loop'=36}
$sim=@()
foreach($w in @('ISA45','P08_raw_loop','P09_array_sum','P10_mixed_loop')){
    for($i=0;$i -lt 2;$i++){
        $g=$groups[$i]
        if($w -eq 'ISA45'){$r=@($s2|Where-Object Group -eq $g)}else{$r=@($s3|Where-Object {$_.Group -eq $g -and $_.Workload -eq $w})}
        if($r.Count -ne 1 -or $r[0].Status -ne 'PASS' -or [int]$r[0].Instructions -ne $inst[$w] -or [int]$r[0].Cycles -ne $expected[$w][$i] -or [int]$r[0].WB -ne $wb[$w] -or [int]$r[0].Store -ne $store[$w] -or [int]$r[0].Branch -ne $branch[$w] -or [int]$r[0].Warnings -ne 0){throw "Simulation evidence mismatch $w $g"}
        $sim += [pscustomobject]@{Workload=$w;Group=$g;Instructions=[int]$r[0].Instructions;Cycles=[int]$r[0].Cycles;CPI=[double]$r[0].CPI;ConditionalTimeAt100MHzUs=([int]$r[0].Cycles/100.0)}
    }
}
$tcl=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'synth_fetch_stage4c7.tcl')).Path
$audit=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'audit_fetch_stage4c7.tcl')).Path
foreach($f in ($compiled+@($rom,$tcl,$audit,$PSCommandPath))){$verified += [pscustomobject]@{File=$f;SHA256=(Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash}}
$vivado=Join-Path $VivadoBin 'vivado.bat'
if(!(Test-Path -LiteralPath $vivado)){throw 'Vivado missing'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_fetch_stage4c7_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run|Out-Null
$head|Set-Content (Join-Path $run 'git_head.txt')
$Stage4C6IsaEvidence|Set-Content (Join-Path $run 'stage4c6_isa45_evidence.txt')
$Stage4C6BenchEvidence|Set-Content (Join-Path $run 'stage4c6_bench_evidence.txt')
$verified|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
$sim|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'simulation_cycles.csv')
Copy-Item (Join-Path $Stage4C6IsaEvidence 'summary.csv') (Join-Path $run 'stage4c6_isa45_summary.csv')
Copy-Item (Join-Path $Stage4C6BenchEvidence 'summary.csv') (Join-Path $run 'stage4c6_bench_summary.csv')
function Invoke-Vivado([string]$Script,[string[]]$TclArgs,[string]$Log){
    $oldPref=$ErrorActionPreference
    try{
        $ErrorActionPreference='Continue'
        & $vivado -mode batch -source $Script -notrace -tclargs @TclArgs 2>&1|ForEach-Object {$_.ToString()}|Tee-Object -FilePath $Log|ForEach-Object {Write-Host $_}
        $code=$LASTEXITCODE
    }finally{$ErrorActionPreference=$oldPref}
    return $code
}
function Assert-File([string]$Path){
    if(!(Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Item -LiteralPath $Path).Length -le 0){throw "Missing/empty evidence: $Path"}
}
$rows=@();$statuses=@();$failures=@();$runStatus='INCOMPLETE'
try{
    foreach($g in $groups){
        $fast=[int]$g.Substring(1,1);$mode=1
        $dir=Join-Path $run $g
        New-Item -ItemType Directory -Path $dir|Out-Null
        $code=$null;$auditCode=$null;$status='INCOMPLETE';$detail=''
        Push-Location -LiteralPath $dir
        try{
            Copy-Item -LiteralPath $rom -Destination $dir
            if((Get-FileHash -LiteralPath 'v09_isa45_full.mem' -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $rom -Algorithm SHA256).Hash){throw 'ROM copy mismatch'}
            $code=Invoke-Vivado $tcl @($Repo,"$fast","$mode",$part) 'flow.console.txt'
            "ExitCode=$code"|Set-Content 'exit_status.txt'
            $log=Get-Content -LiteralPath 'flow.console.txt' -Raw
            if($log -match '(?im)^\s*ERROR:' -or $log -notmatch "(?m)^FETCH4C7 FLOW COMPLETE FAST=$fast MODE=$mode PART=$part\s*$"){throw "Flow error or missing marker $g (exit=$code)"}
            foreach($stage in @('synth','routed','postroute')){
                foreach($name in @("$stage.dcp","${stage}_utilization.rpt","${stage}_utilization_hier.rpt","${stage}_timing_summary.rpt","${stage}_setup_paths.rpt","${stage}_hold_paths.rpt")){Assert-File $name}
                if($stage -ne 'synth'){foreach($name in @("${stage}_route_status.rpt","${stage}_drc.rpt")){Assert-File $name}}
            }
            $m=@(Import-Csv 'metrics.csv')
            if($m.Count -ne 3 -or @($m|Where-Object {$_.Mode -ne "$mode" -or $_.Fast -ne "$fast" -or $_.Part -ne $part -or [double]$_.PeriodNs -ne 10.0}).Count -ne 0 -or (($m.Stage|Sort-Object) -join ',') -ne 'postroute,routed,synth'){throw "Metric rows invalid $g"}
            Get-FileHash -Algorithm SHA256 -Path 'synth.dcp','routed.dcp','postroute.dcp'|Export-Csv -NoTypeInformation -Encoding UTF8 'checkpoint_hashes.csv'
            if($code -ne 0){
                # Do not silently promote a crashed run: reopen the saved postroute DCP.
                Write-Warning "$g process exit=$code after completion marker; verifying saved checkpoint"
                $dcp=(Resolve-Path -LiteralPath 'postroute.dcp').Path
                $post=@($m|Where-Object Stage -eq 'postroute')[0]
                New-Item -ItemType Directory -Path 'reopen_audit'|Out-Null
                Push-Location -LiteralPath 'reopen_audit'
                try{
                    $auditCode=Invoke-Vivado $audit @($dcp) 'audit.console.txt'
                    "ExitCode=$auditCode"|Set-Content 'audit_exit_status.txt'
                    $aLog=Get-Content 'audit.console.txt' -Raw
                    $match=[regex]::Match($aLog,'(?m)^FETCH4C7 REOPEN VERIFIED SETUP=([-+0-9.eE]+) HOLD=([-+0-9.eE]+)\s*$')
                    if($auditCode -ne 0 -or $aLog -match '(?im)^\s*ERROR:' -or !$match.Success){throw "Checkpoint audit failed, exit=$auditCode"}
                    foreach($name in @('audit_timing_summary.rpt','audit_utilization.rpt','audit_route_status.rpt','audit_drc.rpt')){Assert-File $name}
                    if([math]::Abs([double]$match.Groups[1].Value-[double]$post.InternalSetupSlackNs) -gt 0.001 -or [math]::Abs([double]$match.Groups[2].Value-[double]$post.InternalHoldSlackNs) -gt 0.001){throw 'Reopened timing metric mismatch'}
                }finally{Pop-Location}
                $status='RECOVERED_REOPEN_VERIFIED'
                $detail='Original nonzero exit preserved; final checkpoint reopened; formal reports still require review'
            }else{$status='FLOW_COMPLETE';$detail='Reports and checkpoints saved; timing/DRC review pending'}
            foreach($r in $m){$rows += $r|Select-Object @{Name='Group';Expression={$g}},@{Name='FlowStatus';Expression={$status}},*}
        }catch{
            $status='INCOMPLETE';$detail=$_.Exception.Message
            $failures+="$g : $detail"
            Write-Warning "$g : $detail"
        }finally{
            $statuses += [pscustomobject]@{Group=$g;VivadoExit=$code;AuditExit=$auditCode;Status=$status;Detail=$detail}
            $statuses|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'flow_status.csv')
            Pop-Location
        }
    }
    foreach($h in $verified){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw "Source changed: $($h.File)"}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    if($failures.Count -ne 0 -or $rows.Count -ne 6){throw ('Incomplete groups: '+($failures -join '; '))}
    $runStatus='FLOW_COMPLETE_NOT_TIMING_SIGNOFF'
}finally{
    try{
        if($rows.Count -gt 0){$rows|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv');$rows|Format-Table -AutoSize|Out-Host}
        $statuses|Format-Table -AutoSize|Out-Host
        $runStatus|Set-Content (Join-Path $run 'run_status.txt')
        $dest=Join-Path $run 'reports'
        New-Item -ItemType Directory -Force -Path $dest|Out-Null
        foreach($g in $groups){
            foreach($sub in @($g,"$g\reopen_audit")){
                $src=Join-Path $run $sub
                if(Test-Path -LiteralPath $src){
                    $target=Join-Path $dest $sub
                    New-Item -ItemType Directory -Force -Path $target|Out-Null
                    Get-ChildItem -LiteralPath $src -File|Where-Object {$_.Extension -in @('.rpt','.csv','.txt','.xdc','.log','.jou','.mem')}|Copy-Item -Destination $target
                }
            }
        }
        Get-ChildItem -LiteralPath $run -File|Where-Object {$_.Extension -in @('.csv','.txt')}|Copy-Item -Destination $dest
        Copy-Item -LiteralPath $tcl,$audit,$PSCommandPath,$candidate -Destination $dest
        $zip=Join-Path $run 'fetch_stage4c7_reports.zip'
        Compress-Archive -Path "$dest\*" -DestinationPath $zip -Force
        Assert-File $zip
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z=[IO.Compression.ZipFile]::OpenRead($zip)
        try{
            $n=@($z.Entries|Where-Object {$_.Name -ne ''}).Count
            $want=@(Get-ChildItem -LiteralPath $dest -File -Recurse).Count
            if($n -ne $want){throw "ZIP entries mismatch $n/$want"}
        }finally{$z.Dispose()}
        Write-Host "Report archive: $zip"
    }finally{Write-Host "Evidence: $run"}
}
Write-Host 'FETCH STAGE4C7 FLOW COMPLETE GROUPS=2/2; REVIEW TIMING AND DRC; NOT A TIMING PASS MARKER'
