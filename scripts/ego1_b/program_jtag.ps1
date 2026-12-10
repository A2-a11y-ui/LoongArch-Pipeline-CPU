[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateScript({ (Test-Path -LiteralPath $_ -PathType Leaf) -and $_ -match '\.bit$' })]
    [string]$Bitstream,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$SHA256,
    [string]$VivadoBin = 'D:/Xilinx/Vivado/2019.1/bin',
    [switch]$Preflight
)
$ErrorActionPreference = 'Stop'
$image = Get-Item -LiteralPath $Bitstream
$actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $image.FullName).Hash
if ($actual -ne $SHA256) { throw "Bitstream SHA-256 mismatch for $($image.FullName)" }

$reader = [IO.BinaryReader]::new($image.OpenRead())
try {
    $magicLength = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
    [void]$reader.ReadBytes($magicLength)
    if ($reader.ReadByte() -ne 0 -or $reader.ReadByte() -ne 1 -or $reader.ReadByte() -ne 97) {
        throw 'Invalid Xilinx BIT design header'
    }
    $designLength = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
    [void]$reader.ReadBytes($designLength)
    if ($reader.ReadByte() -ne 98) { throw 'Invalid Xilinx BIT device header' }
    $partLength = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
    $part = [Text.Encoding]::ASCII.GetString($reader.ReadBytes($partLength)).Trim([char]0)
} finally { $reader.Dispose() }
if ($part -notin @('7a35tcsg324', 'xc7a35tcsg324')) { throw "Unexpected BIT device $part" }
Write-Host "EGO1 BIT preflight PASS PART=$part BYTES=$($image.Length) SHA256=$actual"
if ($Preflight) { return }

$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('build/ego1_b/' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff') + '_JTAG')
$vivado = (Resolve-Path -LiteralPath (Join-Path $VivadoBin 'vivado.bat')).Path
$tcl = Join-Path $PSScriptRoot 'program_jtag.tcl'
New-Item -ItemType Directory -Path $run | Out-Null
[pscustomobject]@{ File=$image.FullName; SHA256=$actual; Part=$part; Bytes=$image.Length } |
    Export-Csv -NoTypeInformation -LiteralPath (Join-Path $run 'bitstream.csv')
Push-Location -LiteralPath $run
try {
    $ErrorActionPreference = 'Continue'
    & $vivado -mode batch -source $tcl -tclargs $image.FullName 2>&1 |
        ForEach-Object { $_.ToString() } | Tee-Object -FilePath 'program.txt' | Out-Host
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($exitCode -ne 0 -or -not (Select-String -LiteralPath 'program.txt' -Pattern '^EGO1 JTAG CONFIGURED ')) {
        throw "JTAG programming failed. See $run/program.txt"
    }
} finally {
    Pop-Location
}
Write-Host "JTAG log $run"
