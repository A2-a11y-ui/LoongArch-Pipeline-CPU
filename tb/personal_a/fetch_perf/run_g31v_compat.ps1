param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$TimingEvidence='D:\CPU_Project\review_evidence\a_fetch_stage4c7_20261210_183701_326',
    [string]$ResetEvidence='D:\CPU_Project\review_evidence\a_fetch_reset_abort_20261210_184848_518'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
function Assert-GitClean {
    if(@(& git -C $Repo status --porcelain).Count -ne 0 -or (& git -C $Repo rev-parse HEAD).Trim() -ne $head){throw 'Main candidate checkout changed or dirty'}
}
Assert-GitClean
& git -C $Repo diff --exit-code ca5d1ab HEAD -- tb/personal_a/a25_v0 tb/personal_a/a25_v0_branch tb/personal_a/a25_v0_final
if($LASTEXITCODE -ne 0){throw 'Frozen A25 V0 files differ from ca5d1ab'}
foreach($ev in @($TimingEvidence,$ResetEvidence)){
    $prior= (Get-Content -LiteralPath (Join-Path $ev 'git_head.txt') -Raw).Trim()
    & git -C $Repo merge-base --is-ancestor $prior $head
    if($LASTEXITCODE -ne 0){throw "Evidence not ancestor: $ev"}
    foreach($r in @(Import-Csv (Join-Path $ev 'sources.csv'))){
        if(!$r.File.StartsWith($Repo+'\',[StringComparison]::OrdinalIgnoreCase)){throw "Historical path outside repo: $($r.File)"}
        if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Source hash mismatch: $($r.File)"}
    }
}
if((Get-Content (Join-Path $TimingEvidence 'git_head.txt') -Raw).Trim() -ne 'bcf42bb1c7fc62a5cfd389efa2789a8fcabfe504'){throw 'Wrong timing evidence'}
$resetHead=(Get-Content (Join-Path $ResetEvidence 'git_head.txt') -Raw).Trim()
if(!$resetHead.StartsWith('a5955bb')){throw 'Wrong reset evidence'}
$tim=@(Import-Csv (Join-Path $TimingEvidence 'summary.csv') | Where-Object {$_.Group -eq 'G31V' -and $_.Stage -eq 'postroute' -and $_.FlowStatus -eq 'FLOW_COMPLETE'})
if($tim.Count -ne 1 -or [double]$tim[0].InternalSetupSlackNs -lt 0 -or [double]$tim[0].InternalHoldSlackNs -lt 0){throw 'G31V closed timing missing'}
$reset=@(Import-Csv (Join-Path $ResetEvidence 'summary.csv'))
if($reset.Count -ne 2 -or @($reset|Where-Object {$_.Status -ne 'PASS'}).Count -ne 0 -or (@($reset|Where-Object Workload -eq 'P08_raw_loop')[0].Cycles -ne '480') -or (@($reset|Where-Object Workload -eq 'P10_mixed_loop')[0].Cycles -ne '662')){throw 'Reset evidence mismatch'}
$stamp=Get-Date -Format 'yyyyMMdd_HHmmss_fff'
$parent=Split-Path $Repo -Parent
$run=Join-Path $parent ('review_evidence\a_g31v_compat_'+$stamp)
$work=Join-Path $parent ('LoongArch-G31V-Compat-'+$stamp)
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
$work | Set-Content (Join-Path $run 'worktree.txt')
$results=@()
$created=$false
function Run-Child([string]$Name,[string]$Script,[string[]]$Arguments,[string[]]$Markers){
    $log=Join-Path $run ($Name+'.console.txt')
    $old=$ErrorActionPreference
    Push-Location -LiteralPath $work
    try{
        $ErrorActionPreference='Continue'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1 | ForEach-Object {$_.ToString()} | Tee-Object -FilePath $log | ForEach-Object {Write-Host $_}
        $code=$LASTEXITCODE
    }finally{$ErrorActionPreference=$old;Pop-Location}
    if($code -ne 0){throw "$Name exit=$code; see $log"}
    $content=Get-Content -LiteralPath $log -Raw
    foreach($marker in $Markers){if($content -notmatch $marker){throw "$Name missing marker $marker"}}
    if($content -match '(?im)^\s*(ERROR:|FATAL\b|FAIL\b)'){throw "$Name error marker"}
    Write-Host "G31V COMPAT $Name VERIFIED PASS"
}
try{
    & git -C $Repo worktree add --detach $work $head
    if($LASTEXITCODE -ne 0){throw 'Cannot create disposable worktree'}
    $created=$true
    # Audit the checkout against the validated RTL, using normalized text only
    # for checkout line-ending conversion; original files were byte-hash checked above.
    foreach($r in @(Import-Csv (Join-Path $TimingEvidence 'sources.csv'))){
        $rel=$r.File.Substring($Repo.Length+1)
        $a=[IO.File]::ReadAllText($r.File).Replace("`r`n","`n")
        $b=[IO.File]::ReadAllText((Join-Path $work $rel)).Replace("`r`n","`n")
        if($a -cne $b){throw "Checkout mismatch: $rel"}
    }
    # Alias only the module name and default parameter. All logic is the validated timing wrapper.
    $src=Join-Path $work 'rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v'
    $alias=Join-Path $work 'rtl_test_only/g31v_compat_alias.v'
    $s=[IO.File]::ReadAllText($src)
    if(([regex]::Matches($s,'\bmodule\s+pipeline_cpu_fpga_fetch_timing_a\b')).Count -ne 1 -or ([regex]::Matches($s,'parameter integer ENABLE_FAST_FETCH = 0\b')).Count -ne 1){throw 'Wrapper alias anchors changed'}
    $s=[regex]::Replace($s,'\bmodule\s+pipeline_cpu_fpga_fetch_timing_a\b','module pipeline_cpu_fpga')
    $s=$s.Replace('parameter integer ENABLE_FAST_FETCH = 0','parameter integer ENABLE_FAST_FETCH = 3')
    [IO.File]::WriteAllText($alias,$s,[Text.Encoding]::ASCII)
    Copy-Item -LiteralPath $alias -Destination $run
    $scripts=@('tb/personal_a/a25_v0/run_batch1.ps1','tb/personal_a/a25_v0_branch/run_batch2.ps1','tb/personal_a/a25_v0_final/run_batch3.ps1','tb/personal_b/run_xsim.ps1','tb/personal_a/run_a_branch_stream.ps1')
    foreach($rel in $scripts){
        $p=Join-Path $work $rel
        $s=[IO.File]::ReadAllText($p)
        $oldIf="'rtl/common/if_id_reg.v'"
        if(([regex]::Matches($s,[regex]::Escape($oldIf))).Count -ne 1){throw "IFID source anchor changed: $rel"}
        $s=$s.Replace($oldIf,"'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v'")
        if($rel -notlike '*run_a_branch_stream.ps1'){
            $oldWrap="'rtl/fpga/pipeline_cpu_fpga.v'"
            if(([regex]::Matches($s,[regex]::Escape($oldWrap))).Count -ne 1){throw "Wrapper source anchor changed: $rel"}
            $s=$s.Replace($oldWrap,"'rtl_test_only/g31v_compat_alias.v', 'rtl_test_only/icache_if_adapter_fast_a.v', 'rtl_test_only/icache_if_adapter_credit_a.v'")
        }
        [IO.File]::WriteAllText($p,$s,[Text.Encoding]::UTF8)
    }
    & git -C $work --no-pager diff -- $scripts | Out-File -Encoding utf8 (Join-Path $run 'runner_changes.diff')
    & git -C $work status --short | Out-File -Encoding utf8 (Join-Path $run 'worktree_status.txt')
    # Hash all tracked files and the generated alias. No changes to testbenches or Goldens.
    $tracked=@(& git -C $work ls-files)
    $inputs=@($tracked|Where-Object {$_ -match '^(rtl/|rtl_test_only/|tb/)'}|ForEach-Object {Join-Path $work $_})+@($alias)
    $hashes=@($inputs|ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
    $hashes|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
    $plans=@(
        @{Name='A25_batch1';Rel=$scripts[0];Marker='A25 V0 BATCH1 VERIFIED PASS CASES=9/9 WB=24/24 FETCH=24/24'},
        @{Name='A25_batch2';Rel=$scripts[1];Marker='A25 V0 BATCH2 VERIFIED PASS CASES=9/9 WB=29/29 BR=9/9 REDIRECT=9/9'},
        @{Name='A25_batch3';Rel=$scripts[2];Marker='A25 V0 BATCH3 VERIFIED PASS CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4'}
    )
    foreach($plan in $plans){
        Run-Child $plan.Name (Join-Path $work $plan.Rel) @('-VivadoBin',$VivadoBin) @([regex]::Escape($plan.Marker))
        $results += [pscustomobject]@{Test=$plan.Name;Status='PASS'}
        $txt=Get-Content (Join-Path $run ($plan.Name+'.console.txt')) -Raw
        $matches=[regex]::Matches($txt,'(?m)^Evidence: (.+)\s*$')
        if($matches.Count -eq 0){throw 'A25 evidence path missing'}
        $ev=$matches[$matches.Count-1].Groups[1].Value.Trim()
        $dest=Join-Path $run $plan.Name
        New-Item -ItemType Directory -Path $dest|Out-Null
        foreach($f in @('summary.csv','source_sha256.csv','git_head.txt','git_status.txt')){
            $p=Join-Path $ev $f
            if(Test-Path -LiteralPath $p){Copy-Item -LiteralPath $p -Destination $dest}
        }
        foreach($dir in @(Get-ChildItem -LiteralPath $ev -Directory|Where-Object Name -match '^case\d{3}$')){
            $caseDest=Join-Path $dest $dir.Name
            New-Item -ItemType Directory -Path $caseDest|Out-Null
            Get-ChildItem -LiteralPath $dir.FullName -File|Where-Object {$_.Extension -in @('.csv','.txt','.hex','.mem')}|Copy-Item -Destination $caseDest
        }
    }
    $bLogs=Join-Path $run 'B25_logs'
    Run-Child 'B25_personal' (Join-Path $work $scripts[3]) @('-Suite','Personal','-VivadoBin',$VivadoBin,'-EvidenceDir',$bLogs) @('(?m)^PASS width_unit\s*$','(?m)^PASS personal_b25\s*$','(?m)^PASS subword_stream\s*$')
    $b=Get-Content (Join-Path $bLogs 'personal_b25.txt') -Raw
    $stream=Get-Content (Join-Path $bLogs 'subword_stream.txt') -Raw
    $width=Get-Content (Join-Path $bLogs 'width_unit.txt') -Raw
    if($b -notmatch 'B25 FPGA CHECKS=\d+ ERRORS=0 SB_ERRORS=0 EX=95/95 WB=66 STORE=16 REQ=54 RESP=54 FAULT=10 STICKY=1' -or $stream -notmatch 'B25 STREAM CHECKS=\d+ ERRORS=0 SB_ERRORS=0 ABORT=3 WB=13 STORE=6 REQ=13 RESP=13 LOAD_USE=6' -or $width -notmatch 'B25 WIDTH UNIT CHECKS=353 ERRORS=0'){throw 'B25 architectural/coverage count mismatch'}
    $results += [pscustomobject]@{Test='B25_personal';Status='PASS'}
    Run-Child 'branch_stream' (Join-Path $work $scripts[4]) @('-Repo',$work,'-VivadoBin',$VivadoBin) @('(?m)^RESULT PASS=1/1 FAIL=0\s*$')
    $results += [pscustomobject]@{Test='branch_stream';Status='PASS'}
    foreach($r in $hashes){if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Input modified: $($r.File)"}}
    Assert-GitClean
    if((& git -C $work rev-parse HEAD).Trim() -ne $head){throw 'Disposable worktree HEAD changed'}
    Write-Host 'G31V COMPAT VERIFIED PASS A25=25/25 WB=70/70 B25_SUITE=3/3 BRANCH_STREAM=1/1 ERRORS=0'
}finally{
    if($results.Count){$results|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')}
    Copy-Item -LiteralPath $PSCommandPath -Destination $run
    if($created){Write-Host "Disposable worktree retained: $work"}
    $zip=$run+'_reports.zip'
    Compress-Archive -Path (Join-Path $run '*') -DestinationPath $zip -Force
    Write-Host "Evidence: $run"
    Write-Host "Reports: $zip"
}
