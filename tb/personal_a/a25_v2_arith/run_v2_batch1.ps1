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
& git -C $Repo merge-base --is-ancestor ca5d1ab HEAD
if($LASTEXITCODE -ne 0){throw 'Must descend from frozen A25 V0'}
& git -C $Repo merge-base --is-ancestor d82be27 HEAD
if($LASTEXITCODE -ne 0){throw 'V1 frozen commit missing'}
& git -C $Repo diff --exit-code ca5d1ab HEAD -- rtl rtl_test_only tb/pipeline_cpu/v09_commit_scoreboard.v tb/personal_a/a25_v0 tb/personal_a/a25_v0_branch tb/personal_a/a25_v0_final
if($LASTEXITCODE -ne 0){throw 'Frozen RTL or V0 inputs changed'}
$tb='tb/personal_a/a25_v2_arith/tb_a25_v2_arith.v'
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
$gold=@(Import-Csv (Join-Path $PSScriptRoot 'golden.csv'))
if (($cases.CaseId -join ',') -ne '2,5,8,11,14,17,20,23,26' -or $gold.Count -ne 72) {throw 'Unexpected batch manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v2_batch1_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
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
$inputs=@($files)+@((Join-Path $srcRepo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv'),$PSCommandPath,(Join-Path $PSScriptRoot 'candidate_sha256.csv'))
foreach($c in $cases){$inputs+=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path}
$hashRows=@($inputs | ForEach-Object { [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash} })
$hashRows | Export-Csv -NoTypeInformation (Join-Path $groupDir 'source_sha256.csv')
Copy-Item (Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv') -Destination $run
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $srcRepo $dir))}
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.ProgramWords
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    if($n -ne 8 -or $g.Count -ne $n -or $g[-1].Role -ne 'TARGET' -or $g[-1].Data -ne $c.TargetData -or $g[-1].Rd -ne $c.TargetRd){throw "Invalid golden for case $cid"}
    $mem=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne 8 -or @($words | Where-Object {$_ -notmatch '^[0-9A-Fa-f]{8}$'}).Count -ne 0 -or [int]$c.RomWords -ne 8 -or $c.EndPC -ne ('{0:X8}' -f (4096+4*$n))){throw "Expected eight aligned ROM words for case $cid"}
    $packed=@()
    for($i=0;$i -lt $n;$i++){
        $r=$g[$i]; $rd=[int]$r.Rd
        if([int]$r.Index -ne $i -or $r.PC -ne ('{0:X8}' -f (4096+4*$i)) -or $r.Word -ne $words[$i] -or $rd -lt 1 -or $rd -gt 31 -or $r.Data -notmatch '^[0-9A-Fa-f]{8}$' -or ($i -lt $n-1 -and $r.Role -ne 'SETUP')){throw "Invalid golden row case $cid index $i"}
        $packed+=($r.PC+$r.Word+('{0:X2}' -f $rd)+$r.Data)
    }
    for($i=$n;$i -lt 8;$i++){if($words[$i] -ne '02800000'){throw "Invalid padding case $cid"}}
    $dir=Join-Path $groupDir ('case{0:D3}' -f $cid)
    New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item -LiteralPath $mem -Destination (Join-Path $dir 'program.mem')
    $packed | Set-Content -Encoding ASCII (Join-Path $dir 'expected.hex')
    Get-FileHash -Algorithm SHA256 -LiteralPath @((Join-Path $dir 'program.mem'),(Join-Path $dir 'expected.hex')) | Export-Csv -NoTypeInformation (Join-Path $dir 'simulation_input_sha256.csv')
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @defs @inc @files | Tee-Object compile.txt
        if($LASTEXITCODE -ne 0){throw 'Compile failed'}
        & "$VivadoBin\xelab.bat" tb_a25_v2_arith -s a25_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"PROGRAM_WORDS={0}"' -f $n) -generic_top ('"TWO_SOURCE={0}"' -f [int]$c.TwoSource) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 V2 CASE=$cid RESULT WB=$n/$n STORE=0/0 FETCH=$n/$n TARGET=$($c.TargetData) SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 V2 CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
        $warningCount=@(Select-String -Path compile.txt,elaborate.txt,simulation.txt -Pattern '(?i)^\s*WARNING:').Count
        if($warningCount -ne 0){throw "Unexpected warnings: $warningCount"}
        $coverage=[regex]::Matches($log,"A25 V2 COVER CASE=$cid OPT=(\d+) EX=(\d+) WB_A=(\d+) MEM_B=(\d+) DUAL=(\d+) RESULT_MEM=(\d+) LAST_WB=(\d+)")
        if($coverage.Count -ne 1){throw 'Missing or duplicate EX coverage'}
        $m=$coverage[0].Groups
        $optExpected=[int]($group -eq 'G31V')
        if([int]$m[1].Value -ne $optExpected -or [int]$m[2].Value -ne 8 -or [int]$m[7].Value -le 0){throw 'Wrong mode or EX count'}
        if($optExpected -and ([int]$m[3].Value -ne 1 -or [int]$m[4].Value -ne [int]$c.TwoSource -or [int]$m[5].Value -ne 1 -or [int]$m[6].Value -ne 1)){throw 'Required forwarding coverage missing'}
        $summary+=[pscustomobject]@{Group=$group;CaseId=$cid;Instruction=$c.Instruction;WB=$n;Fetch=$n;EX=8;WbA=[int]$m[3].Value;MemB=[int]$m[4].Value;Dual=[int]$m[5].Value;ResultMem=[int]$m[6].Value;LastWB=[int]$m[7].Value;Target=$c.TargetData;Status='PASS'}
    } catch {
        $summary+=[pscustomobject]@{Group=$group;CaseId=$cid;Instruction=$c.Instruction;WB='';Fetch='';EX='';WbA='';MemB='';Dual='';ResultMem='';LastWB='';Target=$c.TargetData;Status='FAIL'}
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
if($rows.Count -ne 9 -or ($rows.WB|Measure-Object -Sum).Sum -ne 72 -or ($rows.Fetch|Measure-Object -Sum).Sum -ne 72 -or ($rows.EX|Measure-Object -Sum).Sum -ne 72 -or @($rows|Where-Object {$_.Status -ne 'PASS'}).Count -ne 0){throw 'Incomplete regression'}
Write-Host "A25 V2 BATCH1 $group VERIFIED PASS CASES=9/9 WB=72/72 FETCH=72/72 EX=72/72 ERRORS=0 WARNINGS=0" -ForegroundColor Green
}
$summary|Format-Table -AutoSize
if($Mode -eq 'Both'){
    $comparison=@(foreach($c in $cases){
        $b=@($summary|Where-Object {$_.Group -eq 'BASE' -and $_.CaseId -eq [int]$c.CaseId})[0]
        $o=@($summary|Where-Object {$_.Group -eq 'G31V' -and $_.CaseId -eq [int]$c.CaseId})[0]
        [pscustomobject]@{CaseId=$c.CaseId;Instruction=$c.Instruction;BaseLastWB=$b.LastWB;G31VLastWB=$o.LastWB;Dual=$o.Dual;Target=$c.TargetData}
    })
    $comparison|Export-Csv -NoTypeInformation (Join-Path $run 'comparison.csv')
    Write-Host 'A25 V2 BATCH1 VERIFIED PASS CASES=9 CONFIGURATIONS=18/18 WB=144/144 FETCH=144/144 EX=144/144 G31V_WB_A=9/9 MEM_B=7/7 DUAL=9/9 RESULT_MEM=9/9 ERRORS=0 WARNINGS=0' -ForegroundColor Green
}
Write-Host "Evidence: $run"
