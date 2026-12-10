param([ValidateSet('BASE','G31V','Both')][string]$Mode='Both',[string]$VivadoBin='D:\Vivado\2019.1\bin')
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or $head -notmatch '^[a-f0-9]{40}$'){throw 'Cannot resolve HEAD'}
function Assert-Clean {
    $status=@(& git -C $Repo status --short)
    if($LASTEXITCODE -ne 0 -or $status.Count -ne 0){throw 'Worktree must be clean'}
    $actual=(& git -C $Repo rev-parse HEAD).Trim()
    if($LASTEXITCODE -ne 0 -or $actual -ne $head){throw 'HEAD changed'}
}
Assert-Clean
& git -C $Repo merge-base --is-ancestor 353559b HEAD
if($LASTEXITCODE -ne 0){throw 'V2 batch1 verified commit missing'}
& git -C $Repo diff --exit-code 353559b HEAD -- tb/personal_a/a25_v1_arith tb/personal_a/a25_v1_branch tb/personal_a/a25_v1_final tb/personal_a/a25_v2_arith
if($LASTEXITCODE -ne 0){throw 'Earlier tests changed'}
& git -C $Repo merge-base --is-ancestor ca5d1ab HEAD
if($LASTEXITCODE -ne 0){throw 'Must descend from frozen A25 V0'}
& git -C $Repo merge-base --is-ancestor d82be27 HEAD
if($LASTEXITCODE -ne 0){throw 'V1 frozen commit missing'}
& git -C $Repo diff --exit-code ca5d1ab HEAD -- rtl rtl_test_only tb/pipeline_cpu/v09_commit_scoreboard.v tb/personal_a/a25_v0 tb/personal_a/a25_v0_branch tb/personal_a/a25_v0_final
if($LASTEXITCODE -ne 0){throw 'Frozen RTL or V0 inputs changed'}
$tb='tb/personal_a/a25_v2_branch/tb_a25_v2_branch.v'
$rtl = @(
    'rtl/common/pc_if_controller.v',
    'rtl/common/pipeline_control_unit.v',
    'rtl/memory_cache/icache_if_adapter.v',
    'rtl/memory_cache/icache_2way_latency.v',
    'rtl/fpga/imem_bram.v',
    'rtl/fpga/pipeline_cpu_fpga.v',
    'tb/pipeline_cpu/v09_commit_scoreboard.v',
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

$cases=@(Import-Csv (Join-Path $PSScriptRoot 'cases.csv'))
$gold=@(Import-Csv (Join-Path $PSScriptRoot 'golden_wb.csv'))
$branches=@(Import-Csv (Join-Path $PSScriptRoot 'golden_branch.csv'))
$trace=@(Import-Csv (Join-Path $PSScriptRoot 'golden_trace.csv'))
$list=@(Import-Csv (Join-Path $PSScriptRoot 'listing.csv'))
if (($cases.CaseId -join ',') -ne '29,32,35,38,41,44,47,50,53' -or $gold.Count -ne 45 -or $branches.Count -ne 19 -or $trace.Count -ne 62){throw 'Unexpected manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v2_batch2_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$candidateHead='6c3f8c08f73e6b3e5a111daee5c029bdc3334e22'
$opt=Join-Path (Split-Path $Repo -Parent) 'LoongArch-A25V2-G31V'
$groups=@('BASE','G31V')
if($Mode -ne 'Both'){$groups=@($Mode)}
if($groups -contains 'G31V'){
    $tag=(& git -C $Repo rev-parse 'a-g31v-candidate-verified^{commit}').Trim()
    if($LASTEXITCODE -ne 0 -or $tag -ne $candidateHead){throw 'Frozen candidate tag missing or changed'}
    if(!(Test-Path -LiteralPath $opt)){
        & git -C $Repo worktree add --detach $opt $candidateHead
        if($LASTEXITCODE -ne 0){throw 'Candidate worktree creation failed'}
    }
    $opt=(Resolve-Path -LiteralPath $opt).Path
    function Assert-Opt {
        $top=(& git -C $opt rev-parse --show-toplevel).Trim()
        if($LASTEXITCODE -ne 0 -or [IO.Path]::GetFullPath($top) -ne $opt){throw 'Not the intended candidate checkout'}
        $h=(& git -C $opt rev-parse HEAD).Trim()
        if($LASTEXITCODE -ne 0 -or $h -ne $candidateHead -or @(& git -C $opt status --short).Count -ne 0){throw 'Candidate checkout dirty or wrong HEAD'}
    }
    Assert-Opt
    # Compare six candidate sources against the LF-normalized handoff hashes.
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        foreach($r in @(Import-Csv (Join-Path $PSScriptRoot 'candidate_sha256.csv'))){
            $s=[IO.File]::ReadAllText((Join-Path $opt $r.Path)).Replace("`r`n","`n")
            $h=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s)))).Replace('-','')
            if($h -ne $r.SHA256_LF){throw "Candidate hash mismatch: $($r.Path)"}
        }
    }finally{$sha.Dispose()}
    $candidateHead | Set-Content (Join-Path $run 'candidate_head.txt')
    $opt | Set-Content (Join-Path $run 'candidate_worktree.txt')
}
$summary=@()
foreach($group in $groups){
$srcRepo=$Repo; $groupRtl=@($rtl); $defs=@()
if($group -eq 'G31V'){
    $srcRepo=$opt
    $groupRtl=@($rtl | Where-Object {$_ -notin @('rtl/fpga/pipeline_cpu_fpga.v','rtl/common/if_id_reg.v')})+@('rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v','rtl_test_only/icache_if_adapter_fast_a.v','rtl_test_only/icache_if_adapter_credit_a.v','tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v')
    $defs=@('-d','A25_G31V')
}
$groupDir=Join-Path $run $group
New-Item -ItemType Directory -Path $groupDir | Out-Null
$files=@($groupRtl | ForEach-Object {Join-Path $srcRepo $_})+@((Join-Path $Repo $tb))
$inputs=@($files)+@((Join-Path $srcRepo 'rtl/common/cpu_defs.vh'),$PSCommandPath)
foreach($f in @('cases.csv','golden_wb.csv','golden_branch.csv','golden_trace.csv','listing.csv','candidate_sha256.csv','reference_model.py')){$inputs+=(Join-Path $PSScriptRoot $f);Copy-Item (Join-Path $PSScriptRoot $f) $run}
foreach($c in $cases){$inputs+=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path}
$hashRows=@($inputs | ForEach-Object { [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash} })
$hashRows | Export-Csv -NoTypeInformation (Join-Path $groupDir 'source_sha256.csv')
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $srcRepo $dir))}
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.ProgramWords; $w=[int]$c.WBCount; $b=[int]$c.BranchCount; $r=[int]$c.RedirectCount; $tcount=[int]$c.RetireCount; $rom=[int]$c.RomWords
    $tg=@($trace | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $bg=@($branches | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $l=@($list | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    if($n -lt 1 -or $n -gt 16 -or $rom -ne (4*[math]::Ceiling($n/4.0)) -or $tg.Count -ne $tcount -or $g.Count -ne $w -or $bg.Count -ne $b -or ($bg.Taken | Measure-Object -Sum).Sum -ne $r -or $l.Count -ne $n -or $c.EndPC -ne ('{0:X8}' -f (4096+4*$n)) -or $g[-1].Rd -ne '5' -or $g[-1].Data -ne $c.TargetData){throw "Invalid manifest $cid"}
    $mem=Join-Path $PSScriptRoot $c.Mem
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne $rom -or @($words | Where-Object {$_ -notmatch '^[0-9A-Fa-f]{8}$'}).Count -ne 0){throw "ROM length/format $cid"}
    for($i=0;$i -lt $n;$i++){if([int]$l[$i].Index -ne $i -or $l[$i].PC -ne ('{0:X8}' -f (4096+4*$i)) -or $l[$i].Word -ne $words[$i]){throw "Listing mismatch $cid"}}
    for($i=$n;$i -lt $rom;$i++){if($words[$i] -ne '02800000'){throw "Padding mismatch $cid"}}
    $packed=@(); for($i=0;$i -lt $w;$i++){
        $x=$g[$i];$rd=[int]$x.Rd
        if([int]$x.Index -ne $i -or $x.PC -notmatch '^[0-9A-Fa-f]{8}$' -or $rd -lt 1 -or $rd -gt 31 -or $x.Data -notmatch '^[0-9A-Fa-f]{8}$'){throw "WB row $cid"}
        $packed+=($x.PC+('{0:X2}' -f $rd)+$x.Data)
    }
    $bp=@(); for($i=0;$i -lt $b;$i++){
        $x=$bg[$i];$t=[int]$x.Taken
        if([int]$x.Index -ne $i -or $x.PC -notmatch '^[0-9A-Fa-f]{8}$' -or $t -notin @(0,1) -or $x.Target -notmatch '^[0-9A-Fa-f]{8}$' -or ($t -eq 0 -and $x.Target -ne '00000000')){throw "BR row $cid"}
        $bp+=($x.PC+('{0:X2}' -f $t)+$x.Target)
    }
    $tp=@(); for($i=0;$i -lt $tcount;$i++){
        $x=$tg[$i]
        if([int]$x.Index -ne $i -or $x.PC -notmatch '^[0-9A-Fa-f]{8}$' -or $x.Word -notmatch '^[0-9A-Fa-f]{8}$'){throw "Trace row $cid"}
        $offset=[Convert]::ToInt32($x.PC,16)-4096
        if($offset -lt 0 -or $offset%4 -ne 0 -or $offset -ge 4*$n -or $x.Word -ne $words[$offset/4]){throw "Trace PC or word $cid"}
        $tp+=($x.PC+$x.Word)
    }
    $dir=Join-Path $groupDir ('case{0:D3}' -f $cid);New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item -LiteralPath $mem -Destination (Join-Path $dir 'program.mem')
    (@($l.Word)+@($words | Select-Object -Skip $n)) | Set-Content -Encoding ASCII (Join-Path $dir 'expected_rom.hex')
    $packed | Set-Content -Encoding ASCII (Join-Path $dir 'expected_wb.hex')
    $bp | Set-Content -Encoding ASCII (Join-Path $dir 'expected_br.hex')
    $tp | Set-Content -Encoding ASCII (Join-Path $dir 'expected_trace.hex')
    Get-FileHash -Algorithm SHA256 -LiteralPath @((Join-Path $dir 'expected_trace.hex'),(Join-Path $dir 'program.mem'),(Join-Path $dir 'expected_rom.hex'),(Join-Path $dir 'expected_wb.hex'),(Join-Path $dir 'expected_br.hex')) | Export-Csv -NoTypeInformation (Join-Path $dir 'simulation_input_sha256.csv')
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @defs @inc @files | Tee-Object compile.txt
        if($LASTEXITCODE -ne 0){throw 'Compile failed'}
        & "$VivadoBin\xelab.bat" tb_a25_v2_branch -s a25_br_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"PROGRAM_WORDS={0}"' -f $n) -generic_top ('"WB_COUNT={0}"' -f $w) -generic_top ('"BR_COUNT={0}"' -f $b) -generic_top ('"RED_COUNT={0}"' -f $r) -generic_top ('"RETIRE_COUNT={0}"' -f $tcount) -generic_top ('"ROM_WORDS={0}"' -f $rom) -generic_top ('"CONDITIONAL={0}"' -f [int]$c.Conditional) -generic_top ('"JIRL_CASE={0}"' -f [int]$c.Jirl) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_br_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 V2 BR CASE=$cid RESULT WB=$w/$w STORE=0/0 BR=$b/$b REDIRECT=$r/$r R5=$($c.TargetData) R7=00000000 SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 V2 BR CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
        $fm=[regex]::Match($log,"A25 V2 BR CASE=$cid FETCH_OBSERVED=(\d+)")
        $cm=[regex]::Matches($log,"A25 V2 BR COVER CASE=$cid OPT=(\d+) EX=(\d+) RETIRE=(\d+) IF_RED=(\d+) TARGETS=(\d+) YOUNGER=(\d+) FIRST_YOUNGER=(\d+) FIRST_FWD=(\d+) POISON_FETCH=(\d+) LAST_RETIRE=(\d+) DONE=(\d+)")
        if(!$fm.Success -or $cm.Count -ne 1){throw 'Missing coverage'}
        $qm=[regex]::Matches($log,"A25 V2 BR CREDIT CASE=$cid REQUESTS=(\d+) DELIVERIES=(\d+) CANCELS=(\d+) MAX=(\d+) RAW_EDGE_REQ=(\d+)")
        if($qm.Count -ne 1){throw 'Missing IF credit coverage'}
        $q=$qm[0].Groups
        if([int]$q[1].Value -ne ([int]$q[2].Value+[int]$q[3].Value) -or [int]$q[2].Value -ne [int]$fm.Groups[1].Value -or [int]$q[4].Value -lt 1 -or [int]$q[4].Value -gt (1+[int]($group -eq 'G31V'))){throw 'IF credit accounting mismatch'}
        $m=$cm[0].Groups; $optExpected=[int]($group -eq 'G31V')
        if([int]$m[1].Value -ne $optExpected -or [int]$m[2].Value -ne $tcount -or [int]$m[3].Value -ne $tcount -or [int]$m[4].Value -ne $r -or [int]$m[5].Value -ne $r -or [int]$m[10].Value -le 0 -or [int]$m[11].Value -le [int]$m[10].Value){throw 'Control coverage mismatch'}
        if($optExpected -and ([int]$m[7].Value -ne 1 -or [int]$m[8].Value -ne ([int]$c.Conditional+[int]$c.Jirl))){throw 'Required G31V coverage missing'}
        $warnings=@(Select-String -Path compile.txt,elaborate.txt,simulation.txt -Pattern '(?i)^\s*WARNING:').Count
        if($warnings -ne 0){throw "Unexpected warnings $warnings"}
        $summary+=[pscustomobject]@{Group=$group;CaseId=$cid;Instruction=$c.Instruction;WB=$w;BR=$b;Redirect=$r;Retire=$tcount;FetchObserved=[int]$fm.Groups[1].Value;Younger=[int]$m[6].Value;FirstYounger=[int]$m[7].Value;FirstForward=[int]$m[8].Value;PoisonFetch=[int]$m[9].Value;Requests=[int]$q[1].Value;Deliveries=[int]$q[2].Value;Cancels=[int]$q[3].Value;MaxInflight=[int]$q[4].Value;RawEdgeRequests=[int]$q[5].Value;LastRetire=[int]$m[10].Value;Done=[int]$m[11].Value;Target=$c.TargetData;Status='PASS'}
    } catch {
        Write-Host "FAILED $group case $cid : $_" -ForegroundColor Red
        throw
    } finally {
        Pop-Location
        $summary | Export-Csv -NoTypeInformation (Join-Path $run 'summary.csv')
        Write-Host "Evidence: $dir"
    }
}
Assert-Clean
foreach($h in $hashRows){if((Get-FileHash -LiteralPath $h.Path -Algorithm SHA256).Hash -ne $h.SHA256){throw "Input changed: $($h.Path)"}}
if($group -eq 'G31V'){Assert-Opt}
$rows=@($summary|Where-Object {$_.Group -eq $group})
if($rows.Count -ne 9 -or ($rows.WB|Measure-Object -Sum).Sum -ne 45 -or ($rows.BR|Measure-Object -Sum).Sum -ne 19 -or ($rows.Redirect|Measure-Object -Sum).Sum -ne 13 -or ($rows.Retire|Measure-Object -Sum).Sum -ne 62){throw 'Incomplete regression'}
Write-Host "A25 V2 BATCH2 $group VERIFIED PASS CASES=9/9 WB=45/45 BR=19/19 REDIRECT=13/13 RETIRE=62/62 ERRORS=0 WARNINGS=0" -ForegroundColor Green
}
$summary|Format-Table -AutoSize
if($Mode -eq 'Both'){
    $comparison=@(foreach($c in $cases){
        $b=@($summary|Where-Object {$_.Group -eq 'BASE' -and $_.CaseId -eq [int]$c.CaseId})[0]
        $o=@($summary|Where-Object {$_.Group -eq 'G31V' -and $_.CaseId -eq [int]$c.CaseId})[0]
        [pscustomobject]@{CaseId=$c.CaseId;Instruction=$c.Instruction;BaseLastRetire=$b.LastRetire;G31VLastRetire=$o.LastRetire;BaseDone=$b.Done;G31VDone=$o.Done;G31VYounger=$o.Younger;G31VFirstForward=$o.FirstForward;Target=$c.TargetData}
    })
    $comparison|Export-Csv -NoTypeInformation (Join-Path $run 'comparison.csv')
    Write-Host 'A25 V2 BATCH2 VERIFIED PASS CASES=9 CONFIGURATIONS=18/18 WB=90/90 BR=38/38 REDIRECT=26/26 RETIRE=124/124 G31V_FIRST_FLUSH=9/9 G31V_FIRST_FWD=7/7 ERRORS=0 WARNINGS=0' -ForegroundColor Green
}
Write-Host "Evidence: $run"
