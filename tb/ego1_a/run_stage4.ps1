param(
    [string]$Repo = 'D:\CPU_Project\LoongArch-Pipeline-CPU',
    [string]$VivadoBin = 'D:\Vivado\2019.1\bin',
    [string]$EvidenceRoot = 'D:\CPU_Project\review_evidence'
)
$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path -LiteralPath $Repo).Path
$rtl = 'rtl/fpga'
$tb = 'tb/ego1_a'
$button = "$rtl/button_conditioner.v"
$owner = "$rtl/owner_switch_conditioner.v"
$controller = "$rtl/ego1_test_controller.v"
$cases = @(
    @{Name='button'; Top='tb_button_conditioner'; Files=@($button,"$tb/tb_button_conditioner.v"); Summary='BUTTON RESULT CHECKS=23 ERRORS=0\b'},
    @{Name='owner'; Top='tb_owner_switch_conditioner'; Files=@($owner,"$tb/tb_owner_switch_conditioner.v"); Summary='OWNER RESULT CYCLES=69 CHECKS=302 ERRORS=0\b'},
    @{Name='controller'; Top='tb_ego1_test_controller'; Files=@($controller,"$tb/tb_ego1_test_controller.v"); Summary='CONTROLLER RESULT CHECKS=259 ERRORS=0\b'},
    @{Name='e2e'; Top='tb_ego1_a_end_to_end'; Files=@($button,$owner,$controller,"$tb/mock_ego1_b.v","$tb/tb_ego1_a_end_to_end.v"); Summary='A E2E RESULT CHECKS=[1-9][0-9]* ERRORS=0\b'}
)
foreach ($exe in @('xvlog.bat','xelab.bat','xsim.bat')) {
    if (!(Test-Path (Join-Path $VivadoBin $exe) -PathType Leaf)) { throw "Tool missing: $exe" }
}
$allFiles = @($cases | ForEach-Object { $_.Files } | Sort-Object -Unique)
foreach ($rel in $allFiles) {
    if (!(Test-Path (Join-Path $Repo $rel) -PathType Leaf)) { throw "Missing source: $rel" }
}
$run = Join-Path $EvidenceRoot ('a_stage4_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$allFiles | ForEach-Object {
    $hash = Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Repo $_)
    [pscustomobject]@{File=$_;SHA256=$hash.Hash}
} | Export-Csv -NoTypeInformation -Path (Join-Path $run 'source_sha256.csv')
& git -C $Repo rev-parse HEAD | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short | Set-Content (Join-Path $run 'git_status.txt')
$results = @()
foreach ($c in $cases) {
    $dir = Join-Path $run $c.Name
    New-Item -ItemType Directory -Path $dir | Out-Null
    $files = @($c.Files | ForEach-Object { Join-Path $Repo $_ })
    Push-Location $dir
    try {
        & "$VivadoBin\xvlog.bat" -sv @files | Tee-Object -FilePath 'compile.txt'
        if ($LASTEXITCODE -ne 0) { throw "Compile failed: $($c.Name)" }
        & "$VivadoBin\xelab.bat" $c.Top -s stage4_sim | Tee-Object -FilePath 'elaborate.txt'
        if ($LASTEXITCODE -ne 0) { throw "Elaboration failed: $($c.Name)" }
        & "$VivadoBin\xsim.bat" stage4_sim -runall | Tee-Object -FilePath 'simulation.txt'
        if ($LASTEXITCODE -ne 0) { throw "Simulation process failed: $($c.Name)" }
        $log = Get-Content 'simulation.txt' -Raw
        if (($log -notmatch $c.Summary) -or ($log -notmatch 'ALL TESTS PASSED') -or ($log -match '(?im)^\s*(Fatal:|ERROR\b)')) {
            throw "Testbench verification failed: $($c.Name)"
        }
        $summary = [regex]::Match($log,$c.Summary).Value
        $results += [pscustomobject]@{Test=$c.Name;Status='PASS';Summary=$summary}
        $results | Export-Csv -NoTypeInformation -Path (Join-Path $run 'stage4_summary.csv')
    } catch {
        $results += [pscustomobject]@{Test=$c.Name;Status='FAIL';Summary=$_.Exception.Message}
        $results | Export-Csv -NoTypeInformation -Path (Join-Path $run 'stage4_summary.csv')
        throw
    } finally { Pop-Location }
}
$results | Format-Table -AutoSize
Write-Host "STAGE 4 REGRESSION VERIFIED PASS" -ForegroundColor Green
Write-Host "Evidence: $run"
