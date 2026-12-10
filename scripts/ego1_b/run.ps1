param(
    [ValidateSet('Full', 'Sim', 'Implementation', 'Netlist')]
    [string]$Mode = 'Full',
    [string]$VivadoBin = 'D:/Xilinx/Vivado/2019.1/bin',
    [ValidateSet('Default', 'Explore', 'Retiming')]
    [string]$Strategy = 'Default',
    [string[]]$Only = @(),
    [switch]$Bitstream,
    [switch]$Waveform,
    [string[]]$AControllerRtl = @()
)
$ErrorActionPreference = 'Stop'
$VivadoBin = (Resolve-Path -LiteralPath $VivadoBin).Path
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$runName = (Get-Date -Format 'yyyyMMdd_HHmmss_fff') + "_${Mode}_$Strategy"
$run = Join-Path $repo "build/ego1_b/$runName"
$rtl = @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'sources.txt') |
    ForEach-Object { $_.Trim() } | Where-Object { $_ })
$includes = @('rtl/common', 'rtl/fpga/ego1_b')

function Run-Tool([string]$Tool, [string[]]$Arguments, [string]$Log) {
    $exe = Join-Path $VivadoBin "$Tool.bat"
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing tool $exe" }
    $preference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $exe @Arguments 2>&1 | ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath $Log | ForEach-Object { Write-Host $_ }
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $preference
    }
}

function New-Case($File, $Inputs = @{}, $Generic = @(), [switch]$SystemVerilog,
    [string]$PassPattern = '(?m)^\s*ALL TESTS PASSED\b', [string]$Variant = '') {
    @{ File = $File; Inputs = $Inputs; Generic = $Generic
       SystemVerilog = $SystemVerilog; PassPattern = $PassPattern; Variant = $Variant }
}
function Test-SimPass([int]$Code, [string]$Output,
    [string]$PassPattern = '(?m)^\s*ALL TESTS PASSED\b') {
    return ($Code -eq 0 -and
        $Output -match $PassPattern -and
        $Output -notmatch '(?im)^\s*(FAIL\b|FATAL\b|ERROR\b)' -and
        $Output -notmatch '(?i)errors\s*=\s*[1-9][0-9]*')
}
$b25 = 'tb/personal_b/programs'
$romImages = @('program', 'golden_wb', 'golden_store', 'golden_branch', 'golden_fault', 'golden_mdu' |
    ForEach-Object { "rtl/fpga/ego1_b/g31v_$_.mem" })
