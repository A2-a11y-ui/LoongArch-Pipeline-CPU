param(
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Repo='',
    [string]$ResumeFrom=''
)
$ErrorActionPreference='Stop'
if([string]::IsNullOrWhiteSpace($Repo)){$Repo=Join-Path $PSScriptRoot '../..'}
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$personalA=Join-Path $Repo 'tb/personal_a'
function Assert-Clean {
    $status=@(& git -C $Repo status --short)
    if($LASTEXITCODE -ne 0 -or $status.Count -ne 0){throw 'Git worktree must be clean'}
    $sha=(& git -C $Repo rev-parse HEAD).Trim()
    if($LASTEXITCODE -ne 0 -or $sha -ne $head){throw 'Git HEAD changed during regression'}
}
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or $head -notmatch '^[a-f0-9]{40}$'){throw 'Cannot determine Git HEAD'}
Assert-Clean
if($ResumeFrom){
    $ResumeFrom=(Resolve-Path -LiteralPath $ResumeFrom).Path
    $evParent=(Resolve-Path -LiteralPath (Join-Path (Split-Path $Repo -Parent) 'review_evidence')).Path
    if((Split-Path $ResumeFrom -Parent) -ne $evParent -or (Split-Path $ResumeFrom -Leaf) -notmatch '^a25_v0_all_\d{8}_\d{6}_\d{3}$'){throw 'Invalid resume evidence directory'}
    if((Get-Content -LiteralPath (Join-Path $ResumeFrom 'git_head.txt') -Raw).Trim() -ne $head){throw 'Resume HEAD mismatch; keep original verified HEAD for recovery'}
}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v0_all_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
if($ResumeFrom){
    $ResumeFrom | Set-Content (Join-Path $run 'resumed_from.txt')
    Write-Host "REUSE EXISTING SIMULATION EVIDENCE: $ResumeFrom"
}
Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256 | Export-Csv -NoTypeInformation (Join-Path $run 'exporter_sha256.csv')
$plans=@(
    @{Dir='a25_v0'; Script='run_batch1.ps1'; Gold='golden.csv'; Ids='0,3,6,9,12,15,18,21,24'; Marker='A25 V0 BATCH1 VERIFIED PASS CASES=9/9 WB=24/24 FETCH=24/24'},
    @{Dir='a25_v0_branch'; Script='run_batch2.ps1'; Gold='golden_wb.csv'; Ids='27,30,33,36,39,42,45,48,51'; Marker='A25 V0 BATCH2 VERIFIED PASS CASES=9/9 WB=29/29 BR=9/9 REDIRECT=9/9'},
    @{Dir='a25_v0_final'; Script='run_batch3.ps1'; Gold='golden.csv'; Ids='54,57,60,63,66,69,72'; Marker='A25 V0 BATCH3 VERIFIED PASS CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4'}
)
$all=@(); $goldAll=@(); $runs=@(); $hashes=@{}; $romSources=@{}
function Check-Hash([string]$Path,[string]$Hash){
    if((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Hash){throw "Input hash mismatch: $Path"}
}
foreach($p in $plans){
    Assert-Clean
    $base=Join-Path $personalA $p.Dir
    $script=Join-Path $base $p.Script
    $logFile=Join-Path $run ($p.Dir+'.console.txt')
    if($ResumeFrom){
        Copy-Item -LiteralPath (Join-Path $ResumeFrom ($p.Dir+'.console.txt')) -Destination $logFile
        Write-Host "Rechecking saved log: $logFile"
    } else {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -VivadoBin $VivadoBin | Tee-Object -FilePath $logFile
        if($LASTEXITCODE -ne 0){throw "Child script failed: $script"}
    }
    $log=Get-Content -LiteralPath $logFile -Raw
    if($log -notmatch [regex]::Escape($p.Marker)){throw "Missing PASS marker: $script"}
    $m=[regex]::Matches($log,'(?m)^Evidence: (.+)\s*$')
    if($m.Count -eq 0){throw 'No evidence path'}
    $ev=$m[$m.Count-1].Groups[1].Value.Trim()
    $ev=(Resolve-Path -LiteralPath $ev).Path
    $expectedParent=(Resolve-Path (Join-Path (Split-Path $Repo -Parent) 'review_evidence')).Path
    if((Split-Path $ev -Parent) -ne $expectedParent -or (Split-Path $ev -Leaf) -notmatch '^a25_v0_batch[123]_\d{8}_\d{6}_\d{3}$'){throw "Unexpected evidence path: $ev"}
    if((Get-Content (Join-Path $ev 'git_head.txt') -Raw).Trim() -ne $head){throw 'Child HEAD mismatch'}
    $statusFile=Join-Path $ev 'git_status.txt'
    if(Test-Path -LiteralPath $statusFile){
        if(@(Get-Content -LiteralPath $statusFile | Where-Object {$_.Trim() -ne ''}).Count -ne 0){throw 'Child worktree was dirty'}
    } else {
        # Empty native stdout can produce no file; parent checks clean before/after.
        Add-Content -Path (Join-Path $run 'provenance_notes.txt') -Value "$($p.Dir): empty child status file absent; parent clean checks enforced"
    }
    Assert-Clean
    $sourceRows=@(Import-Csv (Join-Path $ev 'source_sha256.csv'))
    if($sourceRows.Count -lt 25){throw 'Missing source hashes'}
    foreach($h in $sourceRows){
        $path=(Resolve-Path -LiteralPath $h.Path).Path
        if(!$path.StartsWith($Repo+'\',[StringComparison]::OrdinalIgnoreCase)){throw "Source outside checkout: $path"}
        Check-Hash $path $h.SHA256
        if($hashes.ContainsKey($path) -and $hashes[$path] -ne $h.SHA256){throw "Changed source: $path"}
        $hashes[$path]=$h.SHA256
    }
    $cases=@(Import-Csv (Join-Path $base 'cases.csv'))
    $gold=@(Import-Csv (Join-Path $base $p.Gold))
    $summary=@(Import-Csv (Join-Path $ev 'summary.csv'))
    if(($cases.CaseId -join ',') -ne $p.Ids -or ($summary.CaseId -join ',') -ne $p.Ids){throw 'Unexpected case IDs'}
    foreach($c in $cases){
        $id=[int]$c.CaseId; $n=[int]$c.ProgramWords
        $s=@($summary | Where-Object {$_.CaseId -eq $c.CaseId})[0]
        $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
        $br=0; $md=0; $fetch=''; $branchPc=''; $branchTarget=''; $taken=''
        $isBranch=$p.Dir -eq 'a25_v0_branch'
        if($isBranch){$br=1; $branchPc=$c.BranchPC; $branchTarget=$c.BranchTarget; $taken=$c.Taken; $fetch=$s.FetchObserved; if([int]$s.BR -ne 1 -or [int]$s.Redirect -ne 1 -or $g.Count -ne [int]$c.WBCount){throw "Branch mismatch $id"}}
        else {$fetch=$s.Fetch; if([int]$fetch -ne $n -or $g.Count -ne $n){throw "Fetch or WB mismatch $id"}}
        if($p.Dir -eq 'a25_v0_final'){$md=[int]$c.MduCount; if([int]$s.MduStart -ne $md -or [int]$s.MduResult -ne $md){throw "MDU mismatch $id"}}
        if($s.Status -ne 'PASS' -or $s.Instruction -ne $c.Instruction -or [int]$s.WB -ne $g.Count -or $s.Target -ne $c.TargetData){throw "Summary mismatch $id"}
        $sourceMem=(Resolve-Path (Join-Path $base $c.Mem)).Path
        if(!$hashes.ContainsKey($sourceMem)){throw "Missing ROM provenance $id"}
        $caseDir=Join-Path $ev ('case{0:D3}' -f $id)
        $rom=Join-Path $caseDir 'program.mem'
        Check-Hash $rom $hashes[$sourceMem]
        $copyHashes=@(Import-Csv (Join-Path $caseDir 'simulation_input_sha256.csv'))
        if($copyHashes.Count -ne $(if($isBranch){3}else{2})){throw "Missing simulation hashes $id"}
        foreach($h in $copyHashes){
            $path=(Resolve-Path -LiteralPath $h.Path).Path
            if((Split-Path $path -Parent) -ne $caseDir){throw "Unexpected simulation input $path"}
            Check-Hash $path $h.Hash
        }
        $words=@(Get-Content -LiteralPath $rom | Where-Object {$_.Trim() -ne ''})
        if($words.Count -ne (4*[math]::Ceiling($n/4))){throw "ROM alignment mismatch $id"}
        $romName=('case{0:D3}.mem' -f $id)
        $romSources[$romName]=$rom
        $all+=[pscustomobject]@{CaseId=$id;Instruction=$c.Instruction;Variant='V0';Mem=$romName;PCBase='00001000';ProgramWords=$n;RomWords=$words.Count;EndPC=('{0:X8}' -f (4096+4*$n));WBCount=$g.Count;StoreCount=0;BranchCount=$br;BranchPC=$branchPc;Taken=$taken;BranchTarget=$branchTarget;RedirectCount=$br;MduStartCount=$md;MduResultCount=$md;DmemCount=0;TargetRd=$g[-1].Rd;TargetData=$c.TargetData;FetchObserved=$fetch;Status='PASS';Validation='static_wrapper_XSim';SourceHead=$head}
        foreach($r in $g){$goldAll+=[pscustomobject]@{CaseId=$id;Index=$r.Index;PC=$r.PC;Rd=$r.Rd;Data=$r.Data}}
    }
    $runs+=[pscustomobject]@{Batch=$p.Dir;Evidence=$ev;Head=$head}
    $runs | Export-Csv -NoTypeInformation (Join-Path $run 'batch_evidence.csv')
    Assert-Clean
}
if(($all.CaseId -join ',') -ne ((0..24 | ForEach-Object {3*$_}) -join ',') -or $goldAll.Count -ne 70 -or ($all.BranchCount | Measure-Object -Sum).Sum -ne 9 -or ($all.MduStartCount | Measure-Object -Sum).Sum -ne 4){throw 'Combined coverage mismatch'}
foreach($path in $hashes.Keys){Check-Hash $path $hashes[$path]}
Assert-Clean
$handoff=Join-Path $run 'handoff'
New-Item -ItemType Directory -Path $handoff | Out-Null
foreach($name in $romSources.Keys){Copy-Item -LiteralPath $romSources[$name] -Destination (Join-Path $handoff $name)}
$all | Export-Csv -NoTypeInformation -Encoding ASCII (Join-Path $handoff 'case_manifest.csv')
$goldAll | Export-Csv -NoTypeInformation -Encoding ASCII (Join-Path $handoff 'golden_wb.csv')
@('A25 V0, owner A, variant 0, case IDs 0..72 step 3.','Validated on the existing static CPU wrapper only; not a Banked Wrapper or FPGA PASS.','ProgramWords excludes padding; RomWords includes padding. EndPC is exclusive.','Branch cases expect one taken branch and redirect. TargetRd/TargetData are display values; verify every WB row.','No stores, DMEM transactions or faults expected. MDU cases require one start and result each.','Other A variants remain unavailable until individually validated.',"Source HEAD: $head") | Set-Content -Encoding ASCII (Join-Path $handoff 'README.txt')
# Materialize the input list and all hashes before opening the output CSV.
$payload=@(Get-ChildItem -LiteralPath $handoff -File | Where-Object {$_.Name -ne 'sha256.csv'} | Sort-Object Name)
$expectedNames=@($romSources.Keys)+@('case_manifest.csv','golden_wb.csv','README.txt')
if($payload.Count -ne 28 -or @(Compare-Object -ReferenceObject @($expectedNames | Sort-Object) -DifferenceObject @($payload.Name | Sort-Object)).Count -ne 0){throw 'Unexpected handoff payload files'}
$handoffHashes=@(foreach($f in $payload){[pscustomobject]@{File=$f.Name;SHA256=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash}})
$hashCsv=Join-Path $handoff 'sha256.csv'
$handoffHashes | Export-Csv -NoTypeInformation -Encoding ASCII $hashCsv
$readBack=@(Import-Csv -LiteralPath $hashCsv)
if($readBack.Count -ne 28 -or @($readBack | Where-Object {$_.File -eq 'sha256.csv'}).Count -ne 0){throw 'Invalid handoff hash manifest'}
foreach($h in $readBack){Check-Hash (Join-Path $handoff $h.File) $h.SHA256}
foreach($name in $romSources.Keys){Check-Hash (Join-Path $handoff $name) (Get-FileHash -LiteralPath $romSources[$name] -Algorithm SHA256).Hash}
$hashes.GetEnumerator() | Sort-Object Key | ForEach-Object {[pscustomobject]@{Path=$_.Key;SHA256=$_.Value}} | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
$zip=Join-Path $run 'a25_v0_handoff.zip'
Compress-Archive -Path (Join-Path $handoff '*') -DestinationPath $zip
# Verify archive contents after extracting a fresh copy.
$verify=Join-Path $run 'archive_verify'
Expand-Archive -LiteralPath $zip -DestinationPath $verify
if(@(Get-ChildItem -LiteralPath $verify -File).Count -ne 29){throw 'Unexpected archive file count'}
foreach($h in $readBack){Check-Hash (Join-Path $verify $h.File) $h.SHA256}
Check-Hash (Join-Path $verify 'sha256.csv') (Get-FileHash -LiteralPath $hashCsv -Algorithm SHA256).Hash
Get-FileHash -LiteralPath $zip -Algorithm SHA256 | Export-Csv -NoTypeInformation (Join-Path $run 'archive_sha256.csv')
Assert-Clean
Write-Host 'HANDOFF VERIFIED PASS FILES=29 HASHES=28' -ForegroundColor Green
if($ResumeFrom){Write-Host 'SIMULATION EVIDENCE REVALIDATED (no new XSim runs)'}
$all | Format-Table CaseId,Instruction,WBCount,BranchCount,MduStartCount,TargetData,Status -AutoSize
Write-Host 'A25 V0 ALL VERIFIED PASS CASES=25/25 WB=70/70 BR=9/9 REDIRECT=9/9 MDU_START=4/4 MDU_RESULT=4/4' -ForegroundColor Green
Write-Host "Evidence: $run"
