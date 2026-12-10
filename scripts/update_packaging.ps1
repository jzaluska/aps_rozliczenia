param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^\d+\.\d+\.\d+$')]
  [string]$Version,

  [Parameter(Mandatory = $true)]
  [ValidatePattern('^[A-Fa-f0-9]{64}$')]
  [string]$InstallerSha256,

  [string]$Repo = 'jzaluska/aps_rozliczenia'
)

$ErrorActionPreference = 'Stop'
$sha = $InstallerSha256.ToUpperInvariant()
$tag = "v$Version"
$installerUrl = "https://github.com/$Repo/releases/download/$tag/aps_rozliczenia-$Version-windows-x64-setup.exe"
$releaseNotesUrl = "https://github.com/$Repo/releases/tag/$tag"

$root = Split-Path -Parent $PSScriptRoot

# 1. Update WinGet manifests
$wingetFiles = @(
  "$root\packaging\winget\APS.APSRozliczenia.yaml",
  "$root\packaging\winget\APS.APSRozliczenia.locale.pl-PL.yaml",
  "$root\packaging\winget\APS.APSRozliczenia.locale.en-US.yaml",
  "$root\packaging\winget\APS.APSRozliczenia.installer.yaml"
)

foreach ($file in $wingetFiles) {
  $content = Get-Content -Raw -Encoding UTF8 $file
  $content = $content -replace '(?m)^PackageVersion:\s+.*$', "PackageVersion: $Version"
  $content = $content -replace '(?m)^ReleaseNotesUrl:\s+.*$', "ReleaseNotesUrl: $releaseNotesUrl"
  $content = $content -replace '(?m)^(\s*)InstallerUrl:\s+.*$', "`${1}InstallerUrl: $installerUrl"
  $content = $content -replace '(?m)^(\s*)InstallerSha256:\s+.*$', "`${1}InstallerSha256: $sha"
  Set-Content -Path $file -Value $content -Encoding UTF8 -NoNewline
}

# 2. Update Chocolatey nuspec & install script
$nuspecPath = "$root\packaging\chocolatey\aps-rozliczenia.nuspec"
$nuspec = Get-Content -Raw -Encoding UTF8 $nuspecPath
$nuspec = $nuspec -replace '<version>[^<]+</version>', "<version>$Version</version>"
$nuspec = $nuspec -replace '<releaseNotes>[^<]+</releaseNotes>', "<releaseNotes>$releaseNotesUrl</releaseNotes>"
Set-Content -Path $nuspecPath -Value $nuspec -Encoding UTF8 -NoNewline

$chocoInstallPath = "$root\packaging\chocolatey\tools\chocolateyinstall.ps1"
$chocoInstall = Get-Content -Raw -Encoding UTF8 $chocoInstallPath
$chocoInstall = $chocoInstall -replace "(?m)^\`$version\s*=\s*'[^']*'", "`$version        = '$Version'"
$chocoInstall = $chocoInstall -replace "(?m)^\`$url64\s*=\s*'[^']*'", "`$url64          = '$installerUrl'"
$chocoInstall = $chocoInstall -replace "(?m)^\`$checksum64\s*=\s*'[^']*'", "`$checksum64     = '$sha'"
Set-Content -Path $chocoInstallPath -Value $chocoInstall -Encoding UTF8 -NoNewline

Write-Host "Updated WinGet and Chocolatey manifests for version $Version (SHA256=$sha)."
