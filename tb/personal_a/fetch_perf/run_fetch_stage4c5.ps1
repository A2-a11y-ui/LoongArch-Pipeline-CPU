param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage4C4Evidence='D:\CPU_Project\review_evidence\a_fetch_stage4c4_20261210_170436_428'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$Stage4C4Evidence=(Resolve-Path -LiteralPath $Stage4C4Evidence).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit scripts first; worktree must be clean'}
$baseline='40ca4e05167eed9853a77fcf494498d2a3fe83b2'
& git -C $Repo merge-base --is-ancestor $baseline $head
if($LASTEXITCODE -ne 0){throw 'Stage4C4 ancestry missing'}
if((Get-Content (Join-Path $Stage4C4Evidence 'git_head.txt') -Raw).Trim() -ne $baseline){throw 'Stage4C4 evidence HEAD mismatch'}
if((Get-Content (Join-Path $Stage4C4Evidence 'run_status.txt') -Raw).Trim() -ne 'FLOW_COMPLETE_NOT_TIMING_SIGNOFF'){throw 'Stage4C4 evidence incomplete'}
$part='xc7a35tcsg324-1'
$groups=@('G21','G31')
$expectedHashes=@{
    'G21'='E2A2E479859E0A1813BE0FD6EE1E55307BA2F9B93D23721563FEA4041BE676D2'
    'G31'='3B4672C2D8258EC3C68ACFE239DEC37D05104F2DE2A668478BA7178104442F11'
}
$verified=@()
$inputs=@{}
foreach($g in $groups){
    $p=(Resolve-Path -LiteralPath (Join-Path $Stage4C4Evidence "$g\synth.dcp")).Path
    $h=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
    if($h -ne $expectedHashes[$g]){throw "Stage4C4 synthesis checkpoint hash mismatch: $g"}
    $inputs[$g]=$p
    $verified += [pscustomobject]@{File=$p;SHA256=$h}
}
# Check all Stage4C4 source/ROM/script hashes against the locally archived manifest.
$prior=@(Import-Csv (Join-Path $Stage4C4Evidence 'sources.csv'))
if($prior.Count -lt 24){throw 'Incomplete Stage4C4 source manifest'}
foreach($r in $prior){
    if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Stage4C4 input changed: $($r.File)"}
    $verified += $r
}
$tcl=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'closure_fetch_stage4c5.tcl')).Path
$audit=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'audit_fetch_stage4c5.tcl')).Path
foreach($f in @($tcl,$audit,$PSCommandPath)){$verified += [pscustomobject]@{File=$f;SHA256=(Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash}}
$vivado=Join-Path $VivadoBin 'vivado.bat'
if(!(Test-Path -LiteralPath $vivado)){throw 'Vivado missing'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_fetch_stage4c5_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run|Out-Null
$head|Set-Content (Join-Path $run 'git_head.txt')
$Stage4C4Evidence|Set-Content (Join-Path $run 'stage4c4_evidence.txt')
$verified|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
Copy-Item (Join-Path $Stage4C4Evidence 'summary.csv') (Join-Path $run 'stage4c4_summary.csv')
Copy-Item (Join-Path $Stage4C4Evidence 'simulation_cycles.csv') (Join-Path $run 'simulation_cycles.csv')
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
            $code=Invoke-Vivado $tcl @($inputs[$g],"$fast","$mode",$part) 'flow.console.txt'
            "ExitCode=$code"|Set-Content 'exit_status.txt'
            $log=Get-Content -LiteralPath 'flow.console.txt' -Raw
            if($log -match '(?im)^\s*ERROR:' -or $log -notmatch "(?m)^FETCH4C5 FLOW COMPLETE FAST=$fast MODE=$mode PART=$part\s*$"){throw "Flow error or missing marker $g (exit=$code)"}
            foreach($stage in @('routed','postroute')){
                foreach($name in @("$stage.dcp","${stage}_utilization.rpt","${stage}_utilization_hier.rpt","${stage}_timing_summary.rpt","${stage}_setup_paths.rpt","${stage}_hold_paths.rpt")){Assert-File $name}
                if($stage -ne 'synth'){foreach($name in @("${stage}_route_status.rpt","${stage}_drc.rpt")){Assert-File $name}}
            }
            $m=@(Import-Csv 'metrics.csv')
            if($m.Count -ne 2 -or @($m|Where-Object {$_.Mode -ne "$mode" -or $_.Fast -ne "$fast" -or $_.Part -ne $part -or [double]$_.PeriodNs -ne 10.0}).Count -ne 0 -or (($m.Stage|Sort-Object) -join ',') -ne 'postroute,routed'){throw "Metric rows invalid $g"}
            Get-FileHash -Algorithm SHA256 -Path 'routed.dcp','postroute.dcp'|Export-Csv -NoTypeInformation -Encoding UTF8 'checkpoint_hashes.csv'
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
                    $match=[regex]::Match($aLog,'(?m)^FETCH4C5 REOPEN VERIFIED SETUP=([-+0-9.eE]+) HOLD=([-+0-9.eE]+)\s*$')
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
    if($failures.Count -ne 0 -or $rows.Count -ne 4){throw ('Incomplete groups: '+($failures -join '; '))}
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
        Copy-Item -LiteralPath $tcl,$audit,$PSCommandPath -Destination $dest
        $zip=Join-Path $run 'fetch_stage4c5_reports.zip'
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
Write-Host 'FETCH STAGE4C5 FLOW COMPLETE GROUPS=2/2; REVIEW TIMING AND DRC; NOT A TIMING PASS MARKER'
