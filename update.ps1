# Refresh the Node app inside an existing dist bundle without touching the
# packed TMA runtime (run `.\pack.ps1` first).
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = $PSScriptRoot
$rsaBits = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'ANDROID_RSA_BITS' -Default '2048').Trim()
if ($rsaBits -notin @('2048', '3072', '4096')) { throw "ANDROID_RSA_BITS must be 2048, 3072 or 4096 (got: $rsaBits)" }
$version = (& (Join-Path $root 'scripts\build-settings.ps1') -Key 'APP_VERSION').Trim()
if (-not $version) { throw 'APP_VERSION is empty in build-settings.conf' }
if (-not (Get-Command node -ErrorAction SilentlyContinue)) { throw 'node is required' }

$distRoot = if ($env:TMFORGE_APP_OUTPUT_ROOT) {
  Join-Path $env:TMFORGE_APP_OUTPUT_ROOT 'TMG'
} else {
  Join-Path $root 'dist'
}
$name = "tmg-$version"
$stage = Join-Path $distRoot $name
if (-not (Test-Path -LiteralPath $stage)) {
  throw "$stage does not exist - run .\pack.ps1 first"
}
$runtimeVersion = (Get-Content -Raw -LiteralPath (Join-Path $stage 'RUNTIME_VERSION')).Trim()
if (-not $runtimeVersion) { throw 'RUNTIME_VERSION is empty in existing bundle' }

Write-Host "Updating the node app in $stage ..."
foreach ($dir in @('server', 'public', 'tool', 'TME', 'TSL')) {
  $target = Join-Path $stage $dir
  if (Test-Path -LiteralPath $target) { Remove-Item -Recurse -Force -LiteralPath $target }
  Copy-Item -Path (Join-Path $root $dir) -Destination $target -Recurse -Force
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
Copy-Item -Force -LiteralPath (Join-Path $root 'public\favicon.svg') -Destination (Join-Path $stage 'favicon.svg')

$setupTemplate = Join-Path $stage "runtimes\$runtimeVersion\tmr-windows-setup.exe"
if (-not (Test-Path -LiteralPath $setupTemplate)) { throw "TMR Windows setup template missing: $setupTemplate" }
$setupOut = Join-Path $stage 'setup.exe'
& (Join-Path $stage 'node.exe') (Join-Path $root 'scripts\build-bundle-setup.cjs') `
  --template $setupTemplate --out $setupOut --name TMG --title TMG --version $version `
  --app-id tmg --launcher run-tmg.exe --icon-rgba (Join-Path $root 'packaging\setup-icon.rgba')
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $setupOut)) { throw "failed to rebuild setup.exe ($LASTEXITCODE)" }

& node (Join-Path $root 'scripts\inline_app_branding.cjs') $stage tmg
if ($LASTEXITCODE -ne 0) { throw 'inline branding failed' }

$zip = Join-Path $distRoot "$name.zip"
if (Test-Path -LiteralPath $zip) { Remove-Item -Force -LiteralPath $zip }
Compress-Archive -LiteralPath $stage -DestinationPath $zip -Force
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
Set-Content -LiteralPath "$zip.sha256" -Value "$hash  $name.zip" -Encoding ascii
Write-Host "  zip        $zip"
Write-Host '  node app synced, TMA runtime untouched'
