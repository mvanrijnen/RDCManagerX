# Authenticode signing for release files (exe, setup.exe and its uninstaller, msi). Called by make-release-zip.ps1 and
# make-installers.ps1 (Inno Setup calls it through its SignTool directive).
#
# The certificate: Certum "Open Source Code Signing in the Cloud" (SimplySign). SimplySign Desktop must be running
# and logged in (code from the phone app); it puts the certificate in the Windows certificate store, so signtool finds
# it by thumbprint. Nothing about the certificate is in git: the thumbprint comes from
#   - the environment variable RDCMX_SIGN_THUMBPRINT, or
#   - Tools\signing.local.json (git-ignored): {"thumbprint": "<SHA-1 thumbprint>", "timestampUrl": "http://time.certum.pl"}
# Without either, nothing is signed: -IsConfigured prints "no" and signing a file only prints a note, so a build
# without the certificate still works (the release then says "not code-signed").
#
#   sign.ps1 -IsConfigured          prints yes/no
#   sign.ps1 <file> [<file> ...]    signs (SHA-256, RFC 3161 timestamp) and verifies each file; stops on any error
param(
  [switch]$IsConfigured,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files
)

$ErrorActionPreference = 'Stop'

function Get-SigningConfig {
  $thumbprint = $env:RDCMX_SIGN_THUMBPRINT
  $timestampUrl = 'http://time.certum.pl'
  $file = Join-Path $PSScriptRoot 'signing.local.json'
  if (Test-Path $file) {
    $json = Get-Content -Raw $file | ConvertFrom-Json
    if (-not $thumbprint -and $json.thumbprint) { $thumbprint = [string]$json.thumbprint }
    if ($json.timestampUrl) { $timestampUrl = [string]$json.timestampUrl }
  }
  if ($thumbprint) { $thumbprint = ($thumbprint -replace '[^0-9A-Fa-f]', '').ToUpper() }
  if ($thumbprint -and $thumbprint.Length -ne 40) { throw "Signing thumbprint must be 40 hex characters (SHA-1), got '$thumbprint'" }
  return [pscustomobject]@{ Thumbprint = $thumbprint; TimestampUrl = $timestampUrl }
}

function Find-SignTool {
  $kits = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
  if (Test-Path $kits) {
    $found = Get-ChildItem $kits -Directory | Where-Object { $_.Name -match '^\d+\.' } | Sort-Object { [version]$_.Name } -Descending |
      ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($found) { return $found }
  }
  $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  throw 'signtool.exe not found: install the Windows SDK (signing tools)'
}

$config = Get-SigningConfig
if ($IsConfigured) {
  if ($config.Thumbprint) { 'yes' } else { 'no' }
  exit 0
}
if (-not $Files) { throw 'No files to sign' }
if (-not $config.Thumbprint) {
  Write-Output "Not signed (no certificate configured): $($Files -join ', ')"
  exit 0
}

$signtool = Find-SignTool
foreach ($file in $Files) {
  if (-not (Test-Path $file)) { throw "File to sign not found: $file" }
  & $signtool sign /sha1 $config.Thumbprint /fd SHA256 /tr $config.TimestampUrl /td SHA256 /d 'RDCManagerX' /du 'https://github.com/mvanrijnen/RDCManagerX' $file
  if ($LASTEXITCODE -ne 0) { throw "signtool sign failed for $file ($LASTEXITCODE). Is SimplySign Desktop running and logged in?" }
  & $signtool verify /pa $file | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Signature of $file does not verify ($LASTEXITCODE)" }
  Write-Output "Signed: $file"
}
