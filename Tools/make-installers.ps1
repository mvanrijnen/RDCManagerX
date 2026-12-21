# Builds the installable versions of the Release build, next to the portable zip (make-release-zip.ps1):
#   Win64\Release\RDCManagerX-<version>-setup.exe   Inno Setup (Installer\RDCManagerX.iss): all users or only me
#   Win64\Release\RDCManagerX-<version>-win64.msi   WiX 5 (Installer\RDCManagerX.wxs): per machine, for Intune/GPO
# Both install RDCManagerX.exe with tsbridge.dll and WebView2Loader.dll next to it (the exe uses them when their
# SHA-256 matches its build, so nothing is extracted to the profile) plus LICENSE.
# The DLLs are checked against the hashes the exe was built with (Source\RdcmX.TsBridgeHash.inc, RdcmX.WebView2.pas).
# Tools: Inno Setup 6 (winget install JRSoftware.InnoSetup) and WiX 5 (dotnet tool install --global wix --version 5.0.2,
# then wix extension add -g WixToolset.UI.wixext/5.0.2). WiX 6+ needs a separate license (OSMF EULA): stay on 5.
# Prints the SHA-256 of both for the release notes.
# With a configured certificate (mvrCommon's tools\sign-certumcloud.ps1) the exe, the setup.exe with its uninstaller and the msi are signed.
# tsbridge.dll stays unsigned on purpose: the exe pins it by SHA-256 and the tsbridge workflow checks a reproducible
# build; WebView2Loader.dll is signed by Microsoft.
# Version check, MSI version, tool lookup and the license RTF come from mvrCommon's tools\Release.psm1.
param([string]$Root = (Join-Path $PSScriptRoot '..'))

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
Import-Module (Join-Path $Root '3thParty\mvrCommon\tools\Release.psm1') -Force
$release = Join-Path $Root 'Win64\Release'
$exe = Join-Path $release 'RDCManagerX.exe'
if (-not (Test-Path $exe)) { throw "No Release build found: $exe" }
$version = Get-ExeVersion -Path $exe -Pattern '^\d{4}\.\d{2}\.\d{2}\.\d{3}$'
# MSI version yy.mm.(dd*1000+xxx): the build counter restarts every day (version.config.json "counter": "daily").
$msiVersion = ConvertTo-MsiVersion -Version $version -DailyCounter

# Find-Tool throws when a tool is missing: see the header of this script for how to install it.
$iscc = Find-Tool 'ISCC.exe' @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe")
$wix = Find-Tool 'wix.exe' @("$env:USERPROFILE\.dotnet\tools\wix.exe")
$wixVersion = (& $wix --version)
if ($wixVersion -notmatch '^5\.') { throw "WiX 5 expected, found $wixVersion (WiX 6+ needs the OSMF EULA)" }

function Get-PinnedHash([string]$file, [string]$constant) {
  $text = Get-Content -Raw -Encoding UTF8 (Join-Path $Root $file)
  if ($text -notmatch "$constant\s*=\s*'([0-9a-f]{64})'") { throw "$constant not found in $file" }
  return $Matches[1]
}

$sign = Join-Path $Root '3thParty\mvrCommon\tools\sign-certumcloud.ps1'
# Hashtable splatting: an array would pass '-Description' as a plain value, not as the parameter name.
$signArgs = @{ Description = 'RDCManagerX'; Url = 'https://github.com/mvanrijnen/RDCManagerX' }
$signing = (& $sign -IsConfigured) -eq 'yes'
if ($signing -and (Get-AuthenticodeSignature $exe).Status -ne 'Valid') { & $sign @signArgs $exe }

# Stage the files, each checked against the hash the exe expects.
$stage = Join-Path ([IO.Path]::GetTempPath()) "rdcmx-installer-$version"
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item $exe $stage
Copy-Item (Join-Path $Root 'LICENSE') $stage
Copy-Item (Join-Path $Root 'Source\Terminal\WebView2Loader.dll') $stage
$gz = [IO.File]::OpenRead((Join-Path $Root 'Bridge\bin\Win64\tsbridge.dll.gz'))
try {
  $unzip = New-Object IO.Compression.GZipStream($gz, [IO.Compression.CompressionMode]::Decompress)
  $out = [IO.File]::Create((Join-Path $stage 'tsbridge.dll'))
  try { $unzip.CopyTo($out) } finally { $out.Dispose(); $unzip.Dispose() }
} finally { $gz.Dispose() }
foreach ($pin in @(@('tsbridge.dll', 'Source\RdcmX.TsBridgeHash.inc', 'cTsBridgeSha256'), @('WebView2Loader.dll', 'Source\RdcmX.WebView2.pas', 'cWebView2LoaderSha256'))) {
  $expected = Get-PinnedHash $pin[1] $pin[2]
  $actual = (Get-FileHash -Algorithm SHA256 (Join-Path $stage $pin[0])).Hash.ToLower()
  if ($actual -ne $expected) { throw "$($pin[0]): SHA-256 $actual, the exe expects $expected (rebuild the exe or the DLL)" }
}

# License page of the MSI (RTF from LICENSE).
$rtf = ConvertTo-LicenseRtf -LicenseFile (Join-Path $Root 'LICENSE') -OutputFile (Join-Path $stage 'License.rtf')

$icon = Join-Path $Root 'RDCManagerX.ico'
$setup = Join-Path $release "RDCManagerX-$version-setup.exe"
$msi = Join-Path $release "RDCManagerX-$version-win64.msi"
Remove-Item $setup, $msi -Force -ErrorAction SilentlyContinue

$isccArgs = @('/Q', "/DAppVersion=$version", "/DStageDir=$stage", "/DOutputDir=$release", "/DIconFile=$icon")
if ($signing) {
  # Inno Setup signs the uninstaller and the setup.exe through this tool ($q = quote, $f = quoted file name).
  $isccArgs += @('/DSignToolName=rdcmx', ('/Srdcmx=powershell.exe -NoProfile -ExecutionPolicy Bypass -File $q' + $sign + '$q -Description ' + $signArgs.Description + ' -Url ' + $signArgs.Url + ' $f'))
}
& $iscc @isccArgs (Join-Path $Root 'Installer\RDCManagerX.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }

& $wix build -arch x64 -ext WixToolset.UI.wixext -d "ProductVersion=$msiVersion" -d "FullVersion=$version" -d "StageDir=$stage" -d "IconFile=$icon" -d "LicenseRtf=$rtf" -o $msi (Join-Path $Root 'Installer\RDCManagerX.wxs')
if ($LASTEXITCODE -ne 0) { throw "wix build failed ($LASTEXITCODE)" }
Remove-Item ([IO.Path]::ChangeExtension($msi, '.wixpdb')) -Force -ErrorAction SilentlyContinue
if ($signing) { & $sign @signArgs $msi }
Remove-Item $stage -Recurse -Force

Write-Output "Setup:   $setup"
Write-Output "MSI:     $msi (ProductVersion $msiVersion)"
Write-Output "Version: $version"
Write-Output ("Signed:  exe {0}, setup {1}, msi {2}" -f (Get-AuthenticodeSignature $exe).Status, (Get-AuthenticodeSignature $setup).Status, (Get-AuthenticodeSignature $msi).Status)
Write-Output ("SHA-256 setup: " + (Get-FileHash -Algorithm SHA256 $setup).Hash.ToLower())
Write-Output ("SHA-256 msi:   " + (Get-FileHash -Algorithm SHA256 $msi).Hash.ToLower())
