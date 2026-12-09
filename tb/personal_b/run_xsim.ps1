param(
    [ValidateSet('Ldb', 'Personal', 'Regression', 'All')]
    [string]$Suite = 'All',
    [string[]]$Only,
    [string]$VivadoBin,
    [string]$EvidenceDir
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
if (!$VivadoBin) {
    $xvlog = Get-Command xvlog.bat -ErrorAction SilentlyContinue
    if ($xvlog) {
        $VivadoBin = Split-Path -Parent $xvlog.Source
    } elseif ($env:XILINX_VIVADO) {
        $VivadoBin = Join-Path $env:XILINX_VIVADO 'bin'
    } else {
        $VivadoBin = 'D:\Xilinx\Vivado\2019.1\bin'
    }
}
$VivadoBin = (Resolve-Path -LiteralPath $VivadoBin).Path
foreach ($exe in @('xvlog.bat', 'xelab.bat', 'xsim.bat')) {
    if (!(Test-Path -LiteralPath (Join-Path $VivadoBin $exe))) {
        throw "Missing $exe in $VivadoBin"
    }
}

function New-Test($Top, $Group, $File, $Parameters = @{}) {
    @{ Top = $Top; Group = $Group; File = $File; Parameters = $Parameters }
}

$programDir = 'tb/pipeline_cpu/programs'
$cases = [ordered]@{
    ldb_unit = New-Test 'tb_personal_b_width_unit' 'Ldb' 'tb/personal_b/tb_personal_b_width_unit.v'
    ldb_fpga = New-Test 'tb_personal_b_fpga' 'Ldb' 'tb/personal_b/tb_personal_b_fpga.v' @{
        MEM_FILE = 'tb/personal_b/programs/ldb.mem'
        GOLDEN_FILE = 'tb/personal_b/programs/ldb.golden'
    }
    width_unit = New-Test 'tb_personal_b_width_unit' 'Personal' 'tb/personal_b/tb_personal_b_width_unit.v' @{
        FULL_WIDTHS = 1
    }
    personal_b25 = New-Test 'tb_personal_b_fpga' 'Personal' 'tb/personal_b/tb_personal_b_fpga.v' @{
        MEM_FILE = 'tb/personal_b/programs/personal_b25.mem'
        GOLDEN_FILE = 'tb/personal_b/programs/personal_b25.golden'
        PROGRAM_WORDS = 97
    }
    subword_stream = New-Test 'tb_personal_b_stream' 'Personal' 'tb/personal_b/tb_personal_b_stream.v' @{
        MEM_FILE = 'tb/personal_b/programs/subword_stream.mem'
    }
    dmem = New-Test 'tb_dmem' 'Regression' 'tb/tb_dmem.v'
    dmem_latency = New-Test 'tb_dmem_latency' 'Regression' 'tb/memory/tb_dmem_latency.v'
    ex_mem = New-Test 'tb_ex_mem_reg' 'Regression' 'tb/tb_ex_mem_reg.v'
    loadstore_v03 = New-Test 'tb_pipeline_loadstore_independent_v03' 'Regression' 'tb/pipeline_cpu/tb_pipeline_loadstore_independent_v03.v' @{
        MEM_FILE = "$programDir/load_store_v03_independent.mem"
    }
    v07_basic = New-Test 'tb_pipeline_cpu_v07_mem_basic' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v07_mem_basic.v' @{
        MEM_FILE = "$programDir/v07_mem_basic.mem"
    }
    v07_stress = New-Test 'tb_pipeline_cpu_v07_mem_stress' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v07_mem_stress.v' @{
        MEM_FILE = "$programDir/v07_mem_stress.mem"
    }
    v07_datapath = New-Test 'tb_pipeline_cpu_v07_mem_datapath_stress' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v07_mem_datapath_stress.v'
    v07_abort = New-Test 'tb_pipeline_cpu_v07_mem_reset_abort' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v07_mem_reset_abort.v' @{
        MEM_FILE = "$programDir/v07_mem_basic.mem"
    }
    v07_fault = New-Test 'tb_pipeline_cpu_v07_mem_fault' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v07_mem_fault.v' @{
        MEM_FILE = "$programDir/v07_mem_fault_basic.mem"
    }
    v08_mdu = New-Test 'tb_mdu_iterative' 'Regression' 'tb/pipeline_cpu/tb_mdu_iterative.v'
    v08_legacy = New-Test 'tb_pipeline_cpu_v08_legacy_v07_regression' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_legacy_v07_regression.v' @{
        MEM_FILE = "$programDir/v07_mem_basic.mem"
    }
    v08_basic = New-Test 'tb_pipeline_cpu_v08_mdu_basic' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_mdu_basic.v' @{
        MEM_FILE = "$programDir/v08_mdu_basic.mem"
    }
    v08_stress = New-Test 'tb_pipeline_cpu_v08_mdu_stress' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_mdu_stress.v' @{
        MEM_FILE = "$programDir/v08_mdu_stress.mem"
    }
    v08_loaduse = New-Test 'tb_pipeline_cpu_v08_mdu_datapath_loaduse_stress' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_mdu_datapath_loaduse_stress.v'
    v08_store_wait = New-Test 'tb_pipeline_cpu_v08_mdu_store_wait_stress' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_mdu_store_wait_stress.v'
    v08_abort = New-Test 'tb_pipeline_cpu_v08_mdu_reset_abort' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v08_mdu_reset_abort.v' @{
        MEM_FILE = "$programDir/v08_mdu_reset_abort.mem"
    }
    v09_smoke = New-Test 'tb_pipeline_cpu_v09_fpga_smoke' 'Regression' 'tb/pipeline_cpu/tb_pipeline_cpu_v09_fpga_smoke.v' @{
        IMEM_FILE = 'rtl/fpga/fpga_demo.mem'
    }
    v09_stage3 = New-Test 'tb_v09_stage3_fpga_cpu' 'Regression' 'tb/pipeline_cpu/tb_v09_stage3_fpga_cpu.v' @{
        MEM_FILE = "$programDir/v09_stage3_hazard_mdu.mem"
    }
    v09_isa34 = New-Test 'tb_v09_isa34_full' 'Regression' 'tb/pipeline_cpu/tb_v09_isa34_full.v' @{
        MEM_FILE = "$programDir/v09_isa34_full.mem"
    }
}

