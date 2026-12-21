# Icarus Pango addition — Apache-2.0
#
# Reads or bumps pubspec.yaml version for a Windows release.

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('none', 'patch', 'minor', 'major')]
  [string]$Bump,
  [string]$RepoRoot,
  [string]$ExactVersion
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

$pubspec = Join-Path $RepoRoot 'pubspec.yaml'
$raw = Get-Content -LiteralPath $pubspec -Raw
$match = [regex]::Match($raw, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\b')
if (-not $match.Success) {
  throw "Could not parse version from $pubspec"
}

$major = [int]$match.Groups[1].Value
$minor = [int]$match.Groups[2].Value
$patch = [int]$match.Groups[3].Value
$build = [int]$match.Groups[4].Value
$changed = $false

if (-not [string]::IsNullOrWhiteSpace($ExactVersion)) {
  $exact = [regex]::Match($ExactVersion.TrimStart('v'), '^(\d+)\.(\d+)\.(\d+)$')
  if (-not $exact.Success) {
    throw "ExactVersion must look like 1.2.3 (got: $ExactVersion)"
  }
  $major = [int]$exact.Groups[1].Value
  $minor = [int]$exact.Groups[2].Value
  $patch = [int]$exact.Groups[3].Value
  if ("$major.$minor.$patch" -ne "$($match.Groups[1].Value).$($match.Groups[2].Value).$($match.Groups[3].Value)") {
    $build = $build + 1
    $changed = $true
  }
}
elseif ($Bump -eq 'patch') {
  $patch++
  $build++
  $changed = $true
}
elseif ($Bump -eq 'minor') {
  $minor++
  $patch = 0
  $build++
  $changed = $true
}
elseif ($Bump -eq 'major') {
  $major++
  $minor = 0
  $patch = 0
  $build++
  $changed = $true
}

$versionName = "$major.$minor.$patch"
$full = "$versionName+$build"

if ($changed) {
  $updated = [regex]::Replace($raw, '(?m)^version:\s*\d+\.\d+\.\d+\+\d+\b', "version: $full")
  Set-Content -LiteralPath $pubspec -Value $updated -NoNewline
}

Write-Host "version=$versionName"
Write-Host "build=$build"
Write-Host "full=$full"
Write-Host "changed=$changed"
if ($env:GITHUB_OUTPUT) {
  "version=$versionName" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "build=$build" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "full=$full" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "tag=v$versionName" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
  "changed=$changed" | Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
}
