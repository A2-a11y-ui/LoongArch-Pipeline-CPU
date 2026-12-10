param([string]$Repo=(Join-Path $PSScriptRoot '../../..'),[string]$VivadoBin='D:\Vivado\2019.1\bin')
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if(@(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit candidate first'}
$files=@('rtl_test_only/branch_resolve_v04.v','tb/personal_a/forwarding/branch_resolve_v04_reference.v','tb/personal_a/forwarding/tb_a_branch_compare_candidate.v') | ForEach-Object { (Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path }
$inputs=@($files)+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),$PSCommandPath)
$hashes=@($inputs|ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_).Hash}})
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_branch_compare_candidate_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run|Out-Null
$head|Set-Content (Join-Path $run 'git_head.txt')
$hashes|Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
function Invoke-XTool([string]$Tool,[string[]]$Arguments,[string]$Log){
    $old=$ErrorActionPreference
    try {$ErrorActionPreference='Continue'; & (Join-Path $VivadoBin "$Tool.bat") @Arguments 2>&1 | ForEach-Object {$_.ToString()} | Tee-Object -FilePath $Log | ForEach-Object {Write-Host $_}; $code=$LASTEXITCODE} finally {$ErrorActionPreference=$old}
    if($code -ne 0){throw "$Tool exit=$code; see $Log"}
    if((Get-Content -LiteralPath $Log -Raw) -match '(?im)^\s*(ERROR:|FATAL\b|BR_CMP MISMATCH)'){throw "$Tool error marker; see $Log"}
}
Push-Location -LiteralPath $run
try {
    Invoke-XTool 'xvlog' (@('-sv','-i',(Join-Path $Repo 'rtl/common'),'-i',(Join-Path $Repo 'rtl_test_only'))+@($files)) 'compile.txt'
    Invoke-XTool 'xelab' @('tb_a_branch_compare_candidate','-s','branch_cmp','-timescale','1ns/1ps') 'elab.txt'
    Invoke-XTool 'xsim' @('branch_cmp','-runall') 'sim.txt'
    if((Get-Content -LiteralPath 'sim.txt' -Raw) -notmatch '(?m)^BR_CMP VERIFIED PASS CHECKS=82944 ERRORS=0\s*$'){throw 'PASS marker missing'}
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File).Hash -ne $h.SHA256){throw "Source changed: $($h.File)"}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    Write-Host 'BR_CMP CANDIDATE UNIT VERIFIED PASS'
} finally {Pop-Location; Write-Host "Evidence: $run"}