$ids = if ($Only) { $Only } else {
    $cases.Keys | Where-Object { $Suite -eq 'All' -or $cases[$_].Group -eq $Suite }
}
if (!$ids) { throw "No tests selected" }
foreach ($id in $ids) {
    if (!$cases.Contains($id)) { throw "Unknown test $id. Valid tests: $($cases.Keys -join ', ')" }
}

$run = Join-Path $repo ('build/personal_b/xsim/' + [guid]::NewGuid().ToString('N').Substring(0, 10))
$null = New-Item -ItemType Directory -Force -Path $run
if (!$EvidenceDir) { $EvidenceDir = Join-Path $run 'logs' }
$null = New-Item -ItemType Directory -Force -Path $EvidenceDir
$EvidenceDir = (Resolve-Path -LiteralPath $EvidenceDir).Path
foreach ($id in $ids) {
    $existing = Join-Path $EvidenceDir "$id.txt"
    if (Test-Path -LiteralPath $existing) {
        throw "Evidence already exists at $existing. Choose a new evidence directory."
    }
}

function Invoke-Xilinx($Name, [string[]]$ToolArgs) {
    & (Join-Path $VivadoBin "$Name.bat") @ToolArgs
    if ($LASTEXITCODE -ne 0) {
        throw "$Name returned exit code $LASTEXITCODE"
    }
}

# Production source set plus the simulation-only wrappers used by legacy tests.
$rtl = @(
    'rtl/common/pc_if_controller.v', 'rtl/common/pipeline_control_unit.v',
    'rtl/common/if_id_reg.v', 'rtl/common/id_ex_reg.v', 'rtl/common/ex_mem_reg.v',
    'rtl/common/mem_wb_reg.v', 'rtl/common/decoder.v', 'rtl/common/load_store_decode_b25.v',
    'rtl/common/regfile.v', 'rtl/common/forwarding_unit.v', 'rtl/common/load_use_hazard_unit.v',
    'rtl/memory_cache/imm_gen.v', 'rtl/memory_cache/dmem_latency.v', 'rtl/memory_cache/dmem.v',
    'rtl/memory_cache/icache_if_adapter.v', 'rtl/memory_cache/icache_2way_latency.v',
    'rtl/memory_cache/imem_latency.v', 'rtl/alu_branch/alu.v', 'rtl/alu_branch/mdu_iterative.v',
    'rtl_test_only/branch_resolve_v04.v', 'rtl_test_only/mdu_decode_v08.v',
    'rtl_test_only/pipeline_cpu_core_v03.v', 'rtl_test_only/pipeline_cpu_core_v07_mem_datapath.v',
    'rtl_test_only/pipeline_cpu_core_v07_mem.v', 'rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
    'rtl_test_only/pipeline_cpu_core_v08_mdu.v',
    'rtl/fpga/imem_bram.v', 'rtl/fpga/pipeline_cpu_fpga.v',
    'tb/pipeline_cpu/v09_commit_scoreboard.v'
)
$tb = $ids | ForEach-Object { $cases[$_].File } | Select-Object -Unique
$includes = Join-Path $repo 'rtl/common'
$failures = @()
Push-Location -LiteralPath $run
try {
    $sources = @($rtl + @($tb) | ForEach-Object { Join-Path $repo $_ })
    Invoke-Xilinx 'xvlog' (@('-i', $includes) + $sources)
    foreach ($id in $ids) {
        $case = $cases[$id]
        $log = Join-Path $EvidenceDir "$id.txt"
        Write-Host "Running $id ($($case.Top))"
        try {
            $elab = @($case.Top, '-s', $id, '-mt', '2', '-timescale', '1ns/1ps', '-log', "$id.elab.log")
            foreach ($pair in $case.Parameters.GetEnumerator()) {
                $value = $pair.Value
                if ($pair.Key.EndsWith('_FILE')) {
                    $value = (Join-Path $repo $value).Replace('\', '/')
                }
                # Keep NAME=VALUE together through the Vivado .bat wrappers.
                $elab += @('-generic_top', ('"{0}={1}"' -f $pair.Key, $value))
            }
            Invoke-Xilinx 'xelab' $elab
            Invoke-Xilinx 'xsim' @($id, '-runall', '-log', $log)
            $result = Get-Content -Raw -LiteralPath $log
            if ($result -notmatch '(?m)^ALL TESTS PASSED' -or
                $result -match '(?im)^\s*(?:\$?fatal\b|error:|.*\bTESTS FAILED\b)') {
                throw "Simulation did not pass. Read $log"
            }
            Write-Host "PASS $id"
        } catch {
            $failures += $id
            Write-Warning "FAIL ${id}: $_"
        }
    }
} finally {
    Pop-Location
}
Write-Host "Evidence: $EvidenceDir"
Write-Host "Build: $run"
if ($failures.Count) { throw "Failed tests: $($failures -join ', ')" }
