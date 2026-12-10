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
& git -C $Repo merge-base --is-ancestor a6e3f85 HEAD
if($LASTEXITCODE -ne 0){throw 'Must descend from validated V1 Batch2'}
& git -C $Repo diff --exit-code a6e3f85 HEAD -- tb/personal_a/a25_v1_arith tb/personal_a/a25_v1_branch
if($LASTEXITCODE -ne 0){throw 'Validated V1 inputs changed'}
$tb='tb/personal_a/a25_v1_final/tb_a25_v1_final.v'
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
if (($cases.CaseId -join ',') -ne '55,58,61,64,67,70,73' -or $gold.Count -ne 17) {throw 'Unexpected batch manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v1_batch3_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$files=@(($rtl+@($tb)) | ForEach-Object {Join-Path $Repo $_})
$inputs=@($files)+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv'),$PSCommandPath)
foreach($c in $cases){$inputs+=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path}
$hashRows=@($inputs | ForEach-Object { [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash} })
$hashRows | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
Copy-Item (Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv') -Destination $run
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
$summary=@()
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.ProgramWords; $m=[int]$c.MduCount
    $expectedMdu=if($cid -in @(58,61,64,67)){1}else{0}
    if($m -ne $expectedMdu -or ($m -eq 1 -and $n -ne 3)){throw 'Invalid MDU manifest'}
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    if($n -lt 1 -or $n -gt 4 -or $g.Count -ne $n -or $g[-1].Role -ne 'TARGET' -or $g[-1].Data -ne $c.TargetData -or $g[-1].Rd -ne $c.TargetRd){throw "Invalid golden for case $cid"}
    $mem=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne 4 -or @($words | Where-Object {$_ -notmatch '^[0-9A-Fa-f]{8}$'}).Count -ne 0 -or [int]$c.RomWords -ne 4 -or $c.EndPC -ne ('{0:X8}' -f (4096+4*$n))){throw "Expected four aligned ROM words for case $cid"}
    $packed=@()
    for($i=0;$i -lt $n;$i++){
        $r=$g[$i]; $rd=[int]$r.Rd
        if([int]$r.Index -ne $i -or $r.PC -ne ('{0:X8}' -f (4096+4*$i)) -or $r.Word -ne $words[$i] -or $rd -lt 1 -or $rd -gt 31 -or $r.Data -notmatch '^[0-9A-Fa-f]{8}$' -or ($i -lt $n-1 -and $r.Role -ne 'SETUP')){throw "Invalid golden row case $cid index $i"}
        $packed+=($r.PC+$r.Word+('{0:X2}' -f $rd)+$r.Data)
    }
    for($i=$n;$i -lt 4;$i++){if($words[$i] -ne '02800000'){throw "Invalid padding case $cid"}}
    $dir=Join-Path $run ('case{0:D3}' -f $cid)
    New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item -LiteralPath $mem -Destination (Join-Path $dir 'program.mem')
    $packed | Set-Content -Encoding ASCII (Join-Path $dir 'expected.hex')
    Get-FileHash -Algorithm SHA256 -LiteralPath @((Join-Path $dir 'program.mem'),(Join-Path $dir 'expected.hex')) | Export-Csv -NoTypeInformation (Join-Path $dir 'simulation_input_sha256.csv')
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @inc @files | Tee-Object compile.txt
        if($LASTEXITCODE -ne 0){throw 'Compile failed'}
        & "$VivadoBin\xelab.bat" tb_a25_v1_final -s a25_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"PROGRAM_WORDS={0}"' -f $n) -generic_top ('"MDU_COUNT={0}"' -f $m) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 V1 FINAL CASE=$cid RESULT WB=$n/$n STORE=0/0 FETCH=$n/$n TARGET=$($c.TargetData) MDU_START=$m/$m MDU_RESULT=$m/$m SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 V1 FINAL CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
        $warningCount=@(Select-String -Path compile.txt,elaborate.txt,simulation.txt -Pattern '(?i)^\s*WARNING:').Count
        if($warningCount -ne 0){throw "Unexpected warnings: $warningCount"}
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB=$n;Fetch=$n;MduStart=$m;MduResult=$m;Target=$c.TargetData;Status='PASS'}
    } catch {
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB='';Fetch='';MduStart='';MduResult='';Target=$c.TargetData;Status='FAIL'}
        throw
    } finally {
        Pop-Location
        $summary | Export-Csv -NoTypeInformation (Join-Path $run 'summary.csv')
        Write-Host "Evidence: $dir"
    }
}
Assert-Clean
foreach($h in $hashRows){if((Get-FileHash -LiteralPath $h.Path -Algorithm SHA256).Hash -ne $h.SHA256){throw "Input changed: $($h.Path)"}}
if($summary.Count -ne 7 -or ($summary.WB | Measure-Object -Sum).Sum -ne 17 -or ($summary.Fetch | Measure-Object -Sum).Sum -ne 17 -or ($summary.MduStart | Measure-Object -Sum).Sum -ne 4 -or ($summary.MduResult | Measure-Object -Sum).Sum -ne 4 -or @($summary | Where-Object {$_.Status -ne 'PASS'}).Count -ne 0){throw 'Incomplete regression'}
$summary | Format-Table -AutoSize
Write-Host 'A25 V1 BATCH3 VERIFIED PASS CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4 ERRORS=0 WARNINGS=0' -ForegroundColor Green
Write-Host "Evidence: $run"
