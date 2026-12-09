param([string]$VivadoBin='D:\Vivado\2019.1\bin')
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$tb='tb/personal_a/a25_v0_final/tb_a25_v0_final.v'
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
if (($cases.CaseId -join ',') -ne '54,57,60,63,66,69,72' -or $gold.Count -ne 17) {throw 'Unexpected batch manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v0_batch3_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$files=@(($rtl+@($tb)) | ForEach-Object {Join-Path $Repo $_})
$inputs=@($files)+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv'),$PSCommandPath)
foreach($c in $cases){$inputs+=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path}
$inputs | ForEach-Object { [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash} } | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
Copy-Item (Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden.csv') -Destination $run
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
$summary=@()
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.ProgramWords; $m=[int]$c.MduCount
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    if($n -lt 1 -or $n -gt 4 -or $g.Count -ne $n -or $g[-1].Role -ne 'TARGET' -or $g[-1].Data -ne $c.TargetData -or $g[-1].Rd -ne $c.TargetRd){throw "Invalid golden for case $cid"}
    $mem=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne 4){throw "Expected four aligned ROM words for case $cid"}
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
        & "$VivadoBin\xelab.bat" tb_a25_v0_final -s a25_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"PROGRAM_WORDS={0}"' -f $n) -generic_top ('"MDU_COUNT={0}"' -f $m) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 FINAL CASE=$cid RESULT WB=$n/$n STORE=0/0 FETCH=$n/$n TARGET=$($c.TargetData) MDU_START=$m/$m MDU_RESULT=$m/$m SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 FINAL CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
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
$summary | Format-Table -AutoSize
Write-Host 'A25 V0 BATCH3 VERIFIED PASS CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4' -ForegroundColor Green
Write-Host "Evidence: $run"
