# Builds the PDF of the manual, in Dutch and English (Docs\RDCManagerX-Handleiding.pdf and Docs\RDCManagerX-Manual.pdf),
# printed with Microsoft Edge (headless, no header/footer, so no local path ends up in the PDF).
# The manual is not embedded in the exe: Help > Online manual (F1) opens https://mvanrijnen.github.io/RDCManagerX/,
# which .github/workflows/pages.yml publishes from Docs (HTML and these PDFs). The Windows help (CHM) was dropped
# (user decision 2026-12-08).
param([string]$Root = (Join-Path $PSScriptRoot '..'))

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
$docs = Join-Path $Root 'Docs'
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge not found: it prints the PDFs' }

foreach ($source in 'RDCManagerX-Handleiding.html', 'RDCManagerX-Manual.html') {
  $sourceFile = Join-Path $docs $source
  $pdf = [IO.Path]::ChangeExtension($sourceFile, '.pdf')
  $profileDir = Join-Path ([IO.Path]::GetTempPath()) 'rdcmx-edge-pdf'
  $url = 'file:///' + $sourceFile.Replace('\', '/')
  # Start-Process: Edge writes harmless messages to stderr, which Windows PowerShell 5.1 would turn into errors.
  $edgeArgs = @('--headless', '--disable-gpu', '--no-pdf-header-footer', "`"--user-data-dir=$profileDir`"", "`"--print-to-pdf=$pdf`"", "`"$url`"")
  Start-Process -FilePath $edge -ArgumentList $edgeArgs -Wait -WindowStyle Hidden
  Write-Output "PDF -> $pdf"
}
