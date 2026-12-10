param(
    [ValidateSet('Static', 'Dynamic', 'Both')][string]$Mode = 'Both',
    [string]$Candidate,
    [string]$VivadoBin = 'D:/Xilinx/Vivado/2019.1/bin'
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$VivadoBin = (Resolve-Path -LiteralPath $VivadoBin).Path
$candidateSha = '6c3f8c08f73e6b3e5a111daee5c029bdc3334e22'
if ($Mode -ne 'Dynamic') {
    if (-not $Candidate) { throw '-Candidate requires the pinned A checkout for static measurements' }
    $Candidate = (Resolve-Path -LiteralPath $Candidate).Path
    if ((& git -C $Candidate rev-parse HEAD).Trim() -ne $candidateSha -or
        @(& git -C $Candidate status --porcelain).Count) {
        throw "Static measurements require a clean checkout of $candidateSha"
    }
}
$out = Join-Path $repo ('build/ego1_b/' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff') + '_Performance_' + $Mode)
New-Item -ItemType Directory -Path $out | Out-Null
Write-Host "Evidence directory $out"

$bench = 'tb/ego1_b/tb_ego1_g31v_performance.v'
$perf = 'tb/personal_a/fetch_perf/benchmarks'
$isaMem = 'tb/personal_a/programs/v09_isa45_full.mem'
$isaGolden = 'tb/personal_a/golden_v09_isa45.csv'
$isaRetire = 'tb/personal_a/forwarding/golden_isa45_retire.csv'
$manifest = "$perf/manifest.csv"
$dynamicSources = @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'sources.txt') |
    ForEach-Object { $_.Trim() } | Where-Object { $_ })
$staticSources = @(
    'rtl/common/pc_if_controller.v', 'rtl/common/pipeline_control_unit.v',
    'rtl/memory_cache/icache_if_adapter.v', 'rtl/memory_cache/icache_2way_latency.v',
    'rtl/fpga/imem_bram.v', 'rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v',
    'rtl_test_only/icache_if_adapter_fast_a.v', 'rtl_test_only/icache_if_adapter_credit_a.v',
    'rtl/common/id_ex_reg.v', 'rtl/common/ex_mem_reg.v', 'rtl/common/mem_wb_reg.v',
    'rtl/common/decoder.v', 'rtl/common/load_store_decode_b25.v',
    'rtl/common/regfile.v', 'rtl/common/forwarding_unit.v', 'rtl/common/load_use_hazard_unit.v',
    'rtl/memory_cache/imm_gen.v', 'rtl/memory_cache/dmem_latency.v', 'rtl/alu_branch/alu.v',
    'rtl/alu_branch/mdu_iterative.v', 'rtl_test_only/branch_resolve_v04.v',
    'rtl_test_only/mdu_decode_v08.v', 'rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v'
)
$workloads = @(@{ Name='ISA45'; Words=86; Mem=$isaMem; Golden=$isaGolden
                  Retire=77; WB=59; Store=5; BR=15; Redirect=9; MDU=7; DMEM=13 }) + @(
    foreach ($row in (Import-Csv -LiteralPath (Join-Path $repo $manifest))) {
        @{ Name=$row.Workload; Words=[int]$row.ProgramWords; Retire=[int]$row.Retired
           WB=[int]$row.WB; Store=[int]$row.Store; BR=[int]$row.Branch
           Redirect=[int]$row.Redirect; MDU=[int]$row.MDU; DMEM=[int]$row.DMEM
           Mem="$perf/$($row.Workload)/program.mem"; Golden="$perf/$($row.Workload)/golden_events.csv" }
    }
)

function Invoke-XSimTool([string]$Tool, [string[]]$Arguments, [string]$Log) {
    $saved = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & (Join-Path $VivadoBin "$Tool.bat") @Arguments 2>&1 |
            ForEach-Object { $_.ToString() } | Set-Content -Encoding utf8 -LiteralPath $Log
        $status = $LASTEXITCODE
    } finally { $ErrorActionPreference = $saved }
    if ($status -ne 0 -or (Get-Content -Raw -LiteralPath $Log) -match '(?im)^\s*(ERROR:|FATAL\b|FAIL\b)') {
        throw "$Tool failed. See $((Get-Location).Path)/$Log"
    }
}

