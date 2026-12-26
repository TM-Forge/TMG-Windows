# Pack TMG-Windows with the latest released TMA-Windows runtime.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = $PSScriptRoot
$version = (Get-Content -Raw (Join-Path $root 'APP_VERSION')).Trim()
if (-not $version) { throw 'APP_VERSION is empty' }
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  throw 'node is required to build TMG-Windows'
}

$distRoot = if ($env:TMOS_APP_OUTPUT_ROOT) {
  Join-Path $env:TMOS_APP_OUTPUT_ROOT 'TMG'
} else {
  Join-Path $root 'dist'
}
$name = "tmg-$version"
$stage = Join-Path $distRoot $name
if (Test-Path -LiteralPath $stage) { Remove-Item -Recurse -Force -LiteralPath $stage }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

$work = Join-Path ([IO.Path]::GetTempPath()) "tmg-pack-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Force -Path $work | Out-Null

try {
  Write-Host 'Fetching TMA-Windows runtime from GitHub Releases...'
  $archive = Join-Path $work 'tma-windows.zip'
  & (Join-Path $root 'scripts\fetch_github_release.ps1') `
    -Repo 'TMA-Windows' -Pattern 'tma-windows-*.zip' -Output $archive -Tag 'latest' | Out-Null
  $extract = Join-Path $work 'tma-windows'
  Expand-Archive -LiteralPath $archive -DestinationPath $extract -Force
  $tmaExe = Get-ChildItem -LiteralPath $extract -Recurse -File -Filter 'tma.exe' | Select-Object -First 1
  if (-not $tmaExe) { throw 'TMA-Windows release archive has no tma.exe' }
  Copy-Item -Path (Join-Path $tmaExe.Directory.FullName '*') -Destination $stage -Recurse -Force
  Remove-Item -Force -LiteralPath (Join-Path $stage 'install.bat') -ErrorAction SilentlyContinue
  if (-not (Test-Path -LiteralPath (Join-Path $stage 'tma.exe'))) {
    throw 'staged TMA-Windows runtime is missing tma.exe'
  }
  $windowsVersionFile = Join-Path $stage 'APP_VERSION'
  $windowsVersion = if (Test-Path -LiteralPath $windowsVersionFile) {
    (Get-Content -Raw -LiteralPath $windowsVersionFile).Trim()
  } else {
    'latest'
  }
  Write-Host "Using TMA-Windows runtime $windowsVersion"

  Write-Host 'Fetching TMA-Linux runtime from GitHub Releases...'
  $linuxArchive = Join-Path $work 'tma-linux.tar.gz'
  & (Join-Path $root 'scripts\fetch_github_release.ps1') `
    -Repo 'TMA-Linux' -Pattern 'tma-linux-*.tar.gz' -Output $linuxArchive -Tag 'latest' | Out-Null
  $linuxExtract = Join-Path $work 'tma-linux'
  New-Item -ItemType Directory -Force -Path $linuxExtract | Out-Null
  & tar.exe -xzf $linuxArchive -C $linuxExtract
  if ($LASTEXITCODE -ne 0) { throw "tar extraction failed ($LASTEXITCODE)" }
  $linuxBin = Get-ChildItem -LiteralPath $linuxExtract -Recurse -File |
    Where-Object { $_.Name -eq 'tma' } | Select-Object -First 1
  if (-not $linuxBin) { throw 'TMA-Linux release archive has no tma binary' }
  $linuxStage = Join-Path $stage 'tma-linux'
  New-Item -ItemType Directory -Force -Path $linuxStage | Out-Null
  Copy-Item -Path (Join-Path $linuxBin.Directory.FullName '*') -Destination $linuxStage -Recurse -Force
  Remove-Item -Force -LiteralPath (Join-Path $linuxStage 'install.sh') -ErrorAction SilentlyContinue
  if (-not (Test-Path -LiteralPath (Join-Path $linuxStage 'tma'))) {
    throw 'staged TMA-Linux runtime is missing tma'
  }
  $linuxVersionFile = Join-Path $linuxStage 'APP_VERSION'
  $linuxVersion = if (Test-Path -LiteralPath $linuxVersionFile) {
    (Get-Content -Raw -LiteralPath $linuxVersionFile).Trim()
  } else {
    'latest'
  }
  Write-Host "Using TMA-Linux runtime $linuxVersion (Export Linux)"

  Write-Host 'Copying TMG server, web UI, tools and bundled engines...'
  foreach ($dir in @('server', 'public', 'tool', 'TME', 'TSL')) {
    Copy-Item -Path (Join-Path $root $dir) -Destination (Join-Path $stage $dir) -Recurse -Force
  }
  foreach ($stale in @('TME\.git', 'TME\website', 'TME\TSL', 'TME\node_modules', 'TSL\.git', 'TSL\website')) {
    Remove-Item -Recurse -Force -LiteralPath (Join-Path $stage $stale) -ErrorAction SilentlyContinue
  }
  foreach ($file in @('APP_VERSION', 'api.json', 'tsl-api.json', 'LICENSE', 'README.md',
                      'run-tmg.ps1', 'run-tmg.bat', 'install.ps1', 'install.bat')) {
    Copy-Item -Force -LiteralPath (Join-Path $root $file) -Destination (Join-Path $stage $file)
  }
  Copy-Item -Force -LiteralPath (Join-Path $root 'public\favicon.svg') -Destination (Join-Path $stage 'favicon.svg')

  & node (Join-Path $root 'scripts\inline_app_branding.cjs') $stage tmg
  if ($LASTEXITCODE -ne 0) { throw 'inline branding failed' }

  New-Item -ItemType Directory -Force -Path $distRoot | Out-Null
  $zip = Join-Path $distRoot "$name.zip"
  if (Test-Path -LiteralPath $zip) { Remove-Item -Force -LiteralPath $zip }
  Compress-Archive -LiteralPath $stage -DestinationPath $zip -Force
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
  Set-Content -LiteralPath "$zip.sha256" -Value "$hash  $name.zip" -Encoding ascii

  $setup = Join-Path $distRoot "tmg-windows-$version-setup.exe"
  Write-Host 'Building Windows setup installer...'
  & (Join-Path $root 'scripts\build-installer.ps1') -PayloadZip $zip -OutFile $setup
  if ($LASTEXITCODE -ne 0) { throw "installer build failed ($LASTEXITCODE)" }
  $setupHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $setup).Hash.ToLowerInvariant()
  Set-Content -LiteralPath "$setup.sha256" -Value "$setupHash  tmg-windows-$version-setup.exe" -Encoding ascii

  Write-Host ''
  Write-Host '==> pack finished'
  Write-Host "  bundle     $stage"
  Write-Host "  zip        $zip"
  Write-Host "  sha256     $zip.sha256"
  Write-Host "  setup      $setup"
  Write-Host "  setup sha  $setup.sha256"
} finally {
  if (Test-Path -LiteralPath $work) { Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue }
}
