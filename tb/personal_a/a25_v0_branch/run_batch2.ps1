param([string]$VivadoBin='D:\Vivado\2019.1\bin')
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$tb='tb/personal_a/a25_v0_branch/tb_a25_v0_branch.v'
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
$list=@(Import-Csv (Join-Path $PSScriptRoot 'listing.csv'))
if (($cases.CaseId -join ',') -ne '27,30,33,36,39,42,45,48,51' -or $gold.Count -ne 29 -or $list.Count -ne 45){throw 'Unexpected batch manifest'}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a25_v0_batch2_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$files=@(($rtl+@($tb)) | ForEach-Object {Join-Path $Repo $_})
$inputs=@($files)+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),(Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden_wb.csv'),(Join-Path $PSScriptRoot 'listing.csv'),$PSCommandPath)
foreach($c in $cases){$inputs+=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path}
$inputs | ForEach-Object { [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash} } | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
Copy-Item (Join-Path $PSScriptRoot 'cases.csv'),(Join-Path $PSScriptRoot 'golden_wb.csv'),(Join-Path $PSScriptRoot 'listing.csv') -Destination $run
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
$summary=@()
foreach($c in $cases){
    $cid=[int]$c.CaseId; $n=[int]$c.WBCount
    $g=@($gold | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $l=@($list | Where-Object {$_.CaseId -eq $c.CaseId} | Sort-Object {[int]$_.Index})
    $expectedN=3; if($c.Instruction -in @('BL','JIRL')){$expectedN=4}
    if($n -ne $expectedN -or $g.Count -ne $n -or $l.Count -ne 5 -or $c.ProgramWords -ne '5' -or $c.BranchPC -ne '00001008' -or $c.Taken -ne '1' -or $c.BranchTarget -ne '00001010' -or $c.EndPC -ne '00001014' -or $c.TargetData -ne '000001D5'){throw "Invalid manifest for case $cid"}
    $mem=(Resolve-Path (Join-Path $PSScriptRoot $c.Mem)).Path
    $words=@(Get-Content -LiteralPath $mem | ForEach-Object {$_.Trim()} | Where-Object {$_ -ne ''})
    if($words.Count -ne 8){throw "Expected eight aligned ROM words for case $cid"}
    $romref=@()
    for($i=0;$i -lt 5;$i++){
        if([int]$l[$i].Index -ne $i -or $l[$i].PC -ne ('{0:X8}' -f (4096+4*$i)) -or $l[$i].Word -notmatch '^[0-9A-Fa-f]{8}$' -or $l[$i].Word -ne $words[$i]){throw "Invalid listing case $cid index $i"}
        $romref+=$l[$i].Word
    }
    for($i=5;$i -lt 8;$i++){if($words[$i] -ne '02800000'){throw "Invalid padding case $cid"}; $romref+='02800000'}
    $packed=@()
    for($i=0;$i -lt $n;$i++){
        $r=$g[$i]; $rd=[int]$r.Rd
        if([int]$r.Index -ne $i -or $r.PC -notmatch '^[0-9A-Fa-f]{8}$' -or $rd -lt 1 -or $rd -gt 31 -or $r.Data -notmatch '^[0-9A-Fa-f]{8}$'){throw "Invalid WB row case $cid index $i"}
        $packed+=($r.PC+('{0:X2}' -f $rd)+$r.Data)
    }
    if($g[-1].PC -ne '00001010' -or $g[-1].Rd -ne '5' -or $g[-1].Data -ne $c.TargetData){throw "Invalid target WB case $cid"}
    $dir=Join-Path $run ('case{0:D3}' -f $cid)
    New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item -LiteralPath $mem -Destination (Join-Path $dir 'program.mem')
    $romref | Set-Content -Encoding ASCII (Join-Path $dir 'expected_rom.hex')
    $packed | Set-Content -Encoding ASCII (Join-Path $dir 'expected_wb.hex')
    Get-FileHash -Algorithm SHA256 -LiteralPath @((Join-Path $dir 'program.mem'),(Join-Path $dir 'expected_rom.hex'),(Join-Path $dir 'expected_wb.hex')) | Export-Csv -NoTypeInformation (Join-Path $dir 'simulation_input_sha256.csv')
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @inc @files | Tee-Object compile.txt
        if($LASTEXITCODE -ne 0){throw 'Compile failed'}
        & "$VivadoBin\xelab.bat" tb_a25_v0_branch -s a25_br_sim -timescale 1ns/1ps -generic_top ('"CASE_ID={0}"' -f $cid) -generic_top ('"WB_COUNT={0}"' -f $n) | Tee-Object elaborate.txt
        if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
        & "$VivadoBin\xsim.bat" a25_br_sim -runall | Tee-Object simulation.txt
        if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
        $log=Get-Content simulation.txt -Raw
        $expectedLine="A25 BR CASE=$cid RESULT WB=$n/$n STORE=0/0 BR=1/1 REDIRECT=1/1 R5=000001D5 R7=00000000 SB_ERRORS=0 OTHER_ERRORS=0"
        if($log -notmatch [regex]::Escape($expectedLine) -or $log -notmatch "A25 BR CASE=$cid VERIFIED PASS" -or $log -match '(?im)^\s*(Fatal:|ERROR\b|V09 SB FAIL)'){throw 'Testbench verification FAILED'}
        $fm=[regex]::Match($log,"A25 BR CASE=$cid FETCH_OBSERVED=(\d+)")
        if(!$fm.Success){throw 'Missing observed fetch count'}
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB=$n;BR=1;Redirect=1;FetchObserved=[int]$fm.Groups[1].Value;Target=$c.TargetData;Status='PASS'}
    } catch {
        $summary+=[pscustomobject]@{CaseId=$cid;Instruction=$c.Instruction;WB='';BR='';Redirect='';FetchObserved='';Target=$c.TargetData;Status='FAIL'}
        throw
    } finally {
        Pop-Location
        $summary | Export-Csv -NoTypeInformation (Join-Path $run 'summary.csv')
        Write-Host "Evidence: $dir"
    }
}
$summary | Format-Table -AutoSize
Write-Host 'A25 V0 BATCH2 VERIFIED PASS CASES=9/9 WB=29/29 BR=9/9 REDIRECT=9/9' -ForegroundColor Green
Write-Host "Evidence: $run"
