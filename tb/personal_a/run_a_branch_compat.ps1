param(
    [string]$Repo = 'D:\CPU_Project\LoongArch-Pipeline-CPU',
    [string]$VivadoBin = 'D:\Vivado\2019.1\bin',
    [string[]]$Only = @()
)
$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path -LiteralPath $Repo).Path
$VivadoBin = (Resolve-Path -LiteralPath $VivadoBin).Path

$rtl = @(
    'rtl/alu_branch/alu.v',
    'rtl/alu_branch/branch_unit.v',
    'rtl/common/branch_cpu_stage5.v',
    'rtl/common/branch_decode_stage5.v',
    'rtl/common/cpu_top.v',
    'rtl/common/cpu_top_arith_test.v',
    'rtl/common/cpu_top_candidate.v',
    'rtl/common/decoder.v',
    'rtl/common/decoder_v2.v',
    'rtl/common/ex_mem_reg.v',
    'rtl/common/forwarding_unit.v',
    'rtl/common/id_ex_reg.v',
    'rtl/common/if_id_reg.v',
    'rtl/common/load_use_hazard_unit.v',
    'rtl/common/mem_wb_reg.v',
    'rtl/common/pc_if_controller.v',
    'rtl/common/pc_reg.v',
    'rtl/common/pipeline_control_unit.v',
    'rtl/common/regfile.v',
    'rtl/memory_cache/dmem.v',
    'rtl/memory_cache/icache_2way_latency.v',
    'rtl/memory_cache/icache_if_adapter.v',
    'rtl/memory_cache/imem.v',
    'rtl/memory_cache/imem_latency.v',
    'rtl/memory_cache/imm_gen.v',
    'rtl_test_only/branch_resolve_v04.v',
    'rtl_test_only/ifetch_idex_integration_v09.v',
    'rtl_test_only/ifetch_pipeline_control_v08.v',
    'rtl_test_only/ifetch_subsystem_v07.v',
    'rtl_test_only/mdu_decode_v08.v',
    'rtl_test_only/pipeline_cpu_core_v01.v',
    'rtl_test_only/pipeline_cpu_core_v02.v',
    'rtl_test_only/pipeline_cpu_core_v04.v'
)
$testFiles = @(
    'tb/pipeline_cpu/tb_id_ex_reg_v09_timing_opt.v',
    'tb/pipeline_cpu/tb_v09_idex_flush_sideeffects.v',
    'tb/tb_ifetch_idex_integration_v09.v',
    'tb/pipeline_cpu/tb_branch_decode_redirect_v04.v',
    'tb/pipeline_cpu/tb_branch_flush_control_v04.v',
    'tb/pipeline_cpu/tb_load_use_control_v03.v',
    'tb/pipeline_cpu/tb_v09_decode_inventory.v',
    'tb/personal_a/tb_a_sltui_decode.v',
    'tb/tb_13_instructions.v',
    'tb/tb_branch_unit.v',
    'tb/tb_cpu27_arith9.v',
    'tb/tb_cpu27_branch_regression.v',
    'tb/tb_cpu27_unified.v',
    'tb/tb_cpu_arith_9_instructions.v',
    'tb/tb_cpu_arith_regression.v',
    'tb/tb_cpu_top_smoke.v',
    'tb/tb_decoder_arith_stage1.v',
    'tb/tb_decoder_arith_stage2.v',
    'tb/tb_decoder_arith_stage3.v',
    'tb/tb_id_ex_reg.v',
    'tb/tb_branch_cpu_stage5.v',
    'tb/tb_cpu_top_candidate.v',
    'tb/tb_pipeline_cpu_core_v01.v',
    'tb/tb_pipeline_cpu_core_v02.v',
    'tb/pipeline_cpu/tb_pipeline_cpu_core_v04.v',
    'tb/pipeline_cpu/tb_pipeline_forwarding_v02.v',
    'tb/pipeline_cpu/tb_pipeline_branch_independent_v04.v'
)
$selected = @($testFiles | Where-Object {
    ($Only.Count -eq 0) -or ($Only -contains [IO.Path]::GetFileNameWithoutExtension($_))
})
if ($Only.Count -gt 0) {
    foreach ($name in $Only) {
        if ($name -notin @($selected | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })) {
            throw "Unknown test: $name"
        }
    }
}

