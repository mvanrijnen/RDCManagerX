# Packs the Release build into a zip for a GitHub release: RDCManagerX-<version>-win64.zip with RDCManagerX.exe and
# LICENSE (the MIT license must travel with the binary). The exe is never published on its own.
# The version comes from the exe's version info; the zip goes to Win64\Release (git-ignored).
# Also writes Win64\Release\version.json, the small asset the update check downloads first (GitHub counts its
# downloads: that is the number of update checks). Upload it with the zip.
# Prints the SHA-256 of the zip and of the exe for the release notes.
# The exe is signed first when a certificate is configured (mvrCommon's tools\sign-certumcloud.ps1); the hashes are of
# the signed files.
# Version check and version.json come from mvrCommon's tools\Release.psm1.
param([string]$Root = (Join-Path $PSScriptRoot '..'))

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
Import-Module (Join-Path $Root '3thParty\mvrCommon\tools\Release.psm1') -Force
$exe = Join-Path $Root 'Win64\Release\RDCManagerX.exe'
if (-not (Test-Path $exe)) { throw "No Release build found: $exe" }

$version = Get-ExeVersion -Path $exe -Pattern '^\d{4}\.\d{2}\.\d{2}\.\d{3}$'
# Sign before packing (no-op without a configured certificate); an exe that already has a valid signature is kept.
$sign = Join-Path $Root '3thParty\mvrCommon\tools\sign-certumcloud.ps1'
if ((& $sign -IsConfigured) -eq 'yes' -and (Get-AuthenticodeSignature $exe).Status -ne 'Valid') {
  & $sign -Description 'RDCManagerX' -Url 'https://github.com/mvanrijnen/RDCManagerX' $exe
}
$signed = (Get-AuthenticodeSignature $exe).Status -eq 'Valid'
$zip = Join-Path $Root "Win64\Release\RDCManagerX-$version-win64.zip"
$staging = Join-Path ([IO.Path]::GetTempPath()) "rdcmx-release-$version"

Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $staging | Out-Null
Copy-Item $exe $staging
Copy-Item (Join-Path $Root 'LICENSE') $staging
Remove-Item $zip -Force -ErrorAction SilentlyContinue
Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zip -CompressionLevel Optimal
Remove-Item $staging -Recurse -Force

# Same fields as the GitHub API answer, so the app parses both the same way (TUpdateCheck.ParseRelease).
$versionJson = New-VersionJson -Repo 'mvanrijnen/RDCManagerX' -Version $version -OutputDir (Join-Path $Root 'Win64\Release')

Write-Output "Zip:     $zip"
Write-Output "Asset:   $versionJson"
Write-Output "Version: $version"
Write-Output "Signed:  $signed"
Write-Output ("SHA-256 zip: " + (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower())
Write-Output ("SHA-256 exe: " + (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower())