$a25Inputs = @{
    'g31v_a25_cases.csv' = 'tb/ego1_b/g31v_a25_cases.csv'
    'a25/case000.mem' = 'tb/personal_a/programs/a_case000_addw_v0.mem'
}
foreach ($id in 1..24) {
    $name = 'case{0:D3}.mem' -f (3 * $id)
    $batch = if ($id -lt 9) { 'a25_v0' } elseif ($id -lt 18) { 'a25_v0_branch' } else { 'a25_v0_final' }
    $a25Inputs["a25/$name"] = "tb/personal_a/$batch/$name"
}
$cases = [ordered]@{
    bank = New-Case 'tb/ego1_b/tb_ego1_b_bank.v'
    checker = New-Case 'tb/ego1_b/tb_ego1_b_checker.v'
    joint = New-Case 'tb/ego1_b/tb_ego1_b_top.v' @{
        'a_case000_addw_v0.mem' = 'tb/personal_a/programs/a_case000_addw_v0.mem'
        'golden_a_case000_addw_v0.csv' = 'tb/personal_a/golden_a_case000_addw_v0.csv'
    }
    stress = New-Case 'tb/ego1_b/tb_ego1_b_stress.v'
    pins = New-Case 'tb/ego1_b/tb_ego1_b_pins.v'
    a25_g31v = New-Case 'tb/ego1_b/tb_ego1_g31v_a25.v' $a25Inputs
    a75_g31v = New-Case 'tb/ego1_b/tb_ego1_g31v_a75.v' @{
        'g31v_a75_events.txt' = 'tb/ego1_b/g31v_a75_events.txt'
    }
    b25_v0 = New-Case 'tb/ego1_b/tb_ego1_g31v_b25_v0.v' @{
        'b25_v0_cases.csv' = 'tb/personal_b/v0/cases.csv'
        'b25_v0_events.txt' = 'tb/personal_b/v0/events.txt'
    }
    b25_v12 = New-Case 'tb/ego1_b/tb_ego1_g31v_b25_v0.v' @{
        'b25_v12_cases.csv' = 'tb/personal_b/v12/cases.csv'
        'b25_v12_events.txt' = 'tb/personal_b/v12/events.txt'
    } @('ADVANCED=1')
    a_addw = New-Case 'tb/personal_a/tb_a_case000_addw_v0.v' @{
        'a_case000_addw_v0.mem' = 'tb/personal_a/programs/a_case000_addw_v0.mem'
        'golden_a_case000_addw_v0.csv' = 'tb/personal_a/golden_a_case000_addw_v0.csv'
    } -SystemVerilog -PassPattern '(?m)^A CASE000 VERIFIED PASS\b'
    isa45 = New-Case 'tb/personal_a/tb_v09_isa45_full.v' @{
        'v09_isa45_full.mem' = 'tb/personal_a/programs/v09_isa45_full.mem'
    }
    personal_b25 = New-Case 'tb/personal_b/tb_personal_b_fpga.v' @{
        "$b25/personal_b25.mem" = "$b25/personal_b25.mem"
        "$b25/personal_b25.golden" = "$b25/personal_b25.golden"
    } @('MEM_FILE=tb/personal_b/programs/personal_b25.mem',
        'GOLDEN_FILE=tb/personal_b/programs/personal_b25.golden', 'PROGRAM_WORDS=97')
    subword_stream = New-Case 'tb/personal_b/tb_personal_b_stream.v' @{
        "$b25/subword_stream.mem" = "$b25/subword_stream.mem"
    }
    width_unit = New-Case 'tb/personal_b/tb_personal_b_width_unit.v' @{} @('FULL_WIDTHS=1')
    dmem_latency = New-Case 'tb/memory/tb_dmem_latency.v'
    smoke = New-Case 'tb/pipeline_cpu/tb_pipeline_cpu_v09_fpga_smoke.v' @{
        'fpga_demo.mem' = 'rtl/fpga/fpga_demo.mem'
    }
}
$cases.isa45_g31v = New-Case $cases.isa45.File $cases.isa45.Inputs $cases.isa45.Generic -Variant 'Board'
$cases.personal_b25_g31v = New-Case $cases.personal_b25.File $cases.personal_b25.Inputs $cases.personal_b25.Generic -Variant 'Board'
$cases.subword_stream_g31v = New-Case $cases.subword_stream.File $cases.subword_stream.Inputs -Variant 'Core'
$b25Fixture = 'tb/ego1_b/g31v_b25_fixture.v'
$doSim = $Mode -in @('Full', 'Sim')
$doImpl = $Mode -in @('Full', 'Implementation')
$doNetlist = $Mode -eq 'Netlist'
if ($Only.Count -gt 0 -and -not $doSim) { throw '-Only requires simulation' }
if ($Bitstream -and -not $doImpl) { throw '-Bitstream requires implementation' }
if ($AControllerRtl.Count -gt 0 -and $Mode -ne 'Implementation') {
    throw '-AControllerRtl requires Implementation mode'
}
$tests = @($cases.Keys | Where-Object { $Only.Count -eq 0 -or $_ -in $Only })
$useBoardFixture = @($tests | Where-Object { $cases[$_].Variant -eq 'Board' }).Count -gt 0
if ($Waveform -and (-not $doSim -or 'joint' -notin $tests)) {
    throw '-Waveform requires the joint simulation'
}
foreach ($name in $Only) {
    if ($name -notin $tests) { throw "Unknown test $name" }
}
$inputs = @($rtl + 'rtl/common/cpu_defs.vh' + 'rtl/fpga/ego1_b/ego1_b_layout.vh' +
    'rtl/fpga/ego1_b/ego1_b_counter.vh' +
    $romImages + 'rtl/fpga/ego1_b/g31v_case_directory.vh' + 'rtl/fpga/ego1_b/g31v_golden_layout.vh' +
    'rtl/fpga/ego1_b/g31v_golden_bases.vh' +
    'rtl/fpga/ego1_b/ego1_b_pins.xdc' + 'scripts/ego1_b/implement.tcl' +
    'scripts/ego1_b/run.ps1' + 'scripts/ego1_b/sources.txt' +
    'scripts/ego1_b/read_sources.tcl' + 'scripts/ego1_b/audit_board.tcl')
$inputs += $AControllerRtl
$simRtl = $rtl + @('rtl/fpga/imem_bram.v', 'rtl/fpga/pipeline_cpu_fpga.v',
    'tb/pipeline_cpu/v09_commit_scoreboard.v')
