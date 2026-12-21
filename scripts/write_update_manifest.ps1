# Icarus Pango addition — Apache-2.0
#
# Writes latest.json and SHA256SUMS.txt next to the Windows installer.

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$InstallerPath,
  [Parameter(Mandatory = $true)]
  [string]$Version,
  [Parameter(Mandatory = $true)]
  [int]$BuildNumber,
  [string]$Tag = "v$Version",
  [string]$Notes = '',
  [string]$DownloadBaseUrl = 'https://downloads.pango-coach.app/windows/stable',
  [switch]$Mandatory,
  [string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $InstallerPath)) {
  throw "Installer not found: $InstallerPath"
}

$file = Get-Item -LiteralPath $InstallerPath
$hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
$size = [int64]$file.Length
$out = if ([string]::IsNullOrWhiteSpace($OutputDir)) { $file.Directory.FullName } else { $OutputDir }
New-Item -ItemType Directory -Force -Path $out | Out-Null

$versionedName = "PangoComms-Setup-$Version.exe"
$url = "$DownloadBaseUrl/$versionedName"
$publishedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')

$manifest = [ordered]@{
  version     = $Version
  buildNumber = $BuildNumber
  tag         = $Tag
  publishedAt = $publishedAt
  notes       = $Notes
  url         = $url
  sha256      = $hash
  size        = $size
  mandatory   = [bool]$Mandatory
}

$latestPath = Join-Path $out 'latest.json'
$sumsPath = Join-Path $out 'SHA256SUMS.txt'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$latestJson = ($manifest | ConvertTo-Json -Depth 4) + "`n"
[System.IO.File]::WriteAllText($latestPath, $latestJson, $utf8NoBom)

$stableName = 'PangoComms-Setup.exe'
$sumsText = @(
  "$hash  $versionedName"
  "$hash  $stableName"
) -join "`n"
[System.IO.File]::WriteAllText($sumsPath, $sumsText + "`n", $utf8NoBom)

Write-Host "sha256=$hash"
Write-Host "size=$size"
Write-Host "latest=$latestPath"
Write-Host "sums=$sumsPath"
if ($env:GITHUB_OUTPUT) {
  "sha256=$hash" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "size=$size" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "latest=$latestPath" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "sums=$sumsPath" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "url=$url" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
}
