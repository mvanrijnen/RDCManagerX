# Generates the package manifests for winget, Chocolatey and Scoop from a published GitHub release (#30):
#   Packaging\winget\mvanrijnen.RDCManagerX*.yaml   copy to microsoft/winget-pkgs:
#                                                   manifests\m\mvanrijnen\RDCManagerX\<version>\
#   Packaging\chocolatey\                           rdcmanagerx.nuspec + tools\ (choco pack; choco push)
#   bucket\rdcmanagerx.json                         Scoop bucket in this repository:
#                                                   scoop bucket add rdcmanagerx https://github.com/mvanrijnen/RDCManagerX
# The URLs and SHA-256 hashes come from the release on GitHub (asset digests), never from the local Win64\Release
# files: those may have been rebuilt after the upload. The MSI is downloaded once to read its ProductCode and is
# checked against its digest. Needs gh (logged in). Run after the release is published (github skill) and commit the
# result. Submitting (winget-pkgs pull request, choco push) is done by .github/workflows/packages.yml (#48), which
# runs this script on GitHub when a release is published.
#   powershell -NoProfile -File Tools\make-packages.ps1                 latest release
#   powershell -NoProfile -File Tools\make-packages.ps1 -Tag v2026.12.08.018
#   ... -Validate                                                        also winget validate and choco pack
param(
  [string]$Tag = '',
  [switch]$Validate,
  [string]$Root = (Join-Path $PSScriptRoot '..')
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
$repo = 'mvanrijnen/RDCManagerX'
$packageId = 'mvanrijnen.RDCManagerX'
# Never change these: they come from Installer\RDCManagerX.iss (AppId) and Installer\RDCManagerX.wxs (UpgradeCode).
$innoProductCode = '{8F1E5398-8E37-44DC-AC38-62A63E5F5ED8}_is1'
$msiUpgradeCode = '{D4F03411-290E-414E-A2D7-511285569430}'

$shortEn = 'RDP connection manager in the style of RDCMan, with dynamic resolution, split view, SSH and Tailscale/WireGuard routes.'
$shortNl = 'RDP-verbindingsbeheer in de stijl van RDCMan, met dynamische resolutie, gesplitst scherm, SSH en Tailscale/WireGuard-routes.'
$descriptionEn = @'
An RDP connection manager in the style of Microsoft Remote Desktop Connection Manager (RDCMan). It reads and writes RDCMan .rdg files and also has its own format, .rdcx.
The main difference from RDCMan is dynamic resolution: the remote session follows the size of the window. RDCManagerX also has a multi-view (split screen with several sessions side by side), a password vault, Wake-on-LAN, an optional reachability check in the tree, routes via Tailscale, a WireGuard tunnel or an RD Gateway, Active Directory linked groups, and terminal tabs for SSH, PowerShell remoting and local shells next to the RDP sessions.
'@
$descriptionNl = @'
Een RDP-verbindingsbeheerder in de stijl van Microsoft Remote Desktop Connection Manager (RDCMan). Leest en schrijft RDCMan-.rdg-bestanden en heeft een eigen formaat, .rdcx.
Het grootste verschil met RDCMan is dynamische resolutie: de externe sessie volgt de grootte van het venster. Verder: een gesplitst scherm met meerdere sessies naast elkaar, een wachtwoordkluis, Wake-on-LAN, een optionele bereikbaarheidscontrole in de boom, routes via Tailscale, een WireGuard-tunnel of een RD Gateway, groepen gekoppeld aan Active Directory, en terminaltabs voor SSH, PowerShell remoting en lokale shells naast de RDP-sessies.
'@
$tags = @('rdp', 'remote-desktop', 'rdcman', 'rdp-client', 'rdp-manager', 'tailscale', 'wireguard', 'ssh', 'active-directory', 'rd-gateway', 'terminal')

function Write-Text([string]$Path, [string]$Text) {
  $dir = Split-Path $Path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  # UTF-8 without BOM, CRLF (winget, NuGet and Scoop all read that).
  [IO.File]::WriteAllText($Path, ($Text -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($false)))
}

function Get-MsiProperty([string]$Path, [string]$Name) {
  $installer = New-Object -ComObject WindowsInstaller.Installer
  try {
    $db = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($Path, 0))
    $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @("SELECT Value FROM Property WHERE Property='$Name'"))
    $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null) | Out-Null
    $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
    if ($null -eq $record) { throw "MSI property $Name not found" }
    $value = $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, 1)
    $view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null) | Out-Null
    return $value
  } finally {
    [Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) | Out-Null
  }
}

# --- The release on GitHub -------------------------------------------------------------------------------------
$endpoint = if ($Tag) { "repos/$repo/releases/tags/$Tag" } else { "repos/$repo/releases/latest" }
$release = (& gh api $endpoint) | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $release) { throw "Release not found: $endpoint" }
$Tag = $release.tag_name
if ($Tag -notmatch '^v(\d{4})\.(\d{2})\.(\d{2})\.(\d{3})$') { throw "Unexpected tag: $Tag" }
$version = $Tag.Substring(1)
# NuGet drops leading zeros in version parts; give Chocolatey the normalized form.
$chocoVersion = '{0}.{1}.{2}.{3}' -f [int]$Matches[1], [int]$Matches[2], [int]$Matches[3], [int]$Matches[4]
$releaseDate = ([datetime]$release.published_at).ToUniversalTime().ToString('yyyy-MM-dd')
$releaseUrl = $release.html_url

