# Pack TMG-Windows as a self-contained, offline-ready bundle. Embeds the
# TMA-Windows runtime, TMA-Linux runtime (Export Linux), TMR native templates,
# Node.js runtimes (Windows app + Linux export) and all editor assets.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = $PSScriptRoot
$rsaBits = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'ANDROID_RSA_BITS' -Default '2048').Trim()
if ($rsaBits -notin @('2048', '3072', '4096')) { throw "ANDROID_RSA_BITS must be 2048, 3072 or 4096 (got: $rsaBits)" }
$version = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'APP_VERSION').Trim()
if (-not $version) { throw 'APP_VERSION is empty in build-settings.conf' }
$runtimeRequested = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'RUNTIME_VERSION' -Default 'latest').Trim()
if (-not $runtimeRequested) { $runtimeRequested = 'latest' }
$runtimeVersion = (& (Join-Path $root 'scripts\fetch_tmr.ps1') -Version $runtimeRequested).Trim()
if (-not $runtimeVersion) { throw 'could not resolve TMG-Runtime release version' }
$runtimeCache = if ($env:TMG_TMR_CACHE) { $env:TMG_TMR_CACHE } else { Join-Path $root '.tmforge-cache\tmr' }
$runtimeSrc = Join-Path $runtimeCache $runtimeVersion
$nodeVersion = (& (Join-Path $root 'scripts\get_node_version.ps1')).Trim()
if (-not $nodeVersion) { throw 'NODE_VERSION is empty in build-settings.conf' }
$tmaVersion = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'TMA_VERSION' -Default 'latest').Trim()
$tmaTag = if ($tmaVersion -eq 'latest' -or $tmaVersion -match '^v') { $tmaVersion } else { "v$tmaVersion" }