if ($doSim) {
    $inputs += $simRtl
    foreach ($name in $tests) {
        $inputs += @($cases[$name].File) + @($cases[$name].Inputs.Values)
    }
    if ($useBoardFixture) { $inputs += $b25Fixture }
}
if ($doNetlist) { $inputs += @($cases.pins.File, 'scripts/ego1_b/synth_pins.tcl') }
if ($Waveform) { $inputs += 'scripts/ego1_b/joint_wave.tcl' }
$files = @{}
foreach ($rel in ($inputs | Sort-Object -Unique)) {
    $files[$rel] = (Resolve-Path -LiteralPath (Join-Path $repo $rel)).Path
}
foreach ($rel in $AControllerRtl) {
    if (-not $files[$rel].StartsWith($repo + [IO.Path]::DirectorySeparatorChar,
        [StringComparison]::OrdinalIgnoreCase)) { throw "A source is outside the checkout: $rel" }
}
New-Item -ItemType Directory -Path $run | Out-Null
Write-Host "Evidence directory $run"
$results = @()
$implementationPassed = $true
Push-Location -LiteralPath $run
try {
    & git -C $repo rev-parse HEAD | Set-Content -Encoding ascii 'git_head.txt'
    & git -C $repo status --short --branch | Set-Content -Encoding utf8 'git_status.txt'
    $files.Keys | Sort-Object | ForEach-Object {
        [pscustomobject]@{ File = $_; SHA256 = (Get-FileHash -LiteralPath $files[$_]).Hash }
    } | Export-Csv -NoTypeInformation -Encoding utf8 'sources.csv'
    $includeArgs = @()
    foreach ($dir in $includes) { $includeArgs += @('-i', (Join-Path $repo $dir)) }
    if ($doSim) {
        foreach ($image in $romImages) { Copy-Item -LiteralPath $files[$image] -Destination '.' }
        if ($Waveform) {
            # XSim 2019.1 re-parses the batch filename as Tcl on Windows.
            Copy-Item -LiteralPath $files['scripts/ego1_b/joint_wave.tcl'] -Destination 'joint_wave.tcl'
        }
        $xvlogArgs = $includeArgs + @($simRtl | ForEach-Object { $files[$_] })
        if ($useBoardFixture) { $xvlogArgs += $files[$b25Fixture] }
        $svFiles = @()
        foreach ($name in $tests) {
            $test = $cases[$name]
            foreach ($target in $test.Inputs.Keys) {
                $destination = Join-Path $run $target
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
                Copy-Item -LiteralPath $files[$test.Inputs[$target]] -Destination $destination
            }
            if ($test.Variant) {
                # Reuse the untouched Golden and assertions. Only the DUT
                # module and, for the board fixture, probe hierarchy change.
                $path = $files[$test.File]
                $original = [IO.Path]::GetFileNameWithoutExtension($path)
                $source = (Get-Content -Raw -LiteralPath $path).Replace("module ${original};", "module ${name};")
                if ($test.Variant -eq 'Board') {
                    $source = $source.Replace('pipeline_cpu_fpga #(', 'g31v_b25_fixture #(')
                    $source = $source.Replace('dut.u_cpu.', 'dut.u_banked.g_g31v_core.u_cpu.')
                    if ($name -eq 'isa45_g31v') {
                        $source = $source.Replace('dut.u_imem.rom', 'dut.u_banked.u_rom.image')
                        $source = $source.Replace('dut.if_ready', 'dut.u_banked.core_ready')
                        $source = $source.Replace('"isa45_events.csv"', '"isa45_g31v_events.csv"')
                    }
                } else {
                    $source = $source.Replace('pipeline_cpu_core_v08_mdu_datapath #(', 'pipeline_cpu_core_g31v #(')
                }
                $generated = Join-Path $run "$name.v"
                $source | Set-Content -Encoding ascii -LiteralPath $generated
                $xvlogArgs += $generated
            } elseif ($test.SystemVerilog) {
                $svFiles += $files[$test.File]
            } elseif ($files[$test.File] -notin $xvlogArgs) {
                $xvlogArgs += $files[$test.File]
            }
        }
        if ((Run-Tool 'xvlog' $xvlogArgs 'compile.txt') -ne 0) { throw 'xvlog failed' }
        if ($svFiles.Count -gt 0 -and
            (Run-Tool 'xvlog' (@('-sv') + $includeArgs + $svFiles) 'compile_sv.txt') -ne 0) {
            throw 'SystemVerilog testbench compile failed'
        }
        foreach ($name in $tests) {
            $test = $cases[$name]
            $trace = $Waveform -and $name -eq 'joint'
            $top = if ($test.Variant) { $name } else { [IO.Path]::GetFileNameWithoutExtension($test.File) }
            $elab = @($top, '-s', $name, '-mt', '2', '-timescale', '1ns/1ps')
            if ($trace) { $elab += @('-debug', 'typical') }
            foreach ($generic in $test.Generic) { $elab += @('-generic_top', ('"{0}"' -f $generic)) }
            $status = 'FAIL'
            $summary = 'Elaboration failed'
            if ((Run-Tool 'xelab' $elab "$name.elab.txt") -eq 0) {
                $xsimArgs = if ($trace) {
                    @($name, '-tclbatch', 'joint_wave.tcl')
                } else { @($name, '-runall') }
                $code = Run-Tool 'xsim' $xsimArgs "$name.sim.txt"
                $output = Get-Content -Raw -LiteralPath "$name.sim.txt"
                $summary = @($output -split '\r?\n' |
                    Where-Object { $_ -match '(?i)errors\s*=|\btotal checks\s*=' }) -join ' | '
                $status = if (Test-SimPass $code $output $test.PassPattern) { 'PASS' } else { 'FAIL' }
                if ($trace -and -not (Test-Path -LiteralPath 'joint.vcd' -PathType Leaf)) {
                    $status = 'FAIL'
                    $summary += ' | Missing joint.vcd'
                }
            }
            $results += [pscustomobject]@{ Test = $name; Status = $status; Summary = $summary }
        }
        $results | Export-Csv -NoTypeInformation -Encoding utf8 'sim_summary.csv'
        $results | Format-Table -AutoSize -Wrap | Out-Host
    }
    if ($doNetlist) {
        $synth = $files['scripts/ego1_b/synth_pins.tcl']
        $netlist = Join-Path $run 'ego1_b_top_funcsim.v'
        $glbl = Join-Path (Split-Path -Parent $VivadoBin) 'data/verilog/src/glbl.v'
        $pinBench = $files[$cases.pins.File]
        if ((Run-Tool 'vivado' @('-mode', 'batch', '-source', $synth, '-tclargs', $repo, $Strategy) 'synth_console.txt') -ne 0 -or
            -not (Test-Path -LiteralPath $netlist -PathType Leaf)) { throw 'Functional netlist synthesis failed' }
        Get-FileHash -LiteralPath @($glbl, $netlist) | Export-Csv -NoTypeInformation -Encoding utf8 'netlist_inputs.csv'
        $traces = @{}
        foreach ($model in @('rtl', 'netlist')) {
            $folder = Join-Path $run $model
            New-Item -Path $folder -ItemType Directory | Out-Null
            Push-Location -LiteralPath $folder
            try {
                $compile = $includeArgs + @($rtl | ForEach-Object { $files[$_] }) + @($pinBench)
                $elaborate = @('tb_ego1_b_pins', '-s', 'pin_test', '-mt', '2', '-timescale', '1ns/1ps')
                if ($model -eq 'netlist') {
                    $compile = @('-d', 'EGO1_NETLIST', $netlist, $glbl, $pinBench)
                    $elaborate += @('glbl', '-L', 'unisims_ver', '-L', 'unimacro_ver', '-L', 'secureip')
                } else {
                    foreach ($image in $romImages) { Copy-Item -LiteralPath $files[$image] -Destination '.' }
                }
                if ((Run-Tool 'xvlog' $compile 'compile.txt') -ne 0) { throw "$model pin compile failed" }
                if ((Run-Tool 'xelab' $elaborate 'pins.elab.txt') -ne 0) { throw "$model pin elaboration failed" }
                $code = Run-Tool 'xsim' @('pin_test', '-runall') 'pins.sim.txt'
                $output = Get-Content -Raw -LiteralPath 'pins.sim.txt'
                if (-not (Test-SimPass $code $output)) { throw "$model pin simulation failed" }
                $traces[$model] = Get-FileHash -LiteralPath (Join-Path $folder 'pin_trace.csv')
            } finally {
                Pop-Location
            }
        }
        $traces.Values | Export-Csv -NoTypeInformation -Encoding utf8 'pin_trace_hashes.csv'
        if ($traces.rtl.Hash -ne $traces.netlist.Hash) {
            throw 'RTL and functional netlist pin traces differ'
        }
        $samples = (Get-Content -LiteralPath $traces.rtl.Path).Count - 1
        $match = "EGO1 NETLIST TRACE PASS SAMPLES=$samples SHA256=$($traces.rtl.Hash)"
        $match | Set-Content -Encoding ascii 'netlist_summary.txt'
        Write-Host $match
    }
    if ($doImpl) {
        $impl = Join-Path $PSScriptRoot 'implement.tcl'
        $bitgen = if ($Bitstream) { 'Bitstream' } else { 'Reports' }
        $arguments = @('-mode', 'batch', '-source', $impl, '-tclargs', $repo, $Strategy, $bitgen)
        $arguments += @($AControllerRtl | ForEach-Object { $files[$_] })
        $code = Run-Tool 'vivado' $arguments 'implementation_console.txt'
        $implementationPassed = $code -eq 0 -and
            [bool](Select-String -LiteralPath 'implementation_console.txt' -SimpleMatch 'EGO1 IMPLEMENTATION PASSED')
        if ($implementationPassed) { Write-Host 'Implementation PASS' }
    }
} finally {
    Pop-Location
    Write-Host "Evidence directory $run"
}
if (@($results | Where-Object Status -ne 'PASS').Count -or -not $implementationPassed) {
    throw 'Verification failed. See the archived logs and reports.'
}