function Get-Asset([string]$Name) {
  $asset = $release.assets | Where-Object { $_.name -eq $Name }
  if (-not $asset) { throw "Release $Tag has no asset $Name" }
  if ($asset.digest -notmatch '^sha256:([0-9a-f]{64})$') { throw "Asset $Name has no SHA-256 digest on GitHub" }
  return [pscustomobject]@{ Url = $asset.browser_download_url; Sha256 = $Matches[1].ToUpperInvariant() }
}
$setup = Get-Asset "RDCManagerX-$version-setup.exe"
$msi = Get-Asset "RDCManagerX-$version-win64.msi"
$zip = Get-Asset "RDCManagerX-$version-win64.zip"

# The MSI's ProductCode changes with every build: read it from the published file.
$temp = Join-Path ([IO.Path]::GetTempPath()) ("rdcmx-packages-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $temp | Out-Null
try {
  $msiFile = Join-Path $temp 'package.msi'
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -UseBasicParsing -Uri $msi.Url -OutFile $msiFile
  if ((Get-FileHash -Algorithm SHA256 $msiFile).Hash -ne $msi.Sha256) { throw 'Downloaded MSI does not match its GitHub digest' }
  $msiProductCode = Get-MsiProperty $msiFile 'ProductCode'
  $msiUpgradeCodeFound = Get-MsiProperty $msiFile 'UpgradeCode'
  if ($msiUpgradeCodeFound -ne $msiUpgradeCode) { throw "MSI UpgradeCode $msiUpgradeCodeFound, expected $msiUpgradeCode" }
} finally {
  Remove-Item -Recurse -Force $temp -ErrorAction SilentlyContinue
}

# --- winget ------------------------------------------------------------------------------------------------------
$winget = Join-Path $Root 'Packaging\winget'
$schema = '1.9.0'
$header = "# Generated by Tools\make-packages.ps1 from release $Tag. Do not edit by hand."

Write-Text (Join-Path $winget "$packageId.yaml") @"
$header
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.version.$schema.schema.json
PackageIdentifier: $packageId
PackageVersion: $version
DefaultLocale: en-US
ManifestType: version
ManifestVersion: $schema
"@

Write-Text (Join-Path $winget "$packageId.installer.yaml") @"
$header
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.installer.$schema.schema.json
PackageIdentifier: $packageId
PackageVersion: $version
MinimumOSVersion: 10.0.17763.0
FileExtensions:
- rdg
- rdcx
ReleaseDate: $releaseDate
Installers:
- Architecture: x64
  InstallerType: inno
  Scope: machine
  InstallerUrl: $($setup.Url)
  InstallerSha256: $($setup.Sha256)
  InstallerSwitches:
    Custom: /ALLUSERS
  ElevationRequirement: elevatesSelf
  ProductCode: '$innoProductCode'
- Architecture: x64
  InstallerType: inno
  Scope: user
  InstallerUrl: $($setup.Url)
  InstallerSha256: $($setup.Sha256)
  InstallerSwitches:
    Custom: /CURRENTUSER
  ProductCode: '$innoProductCode'
- Architecture: x64
  InstallerType: wix
  Scope: machine
  InstallerUrl: $($msi.Url)
  InstallerSha256: $($msi.Sha256)
  ProductCode: '$msiProductCode'
  AppsAndFeaturesEntries:
  - UpgradeCode: '$msiUpgradeCode'
- Architecture: x64
  InstallerType: zip
  NestedInstallerType: portable
  NestedInstallerFiles:
  - RelativeFilePath: RDCManagerX.exe
    PortableCommandAlias: rdcmanagerx
  InstallerUrl: $($zip.Url)
  InstallerSha256: $($zip.Sha256)
ManifestType: installer
ManifestVersion: $schema
"@

function Format-Block([string]$Text) {
  return (($Text.Trim() -split "`r?`n") | ForEach-Object { "  $_" }) -join "`n"
}
$tagLines = ($tags | ForEach-Object { "- $_" }) -join "`n"
$common = @"
Publisher: mvanrijnen
PublisherUrl: https://github.com/mvanrijnen
PublisherSupportUrl: https://github.com/$repo/issues
PackageName: RDCManagerX
PackageUrl: https://github.com/$repo
License: MIT
LicenseUrl: https://github.com/$repo/blob/main/LICENSE
"@

Write-Text (Join-Path $winget "$packageId.locale.en-US.yaml") @"
$header
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.defaultLocale.$schema.schema.json
PackageIdentifier: $packageId
PackageVersion: $version
PackageLocale: en-US
$common
ShortDescription: $shortEn
Description: |-
$(Format-Block $descriptionEn)
Moniker: rdcmanagerx
Tags:
$tagLines
ReleaseNotesUrl: $releaseUrl
Documentations:
- DocumentLabel: Manual
  DocumentUrl: https://mvanrijnen.github.io/RDCManagerX/
ManifestType: defaultLocale
ManifestVersion: $schema
"@

Write-Text (Join-Path $winget "$packageId.locale.nl-NL.yaml") @"
$header
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.locale.$schema.schema.json
PackageIdentifier: $packageId
PackageVersion: $version
PackageLocale: nl-NL
$common
ShortDescription: $shortNl
Description: |-
$(Format-Block $descriptionNl)
ReleaseNotesUrl: $releaseUrl
Documentations:
- DocumentLabel: Handleiding
  DocumentUrl: https://mvanrijnen.github.io/RDCManagerX/
ManifestType: locale
ManifestVersion: $schema
"@

# --- Chocolatey --------------------------------------------------------------------------------------------------
$choco = Join-Path $Root 'Packaging\chocolatey'
$escapedDescription = [Security.SecurityElement]::Escape($descriptionEn.Trim())
Write-Text (Join-Path $choco 'rdcmanagerx.nuspec') @"
<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by Tools\make-packages.ps1 from release $Tag. Do not edit by hand. -->
<package xmlns="http://schemas.microsoft.com/packaging/2015/06/nuspec.xsd">
  <metadata>
    <id>rdcmanagerx</id>
    <version>$chocoVersion</version>
    <title>RDCManagerX</title>
    <authors>mvanrijnen</authors>
    <owners>mvanrijnen</owners>
    <projectUrl>https://github.com/$repo</projectUrl>
    <packageSourceUrl>https://github.com/$repo/tree/main/Packaging/chocolatey</packageSourceUrl>
    <projectSourceUrl>https://github.com/$repo</projectSourceUrl>
    <docsUrl>https://mvanrijnen.github.io/RDCManagerX/</docsUrl>
    <bugTrackerUrl>https://github.com/$repo/issues</bugTrackerUrl>
    <iconUrl>https://raw.githubusercontent.com/$repo/main/Docs/images/RDCManagerX.png</iconUrl>
    <licenseUrl>https://github.com/$repo/blob/main/LICENSE</licenseUrl>
    <requireLicenseAcceptance>false</requireLicenseAcceptance>
    <tags>$($tags -join ' ')</tags>
    <summary>$([Security.SecurityElement]::Escape($shortEn))</summary>
    <description>$escapedDescription</description>
    <releaseNotes>$releaseUrl</releaseNotes>
  </metadata>
  <files>
    <file src="tools\**" target="tools" />
  </files>
</package>
"@

Write-Text (Join-Path $choco 'tools\chocolateyinstall.ps1') @"
# Generated by Tools\make-packages.ps1 from release $Tag. Do not edit by hand.
# Installs the per-machine MSI from the GitHub release; Chocolatey uninstalls it through its MSI entry.
`$ErrorActionPreference = 'Stop'
`$packageArgs = @{
  packageName    = `$env:ChocolateyPackageName
  fileType       = 'msi'
  url64bit       = '$($msi.Url)'
  checksum64     = '$($msi.Sha256)'
  checksumType64 = 'sha256'
  silentArgs     = '/qn /norestart'
  validExitCodes = @(0, 3010, 1641)
}
Install-ChocolateyPackage @packageArgs
"@

# --- Scoop -------------------------------------------------------------------------------------------------------
# Written as text: ConvertTo-Json in Windows PowerShell 5.1 indents badly.
$scoopDescription = $shortEn.Replace('"', '\"')
Write-Text (Join-Path $Root 'bucket\rdcmanagerx.json') @"
{
  "version": "$version",
  "description": "$scoopDescription",
  "homepage": "https://github.com/$repo",
  "license": "MIT",
  "notes": "Settings are stored in %APPDATA%\\RDCManagerX; the embedded helper DLLs are extracted to %LOCALAPPDATA%\\RDCManagerX\\bin.",
  "architecture": {
    "64bit": {
      "url": "$($zip.Url)",
      "hash": "$($zip.Sha256.ToLowerInvariant())"
    }
  },
  "bin": "RDCManagerX.exe",
  "shortcuts": [
    ["RDCManagerX.exe", "RDCManagerX"]
  ],
  "checkver": {
    "github": "https://github.com/$repo"
  },
  "autoupdate": {
    "architecture": {
      "64bit": {
        "url": "https://github.com/$repo/releases/download/v`$version/RDCManagerX-`$version-win64.zip"
      }
    }
  }
}
"@
# The bucket file must stay valid JSON.
Get-Content -Raw (Join-Path $Root 'bucket\rdcmanagerx.json') | ConvertFrom-Json | Out-Null

Write-Host "Manifests for $Tag written (winget $version, Chocolatey $chocoVersion, Scoop $version); MSI ProductCode $msiProductCode."

if ($Validate) {
  & winget validate --manifest $winget
  if ($LASTEXITCODE -ne 0) { throw 'winget validate failed' }
  $out = Join-Path $Root 'Win64\Release'
  & choco pack (Join-Path $choco 'rdcmanagerx.nuspec') --out $out
  if ($LASTEXITCODE -ne 0) { throw 'choco pack failed' }
}