$sourceFiles = @($rtl + $selected | ForEach-Object {
    $p = Join-Path $Repo $_
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing source: $p" }
    $p
})
foreach ($tool in @('xvlog','xelab','xsim')) {
    if (-not (Test-Path -LiteralPath (Join-Path $VivadoBin "$tool.bat") -PathType Leaf)) {
        throw "Missing Vivado tool: $tool.bat"
    }
}
$run = Join-Path (Split-Path $Repo -Parent) ('review_evidence\isa45_compat_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
Write-Host "Evidence directory: $run"

function Invoke-XTool {
    param([string]$Tool, [string[]]$Arguments, [string]$Log)
    $exe = Join-Path $VivadoBin "$Tool.bat"
    $oldPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $exe @Arguments 2>&1 | ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath $Log | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPreference }
    return $code
}

$results = @()
Push-Location -LiteralPath $run
try {
    & git -C $Repo status --short --branch | Out-File -Encoding utf8 'git_status.txt'
    & git -C $Repo rev-parse HEAD | Out-File -Encoding utf8 'git_head.txt'
    & git -C $Repo --no-pager diff | Out-File -Encoding utf8 'git_diff.txt'
    $sourceFiles | ForEach-Object {
        [pscustomobject]@{ File = $_; SHA256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
    } | Export-Csv -NoTypeInformation -Encoding UTF8 'sources.csv'
    $inc = @()
    foreach ($dir in @('rtl/common','rtl/alu_branch','rtl_test_only')) {
        $inc += @('-i', (Join-Path $Repo $dir))
    }
    $code = Invoke-XTool 'xvlog' ($inc + $sourceFiles) 'compile_console.txt'
    if ($code -ne 0) { throw "xvlog failed: exit $code. See $run\compile_console.txt" }
    foreach ($f in $selected) {
        $top = [IO.Path]::GetFileNameWithoutExtension($f)
        Write-Host "`n=== $top ==="
        $elabLog = "$top.elab.txt"
        $simLog = "$top.sim.txt"
        $e = Invoke-XTool 'xelab' @($top,'-s',$top,'-mt','2','-timescale','1ns/1ps') $elabLog
        $status = 'FAIL'
        $reason = 'elaboration failed'
        if ($e -eq 0) {
            $x = Invoke-XTool 'xsim' @($top,'-runall') $simLog
            $content = Get-Content -LiteralPath $simLog -Raw
            if ($x -ne 0) { $reason = "xsim exit $x" }
            elseif ($content -match '(?im)^\s*(?:FAIL\b|FATAL\b|ERROR:|TESTS?\s+FAILED\b)') { $reason = 'failure marker' }
            elseif ($content -notmatch '(?im)^\s*ALL TESTS PASSED\b') { $reason = 'missing PASS marker' }
            else { $status = 'PASS'; $reason = 'PASS marker and zero exit' }
        }
        $results += [pscustomobject]@{ Test=$top; Status=$status; Reason=$reason }
        Write-Host "$status $top : $reason"
    }
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 'summary.csv'
    $results | Format-Table -AutoSize | Out-Host
    $pass = @($results | Where-Object Status -eq 'PASS').Count
    Write-Host "RESULT PASS=$pass/$($selected.Count) FAIL=$($selected.Count-$pass)"
    Write-Host "Evidence: $run"
    if ($pass -ne $selected.Count) { throw 'One or more tests did not pass. Inspect summary.csv and logs.' }
} finally {
    Pop-Location
}
