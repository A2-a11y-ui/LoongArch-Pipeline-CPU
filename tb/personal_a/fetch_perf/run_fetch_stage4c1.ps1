param(
    [string]$Repo = (Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin = 'D:\Vivado\2019.1\bin'
)
$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path $Repo).Path
$paths = @(
    'rtl/memory_cache/icache_if_adapter.v',
    'rtl/memory_cache/icache_2way_latency.v',
    'rtl/memory_cache/imem_latency.v',
    'rtl_test_only/icache_if_adapter_fast_a.v',
    'rtl_test_only/icache_if_adapter_credit_a.v',
    'tb/personal_a/fetch_perf/tb_a_fetch_credit_a.v',
    'tb/personal_a/fetch_perf/run_fetch_stage4c1.ps1'
)
$expected = @{
    'rtl_test_only/icache_if_adapter_fast_a.v' = '6CCB2E60F7709A89834254590A26FFBDBD1E183F0B51E78C4B76E9D2F023EE02'
    'rtl/memory_cache/icache_if_adapter.v' = 'B6CF48660BFDF3A5AD6F8A558FBB307F3D230808D4DAB6859388C7343E7D234F'
    'rtl/memory_cache/icache_2way_latency.v' = '54070C1613A54B81A12BB7FC9718B475BC1C41C01E06EA9D2A17DB1C12A5ACC3'
    'rtl/memory_cache/imem_latency.v' = '286527A420565C3D7DC03A858207BED00AEA3B1B55A51050AE09EBB4164DDC3B'
}
function Get-NormalizedHash([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $normalized = [Text.Encoding]::UTF8.GetBytes(
        [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n","`n"))
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($normalized))).Replace('-','') }
    finally { $sha.Dispose() }
}
function Run-Tool([string]$name,[string[]]$argsList,[string]$log) {
    & (Join-Path $VivadoBin "$name.bat") @argsList 2>&1 |
        Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "$name failed: $log" }
    if (Select-String -Path $log -Pattern '^\s*(ERROR:|FATAL:|FETCH ERROR)' -Quiet) {
        throw "$name reported an error: $log"
    }
}
Push-Location $Repo
try {
    $head = (git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0 -or @(git status --porcelain).Count -ne 0) {
        throw 'Require a clean committed source tree'
    }
    foreach ($p in $paths) {
        if (!(Test-Path (Join-Path $Repo $p))) { throw "Missing $p" }
    }
    foreach ($p in $expected.Keys) {
        if ((Get-NormalizedHash (Join-Path $Repo $p)) -ne $expected[$p]) {
            throw "Baseline source hash mismatch: $p. Do not overwrite B source."
        }
    }
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
    $out = Join-Path (Split-Path $Repo -Parent) "review_evidence\a_fetch_stage4c1_$stamp"
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $head | Set-Content "$out\git_head.txt" -Encoding ASCII
    $manifest = foreach ($p in $paths) {
        [PSCustomObject]@{Path=$p;SHA256=(Get-FileHash (Join-Path $Repo $p)).Hash}
    }
    $manifest | Export-Csv "$out\source_hashes.csv" -NoTypeInformation
    $rows = @()
    foreach ($mode in @(0,1,2)) {
        $dir = Join-Path $out "mode$mode"
        New-Item -ItemType Directory -Path $dir | Out-Null
        Push-Location $dir
        try {
            $sources = @($paths[0..5] | ForEach-Object { Join-Path $Repo $_ })
            Run-Tool 'xvlog' (@('-sv') + $sources) "$dir\compile.txt"
            Run-Tool 'xelab' @('tb_a_fetch_credit_a','-s','fetch4c1','-timescale','1ns/1ps','-generic_top',('"FAST={0}"' -f $mode)) "$dir\elab.txt"
            Run-Tool 'xsim' @('fetch4c1','-runall') "$dir\sim.txt"
            $log = Get-Content "$dir\sim.txt" -Raw
            $pat = 'FETCH4C1 RESULT MODE=(\d+) COLD=(\d+) WARM=(\d+) STALL=(\d+) ACCEPTED=(\d+) DELIVERED=(\d+) CANCELED=(\d+) OVERLAP=(\d+) CHECKS=(\d+) ERRORS=(\d+)'
            $m = [regex]::Match($log,$pat)
            if (!$m.Success -or [int]$m.Groups[1].Value -ne $mode -or
                [int]$m.Groups[10].Value -ne 0 -or
                $log -notmatch "FETCH4C1 VERIFIED PASS MODE=$mode") {
                throw "Missing or invalid PASS marker: $dir"
            }
            $rows += [PSCustomObject]@{
                Mode=$mode;Cold=[int]$m.Groups[2].Value;Warm=[int]$m.Groups[3].Value
                Stall=[int]$m.Groups[4].Value;Accepted=[int]$m.Groups[5].Value
                Delivered=[int]$m.Groups[6].Value;Canceled=[int]$m.Groups[7].Value
                Overlap=[int]$m.Groups[8].Value;Checks=[int]$m.Groups[9].Value
                Errors=[int]$m.Groups[10].Value;Status='PASS'
            }
        } finally { Pop-Location }
    }
    foreach ($entry in $manifest) {
        if ((Get-FileHash (Join-Path $Repo $entry.Path)).Hash -ne $entry.SHA256) {
            throw "Source changed during run: $($entry.Path)"
        }
    }
    if ((git rev-parse HEAD).Trim() -ne $head -or @(git status --porcelain).Count -ne 0) {
        throw 'Git state changed during run'
    }
    if ($rows[0].Warm -ne 48 -or $rows[1].Warm -ne 17 -or
        $rows[0].Accepted -ne $rows[1].Accepted -or
        $rows[0].Delivered -ne $rows[1].Delivered -or
        $rows[0].Canceled -ne $rows[1].Canceled -or
        $rows[1].Cold -ge $rows[0].Cold -or $rows[1].Overlap -le 0) {
        throw 'Cross-mode acceptance/performance checks failed'
    }
    if($rows[2].Warm -ne 17 -or $rows[2].Overlap -le 0 -or $rows[2].Canceled -ne 10 -or $rows[2].Accepted -ne ($rows[2].Delivered+$rows[2].Canceled)){throw 'Credit candidate acceptance failed'}
    $rows | Export-Csv "$out\summary.csv" -NoTypeInformation
    $rows | Format-Table -AutoSize
    Write-Host 'FETCH STAGE4C1 VERIFIED PASS MODES=3/3'
    Write-Host "Evidence: $out"
} finally { Pop-Location }
