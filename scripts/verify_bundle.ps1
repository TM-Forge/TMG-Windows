# Verify that a packed TMG-Windows bundle contains every offline runtime dependency.
param(
  [Parameter(Mandatory = $true)][string]$Bundle
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $Bundle -PathType Container)) { throw "verify_bundle: bundle not found: $Bundle" }
$runtimeVersion = (Get-Content -Raw -LiteralPath (Join-Path $Bundle 'RUNTIME_VERSION')).Trim()
if (-not $runtimeVersion) { throw 'verify_bundle: RUNTIME_VERSION is empty in bundle' }
$required = @(
  'run-tmg.exe', 'run-tmg.bat', 'run-tmg.ps1', 'install.bat', 'install.ps1', 'setup.exe', 'build-settings.conf',
  'tma.exe', 'favicon.ico', 'node.exe', 'node-linux', 'tmg-microphone.exe', 'vulkan-1.dll', 'vk_swiftshader.dll', 'vk_swiftshader_icd.json', 'NODE_VERSION', 'RUNTIME_VERSION', 'APP_VERSION',
  'server\server.js', 'server\native\export.js', 'server\native\apksign.js',
  'public\lang\tmg.en', 'public\lang\tmg.th',
  'public\usage-docs.th.html', 'public\docs\tsl.th.json', 'public\docs\tme.th.json',
  'api.json', 'api.th.json', 'tsl-api.json', 'tsl-api.th.json',
  'tool\sound\index.html', 'tool\sound\audio-core.js',
  'docs\SOUND_TOOL.md', 'docs\SOUND_TOOL.th.md', 'docs\NATIVE_EXPORT.md',
  'TME\tme\templates\web\_font\kanit.png', 'TME\tme\templates\web\_font\kanit.js',
  'TME\tme\templates\web\temf.wasm', 'TME\tme\templates\web\index.html',
  'TME\tme\src\temf\runtime.js', 'TME\tme\src\build\wasm-bundle.js', 'TSL\src\tslb.js',
  'tma-linux\tma',
  "runtimes\$runtimeVersion\tmr-linux",
  "runtimes\$runtimeVersion\tmr-linux-setup",
  "runtimes\$runtimeVersion\tmr-windows.exe",
  "runtimes\$runtimeVersion\tmr-windows-setup.exe",
  "runtimes\$runtimeVersion\tmr-android-template.apk",
  "runtimes\$runtimeVersion\tmr-manifest.json"
)
foreach ($rel in $required) {
  if (-not (Test-Path -LiteralPath (Join-Path $Bundle $rel))) {
    throw "verify_bundle: missing embedded file: $rel"
  }
}
foreach ($removed in @('TME\tme\src\temf\runtime-webgl.js', 'TME\tme\src\temf\runtime-webgpu.js', 'TME\tme\src\build\compact-runtime.js')) {
  if (Test-Path -LiteralPath (Join-Path $Bundle $removed)) {
    throw "verify_bundle: legacy TME runtime still bundled: $removed"
  }
}
$nodeExe = Join-Path $Bundle 'node.exe'
$versionOutput = (& $nodeExe --version).Trim()
if ($LASTEXITCODE -ne 0) { throw 'verify_bundle: bundled node.exe does not run' }
$nodeVersion = (Get-Content -Raw -LiteralPath (Join-Path $Bundle 'NODE_VERSION')).Trim()
if ($versionOutput -ne "v$nodeVersion") {
  throw "verify_bundle: bundled node.exe is $versionOutput, expected v$nodeVersion"
}
$rsaBits = ''
foreach ($line in Get-Content -LiteralPath (Join-Path $Bundle 'build-settings.conf')) {
  if ($line -match '^\s*ANDROID_RSA_BITS\s*=\s*([^#\s]+)') { $rsaBits = $Matches[1].Trim(); break }
}
if (-not $rsaBits) { $rsaBits = '2048' }
if ($rsaBits -notin @('2048', '3072', '4096')) { throw "verify_bundle: ANDROID_RSA_BITS must be 2048, 3072 or 4096" }
Write-Host "verify_bundle: OK ($Bundle, node $versionOutput)"
