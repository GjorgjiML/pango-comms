# Icarus Pango addition — Apache-2.0
#
# Builds PangoComms-Setup-<version>.exe (and a stable PangoComms-Setup.exe copy)
# from the Flutter Windows Release output plus the sidecar project tree.

[CmdletBinding()]
param(
  [ValidateSet('Debug', 'Profile', 'Release')]
  [string]$Configuration = 'Release',
  [string]$RepoRoot,
  [string]$InnoSetupCompiler
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

function Get-PubspecVersion {
  param([string]$Path)
  $line = Select-String -Path $Path -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\b'
  if ($null -eq $line -or $line.Matches.Count -eq 0) {
    throw "Could not parse version from $Path"
  }
  [pscustomobject]@{
    Name = $line.Matches[0].Groups[1].Value
    Build = $line.Matches[0].Groups[2].Value
  }
}

function Find-Iscc {
  param([string]$Explicit)
  if (-not [string]::IsNullOrWhiteSpace($Explicit) -and (Test-Path -LiteralPath $Explicit)) {
    return (Resolve-Path -LiteralPath $Explicit).Path
  }
  $candidates = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
    "${env:LOCALAPPDATA}\Programs\Inno Setup 6\ISCC.exe"
  )
  foreach ($path in $candidates) {
    if (Test-Path -LiteralPath $path) { return $path }
  }
  $onPath = Get-Command iscc.exe -ErrorAction SilentlyContinue
  if ($null -ne $onPath) { return $onPath.Source }
  throw 'Inno Setup 6 (ISCC.exe) was not found. Install it or pass -InnoSetupCompiler.'
}

$version = Get-PubspecVersion -Path (Join-Path $RepoRoot 'pubspec.yaml')
$sourceDir = Join-Path $RepoRoot "build\windows\x64\runner\$Configuration"
$sidecarDir = Join-Path $RepoRoot 'sidecar'
$outputDir = Join-Path $RepoRoot 'build\installer'
$iss = Join-Path $RepoRoot 'installer\pango_comms.iss'
$exeName = 'pango.exe'

if (-not (Test-Path -LiteralPath (Join-Path $sourceDir $exeName))) {
  throw "Missing $exeName under $sourceDir. Run: flutter build windows --release"
}
if (-not (Test-Path -LiteralPath (Join-Path $sidecarDir 'pyproject.toml'))) {
  throw "Missing sidecar project at $sidecarDir"
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$iscc = Find-Iscc -Explicit $InnoSetupCompiler

Write-Host "Compiling installer for $($version.Name)+$($version.Build)"
Write-Host "  Source:  $sourceDir"
Write-Host "  Sidecar: $sidecarDir"
Write-Host "  Output:  $outputDir"
Write-Host "  ISCC:    $iscc"

& $iscc `
  "/DAppVersion=$($version.Name)" `
  "/DAppBuildNumber=$($version.Build)" `
  "/DSourceDir=$sourceDir" `
  "/DSidecarDir=$sidecarDir" `
  "/DOutputDir=$outputDir" `
  $iss
if ($LASTEXITCODE -ne 0) {
  throw "ISCC failed with exit code $LASTEXITCODE"
}

$versioned = Join-Path $outputDir "PangoComms-Setup-$($version.Name).exe"
$stable = Join-Path $outputDir 'PangoComms-Setup.exe'
if (-not (Test-Path -LiteralPath $versioned)) {
  throw "Expected installer was not produced: $versioned"
}
Copy-Item -LiteralPath $versioned -Destination $stable -Force
Write-Host "Installer ready:"
Write-Host "  $versioned"
Write-Host "  $stable"
