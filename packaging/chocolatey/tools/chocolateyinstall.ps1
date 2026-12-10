$ErrorActionPreference = 'Stop'

$packageName    = 'aps-rozliczenia'
$version        = '1.0.0'
$url64          = 'https://github.com/jzaluska/aps_rozliczenia/releases/download/v1.0.0/aps_rozliczenia-1.0.0-windows-x64-setup.exe'
$checksum64     = 'REPLACE_WITH_RELEASE_SHA256'

$packageArgs = @{
  packageName    = $packageName
  fileType       = 'exe'
  url64bit       = $url64
  checksum64     = $checksum64
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /ALLUSERS'
  validExitCodes = @(0)
  softwareName   = 'APS Rozliczenia*'
}

Install-ChocolateyPackage @packageArgs