$distRoot = if ($env:TMFORGE_APP_OUTPUT_ROOT) {
  Join-Path $env:TMFORGE_APP_OUTPUT_ROOT 'TMG'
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
    -Repo 'TMA-Windows' -Pattern 'tma-windows-*.zip' -Output $archive -Tag $tmaTag | Out-Null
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
    -Repo 'TMA-Linux' -Pattern 'tma-linux-*.tar.gz' -Output $linuxArchive -Tag $tmaTag | Out-Null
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

  Write-Host 'Fetching embedded Node.js runtimes (Windows app + Linux export)...'
  $nodeLines = @(& (Join-Path $root 'scripts\fetch_node.ps1') | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
  if ($nodeLines.Count -lt 2) { throw 'fetch_node.ps1 did not return both Node.js runtimes' }
  Copy-Item -Force -LiteralPath $nodeLines[0] -Destination (Join-Path $stage 'node.exe')
  Copy-Item -Force -LiteralPath $nodeLines[1] -Destination (Join-Path $stage 'node-linux')
  Write-Host 'Embedded Node.js runtimes ready'

  Write-Host "Embedding TMR $runtimeVersion native export templates (fetched at build time)..."
  foreach ($asset in @('tmr-linux', 'tmr-linux-setup', 'tmr-windows.exe', 'tmr-windows-setup.exe', 'tmr-android-template.apk', 'tmr-manifest.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $runtimeSrc $asset))) {
      throw "TMR runtime template missing from fetch cache: $runtimeSrc\$asset"
    }
  }
  $stageRuntimes = Join-Path $stage 'runtimes'
  New-Item -ItemType Directory -Force -Path $stageRuntimes | Out-Null
  Copy-Item -Path $runtimeSrc -Destination $stageRuntimes -Recurse -Force

  Write-Host 'Copying TMG server, web UI, tools, docs and bundled engines...'
  foreach ($dir in @('server', 'public', 'tool', 'docs', 'TME', 'TSL')) {
    Copy-Item -Path (Join-Path $root $dir) -Destination (Join-Path $stage $dir) -Recurse -Force
  }
  foreach ($stale in @('TME\.git', 'TME\website', 'TME\TSL', 'TME\node_modules', 'TSL\.git', 'TSL\website')) {
    Remove-Item -Recurse -Force -LiteralPath (Join-Path $stage $stale) -ErrorAction SilentlyContinue
  }
  foreach ($file in @('api.json', 'api.en.json', 'api.th.json', 'tsl-api.json', 'tsl-api.en.json', 'tsl-api.th.json', 'LICENSE', 'README.md',
                      'run-tmg.ps1', 'run-tmg.bat', 'install.ps1', 'install.bat')) {
    Copy-Item -Force -LiteralPath (Join-Path $root $file) -Destination (Join-Path $stage $file)
  }
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  $confText = Get-Content -Raw -LiteralPath (Join-Path $root 'build-settings.conf')
  $confText = [regex]::Replace($confText, '(?m)^\s*RUNTIME_VERSION\s*=.*$', "RUNTIME_VERSION=$runtimeVersion")
  [IO.File]::WriteAllText((Join-Path $stage 'build-settings.conf'), $confText, $utf8NoBom)
  [IO.File]::WriteAllText((Join-Path $stage 'APP_VERSION'), "$version`n", $utf8NoBom)
  [IO.File]::WriteAllText((Join-Path $stage 'RUNTIME_VERSION'), "$runtimeVersion`n", $utf8NoBom)
  [IO.File]::WriteAllText((Join-Path $stage 'NODE_VERSION'), "$nodeVersion`n", $utf8NoBom)
  Copy-Item -Force -LiteralPath (Join-Path $root 'public\favicon.svg') -Destination (Join-Path $stage 'favicon.svg')
  $icoPath = Join-Path $root 'public\favicon.ico'
  if (Test-Path -LiteralPath $icoPath) {
    Copy-Item -Force -LiteralPath $icoPath -Destination (Join-Path $stage 'favicon.ico')
  }

  Write-Host 'Building tmg-microphone.exe helper...'
  $helperSource = Join-Path $root 'helper\tmg-microphone.cs'
  if (-not (Test-Path -LiteralPath $helperSource)) { throw 'helper\tmg-microphone.cs is missing' }
  $cscCandidates = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
  )
  $csc = $cscCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  if (-not $csc) { throw 'csc.exe (.NET Framework compiler) was not found' }
  $helperOut = Join-Path $stage 'tmg-microphone.exe'
  & $csc /nologo /optimize+ /target:exe "/out:$helperOut" $helperSource
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $helperOut)) {
    throw "failed to build tmg-microphone.exe ($LASTEXITCODE)"
  }

  Write-Host 'Building run-tmg.exe (GUI launcher, no console window)...'
  $launcherSource = Join-Path $root 'helper\tmg-launcher.cs'
  if (-not (Test-Path -LiteralPath $launcherSource)) { throw 'helper\tmg-launcher.cs is missing' }
  $launcherOut = Join-Path $stage 'run-tmg.exe'
  $launcherIcon = Join-Path $root 'public\favicon.ico'
  if (Test-Path -LiteralPath $launcherIcon) {
    & $csc /nologo /optimize+ /target:winexe "/out:$launcherOut" "/win32icon:$launcherIcon" $launcherSource
  } else {
    & $csc /nologo /optimize+ /target:winexe "/out:$launcherOut" $launcherSource
  }
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $launcherOut)) {
    throw "failed to build run-tmg.exe ($LASTEXITCODE)"
  }

  & (Join-Path $stage 'node.exe') (Join-Path $root 'scripts\inline_app_branding.cjs') $stage tmg
  if ($LASTEXITCODE -ne 0) { throw 'inline branding failed' }

  Write-Host 'Building TMG bundle setup.exe (TME/TSL installer UI on TMR)...'
  $setupTemplate = Join-Path $stage "runtimes\$runtimeVersion\tmr-windows-setup.exe"
  if (-not (Test-Path -LiteralPath $setupTemplate)) { throw "TMR Windows setup template missing: $setupTemplate" }
  $setupOut = Join-Path $stage 'setup.exe'
  & (Join-Path $stage 'node.exe') (Join-Path $root 'scripts\build-bundle-setup.cjs') `
    --template $setupTemplate --out $setupOut --name TMG --title TMG --version $version `
    --app-id tmg --launcher run-tmg.exe --icon-rgba (Join-Path $root 'packaging\setup-icon.rgba')
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $setupOut)) {
    throw "failed to build TMG setup.exe ($LASTEXITCODE)"
  }

  & (Join-Path $root 'scripts\verify_bundle.ps1') -Bundle $stage

  New-Item -ItemType Directory -Force -Path $distRoot | Out-Null
  $zip = Join-Path $distRoot "$name.zip"
  if (Test-Path -LiteralPath $zip) { Remove-Item -Force -LiteralPath $zip }
  Compress-Archive -LiteralPath $stage -DestinationPath $zip -Force
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
  Set-Content -LiteralPath "$zip.sha256" -Value "$hash  $name.zip" -Encoding ascii

  Write-Host ''
  Write-Host '==> pack finished'
  Write-Host "  bundle     $stage"
  Write-Host "  zip        $zip"
  Write-Host "  sha256     $zip.sha256"
} finally {
  if (Test-Path -LiteralPath $work) { Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue }
}
