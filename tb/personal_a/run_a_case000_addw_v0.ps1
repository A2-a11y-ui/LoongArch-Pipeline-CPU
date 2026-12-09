param([string]$Repo='D:\CPU_Project\LoongArch-Pipeline-CPU',[string]$VivadoBin='D:\Vivado\2019.1\bin')
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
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
$tb='tb/personal_a/tb_a_case000_addw_v0.v'
$mem='tb/personal_a/programs/a_case000_addw_v0.mem'
$gold='tb/personal_a/golden_a_case000_addw_v0.csv'
$listing='tb/personal_a/programs/a_case000_addw_v0_listing.csv'
$all=@($rtl)+@($tb,$mem,$gold,$listing)
foreach($f in $all){if(!(Test-Path -LiteralPath (Join-Path $Repo $f) -PathType Leaf)){throw "Missing $f"}}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_case000_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
($all + @('rtl/common/cpu_defs.vh')) | ForEach-Object { [pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath (Join-Path $Repo $_) -Algorithm SHA256).Hash} } | Export-Csv -NoTypeInformation (Join-Path $run 'source_sha256.csv')
foreach($f in @($mem,$gold,$listing)){Copy-Item -LiteralPath (Join-Path $Repo $f) -Destination $run}
$files=@($rtl+$tb | ForEach-Object {Join-Path $Repo $_})
$inc=@(); foreach($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $dir))}
Push-Location $run
try {
    & "$VivadoBin\xvlog.bat" -sv @inc @files | Tee-Object compile.txt
    if($LASTEXITCODE -ne 0){throw 'Compile failed'}
    & "$VivadoBin\xelab.bat" tb_a_case000_addw_v0 -s case000_sim -timescale 1ns/1ps | Tee-Object elaborate.txt
    if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
    & "$VivadoBin\xsim.bat" case000_sim -runall | Tee-Object simulation.txt
    if($LASTEXITCODE -ne 0){throw 'Simulation process failed'}
    $log=Get-Content simulation.txt -Raw
    if($log -notmatch 'A CASE000 RESULT WB=3/3 STORE=0/0 FETCH=3/3 R5=000001d5 SB_ERRORS=0 OTHER_ERRORS=0' -or $log -notmatch 'A CASE000 VERIFIED PASS' -or $log -match '(?im)^\s*(Fatal:|ERROR\b)'){throw 'Testbench verification FAILED'}
    Write-Host 'STAGE 5 CASE000 VERIFIED PASS' -ForegroundColor Green
} finally {Pop-Location; Write-Host "Evidence: $run"}
