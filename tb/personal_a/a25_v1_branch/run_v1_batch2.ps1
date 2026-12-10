param([string]$VivadoBin='D:\Vivado\2019.1\bin')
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
& git -C $Repo diff --exit-code ca5d1ab HEAD -- rtl rtl_test_only tb/pipeline_cpu/v09_commit_scoreboard.v tb/personal_a/a25_v0 tb/personal_a/a25_v0_branch tb/personal_a/a25_v0_final
if($LASTEXITCODE -ne 0){throw 'Frozen RTL or V0 inputs changed'}
& git -C $Repo merge-base --is-ancestor d6e8117 HEAD
if($LASTEXITCODE -ne 0){throw 'Must descend from verified V1 batch1'}
& git -C $Repo diff --exit-code d6e8117 HEAD -- tb/personal_a/a25_v1_arith
if($LASTEXITCODE -ne 0){throw 'V1 batch1 changed'}
$tb='tb/personal_a/a25_v1_branch/tb_a25_v1_branch.v'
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
$list=@(Import-Csv (Join-Path $PSScriptRoot 'listing.csv'))
if (($cases.CaseId -join ',') -ne '28,31,34,37,40,43,46,49,52' -or $gold.Count -ne 34 -or $branches.Count -ne 15){throw 'Unexpected manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v1_batch2_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$files=@(($rtl+@($tb)) | ForEach-Object {Join-Path $Repo $_})
$inputs=@($files)+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),$PSCommandPath)
foreach($f in @('cases.csv','golden_wb.csv','golden_branch.csv','listing.csv')){$inputs+=(Join-Path $PSScriptRoot $f);Copy-Item (Join-Path $PSScriptRoot $f) $run}
foreach($c in $cases){$inputs+=(Join-Path $PSScriptRoot $c.Mem)}
$hashRows=@($inputs | ForEach-Object {[pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$hashRows | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
$summary=@()
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.ProgramWords; $w=[int]$c.WBCount; $b=[int]$c.BranchCount; $r=[int]$c.RedirectCount
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $bg=@($branches | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $l=@($list | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    if($n -lt 1 -or $n -gt 8 -or $c.RomWords -ne '8' -or $g.Count -ne $w -or $bg.Count -ne $b -or ($bg.Taken | Measure-Object -Sum).Sum -ne $r -or $l.Count -ne $n -or $c.EndPC -ne ('{0:X8}' -f (4096+4*$n)) -or $g[-1].Rd -ne '5' -or $g[-1].Data -ne $c.TargetData){throw "Invalid manifest $cid"}
    $mem=Join-Path $PSScriptRoot $c.Mem
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne 8 -or @($words | Where-Object {$_ -notmatch '^[0-9A-Fa-f]{8}$'}).Count -ne 0){throw "ROM length/format $cid"}
    for($i=0;$i -lt $n;$i++){if([int]$l[$i].Index -ne $i -or $l[$i].PC -ne ('{0:X8}' -f (4096+4*$i)) -or $l[$i].Word -ne $words[$i]){throw "Listing mismatch $cid"}}
    for($i=$n;$i -lt 8;$i++){if($words[$i] -ne '02800000'){throw "Padding mismatch $cid"}}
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
    $dir=Join-Path $run ('case{0:D3}' -f $cid);New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item -LiteralPath $mem -Destination (Join-Path $dir 'program.mem')
    (@($l.Word)+@($words | Select-Object -Skip $n)) | Set-Content -Encoding ASCII (Join-Path $dir 'expected_rom.hex')
    $packed | Set-Content -Encoding ASCII (Join-Path $dir 'expected_wb.hex')
    $bp | Set-Content -Encoding ASCII (Join-Path $dir 'expected_br.hex')
    Get-FileHash -Algorithm SHA256 -LiteralPath @((Join-Path $dir 'program.mem'),(Join-Path $dir 'expected_rom.hex'),(Join-Path $dir 'expected_wb.hex'),(Join-Path $dir 'expected_br.hex')) | Export-Csv -NoTypeInformation (Join-Path $dir 'simulation_input_sha256.csv')
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @inc @files | Tee-Object compile.txt
        if($LASTEXITCODE -ne 0){throw 'Compile failed'}
        & "$VivadoBin\xelab.bat" tb_a25_v1_branch -s a25_br_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"PROGRAM_WORDS={0}"' -f $n) -generic_top ('"WB_COUNT={0}"' -f $w) -generic_top ('"BR_COUNT={0}"' -f $b) -generic_top ('"RED_COUNT={0}"' -f $r) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_br_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 V1 BR CASE=$cid RESULT WB=$w/$w STORE=0/0 BR=$b/$b REDIRECT=$r/$r R5=$($c.TargetData) R7=00000000 SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 V1 BR CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
        $fm=[regex]::Match($log,"A25 V1 BR CASE=$cid FETCH_OBSERVED=(\d+)")
        if(!$fm.Success){throw 'Missing observed fetch count'}
        $warnings=@(Select-String -Path compile.txt,elaborate.txt,simulation.txt -Pattern '(?i)^\s*WARNING:').Count
        if($warnings -ne 0){throw "Unexpected warnings $warnings"}
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB=$w;BR=$b;Redirect=$r;FetchObserved=[int]$fm.Groups[1].Value;Target=$c.TargetData;Status='PASS'}
    } catch {
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB='';BR='';Redirect='';FetchObserved='';Target=$c.TargetData;Status='FAIL'};throw
    } finally {
        Pop-Location
        $summary | Export-Csv -NoTypeInformation (Join-Path $run 'summary.csv')
        Write-Host "Evidence: $dir"
    }
}
Assert-Clean
foreach($h in $hashRows){if((Get-FileHash -LiteralPath $h.Path -Algorithm SHA256).Hash -ne $h.SHA256){throw "Input changed: $($h.Path)"}}
if($summary.Count -ne 9 -or ($summary.WB | Measure-Object -Sum).Sum -ne 34 -or ($summary.BR | Measure-Object -Sum).Sum -ne 15 -or ($summary.Redirect | Measure-Object -Sum).Sum -ne 9 -or @($summary | Where-Object {$_.Status -ne 'PASS'}).Count -ne 0){throw 'Incomplete regression'}
$summary | Format-Table -AutoSize
Write-Host 'A25 V1 BATCH2 VERIFIED PASS CASES=9/9 WB=34/34 BR=15/15 REDIRECT=9/9 ERRORS=0 WARNINGS=0' -ForegroundColor Green
Write-Host "Evidence: $run"