function Compare-Events($Expected, $Measured, [string]$Label) {
    if ($Expected.Count -ne $Measured.Count) { throw "$Label event total mismatch" }
    foreach ($kind in @('RETIRE', 'WB', 'STORE', 'BR')) {
        $want = @($Expected | Where-Object event -eq $kind)
        $got = @($Measured | Where-Object event -eq $kind)
        if ($want.Count -ne $got.Count) { throw "$Label $kind count mismatch" }
        for ($i = 0; $i -lt $want.Count; $i++) {
            if ($want[$i].pc -ne $got[$i].pc -or $want[$i].field1 -ne $got[$i].field1 -or
                $want[$i].field2 -ne $got[$i].field2) {
                throw "$Label $kind[$i] differs from Golden"
            }
        }
    }
}

$rows = @()
foreach ($kind in @('Static', 'Dynamic') | Where-Object { $Mode -eq 'Both' -or $_ -eq $Mode }) {
    $isStatic = $kind -eq 'Static'
    $rtlRoot = if ($isStatic) { $Candidate } else { $repo }
    foreach ($optimized in @(0, 1)) {
        $group = if ($optimized) { 'G31V' } elseif ($isStatic) { 'G01' } else { 'PR52Fetch' }
        $dir = Join-Path $out "$kind/$group"
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $paths = if ($isStatic) {
            $ifid = if ($optimized) { 'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v' } else { 'rtl/common/if_id_reg.v' }
            $staticSources + $ifid
        } else { $dynamicSources }
        $include = @('-i', (Join-Path $rtlRoot 'rtl/common'), '-i', (Join-Path $repo 'rtl/fpga/ego1_b'))
        $compile = @('-sv') + $include + @($paths | ForEach-Object { Join-Path $rtlRoot $_ }) + @(Join-Path $repo $bench)
        if ($isStatic) { $compile = @('-d', 'G31V_STATIC') + $compile }

        Push-Location -LiteralPath $dir
        try {
            & git -C $rtlRoot rev-parse HEAD | Set-Content -Encoding ascii 'git_head.txt'
            & git -C $rtlRoot status --porcelain | Set-Content -Encoding utf8 'git_status.txt'
            $inputs = @($paths | ForEach-Object { Join-Path $rtlRoot $_ }) + @(
                Join-Path $rtlRoot 'rtl/common/cpu_defs.vh'
                Join-Path $repo $bench
                Join-Path $repo $manifest
                Join-Path $repo $isaRetire
                if (-not $isStatic) {
                    Get-ChildItem -LiteralPath (Join-Path $repo 'rtl/fpga/ego1_b') -Filter '*.vh' |
                        ForEach-Object FullName
                }
                foreach ($test in $workloads) {
                    Join-Path $repo $test.Mem
                    Join-Path $repo $test.Golden
                }
            )
            Get-FileHash -LiteralPath $inputs | Export-Csv -NoTypeInformation 'inputs.csv'
            Invoke-XSimTool 'xvlog' $compile 'compile.txt'
            foreach ($test in $workloads) {
                $name = $test.Name
                $program = Join-Path $repo $test.Mem
                if ($isStatic -and (Get-FileHash -LiteralPath $program).Hash -ne
                    (Get-FileHash -LiteralPath (Join-Path $Candidate $test.Mem)).Hash) {
                    throw "$name program differs between the two checkouts"
                }
                Copy-Item -LiteralPath $program -Destination 'program.mem'
                if (-not $isStatic) {
                    $words = @(Get-Content -LiteralPath $program -TotalCount $test.Words)
                    if ($words.Count -ne $test.Words -or @($words -notmatch '^[0-9a-fA-F]{8}$').Count) {
                        throw "$name invalid program"
                    }
                    (@('02800000') * 8 + $words + @('02800000') * (2040 - $words.Count)) |
                        Set-Content -Encoding ascii 'perf_bank.mem'
                }
                $args = @('tb_ego1_g31v_performance', '-s', $name, '-mt', '2', '-timescale', '1ns/1ps',
                    '-generic_top', ('"OPTIMIZED={0}"' -f $optimized), '-generic_top', ('"WORDS={0}"' -f $test.Words))
                Invoke-XSimTool 'xelab' $args "$name.elab.txt"
                Invoke-XSimTool 'xsim' @($name, '-runall') "$name.sim.txt"
                $log = Get-Content -Raw -LiteralPath "$name.sim.txt"
                $counts = "RETIRE=$($test.Retire) WB=$($test.WB) STORE=$($test.Store) BR=$($test.BR) " +
                          "REDIRECT=$($test.Redirect) MDU=$($test.MDU) DMEM=$($test.DMEM)"
                if ($log -notmatch "(?m)^G31V PERF RESULT CYCLES=(\d+) DONE=(\d+) $counts ERRORS=0\s*$") {
                    throw "$kind/$group/$name event totals or result missing"
                }
                $last, $done = [int]$Matches[1], [int]$Matches[2]
                $golden = @(Import-Csv -LiteralPath (Join-Path $repo $test.Golden))
                if ($name -eq 'ISA45') {
                    foreach ($event in $golden) {
                        if ($event.event -eq 'WB') { $event.field1 = '{0:x8}' -f [int]$event.field1 }
                        if ($event.event -eq 'BR') { $event.field1 = '{0:x8}' -f [int]$event.field1 }
                    }
                    $golden += @(Import-Csv -LiteralPath (Join-Path $repo $isaRetire) | ForEach-Object {
                        [pscustomobject]@{ event='RETIRE'; pc=$_.PC; field1='00000000'; field2='00000000' }
                    })
                }
                $measured = @(Import-Csv -LiteralPath 'events.csv')
                Compare-Events $golden $measured "$kind/$group/$name"
                Move-Item -LiteralPath 'events.csv' -Destination "$name.events.csv"
                $rows += [pscustomobject]@{ ROM=$kind; Workload=$name; Group=$group; Cycles=$last
                    Done=$done; Events=$measured.Count; Retire=$test.Retire; WB=$test.WB; Store=$test.Store
                    Branch=$test.BR; MDU=$test.MDU; DMEM=$test.DMEM; Errors=0; Status='PASS' }
                $rows | Export-Csv -NoTypeInformation -Path (Join-Path $out 'summary.csv')
                Write-Host "$kind/$group/$name PASS $counts CYCLES=$last DONE=$done"
            }
        } finally { Pop-Location }
    }
}
$comparison = @(
    foreach ($suite in ($rows | Group-Object ROM)) {
        $reference = @($suite.Group | Where-Object Group -ne 'G31V')
        $optimized = @($suite.Group | Where-Object Group -eq 'G31V')
        foreach ($before in $reference) {
            $after = $optimized | Where-Object Workload -eq $before.Workload
            [pscustomobject]@{ ROM=$suite.Name; Workload=$before.Workload; Before=$before.Cycles
                After=$after.Cycles; Speedup=[Math]::Round($before.Cycles / $after.Cycles, 3) }
        }
        $totalBefore = ($reference | Measure-Object -Property Cycles -Sum).Sum
        $totalAfter = ($optimized | Measure-Object -Property Cycles -Sum).Sum
        [pscustomobject]@{ ROM=$suite.Name; Workload='Total'; Before=$totalBefore
            After=$totalAfter; Speedup=[Math]::Round($totalBefore / $totalAfter, 3) }
    }
)
$comparison | Export-Csv -NoTypeInformation -Path (Join-Path $out 'comparison.csv')
$comparison | Format-Table -AutoSize | Out-Host
