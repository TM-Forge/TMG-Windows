# Fetch the pinned official Node.js runtimes (Windows + Linux x64) for embedding in TMG.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = Split-Path -Parent $PSScriptRoot
$version = (& (Join-Path $PSScriptRoot 'get_node_version.ps1')).Trim()
if (-not $version) { throw 'NODE_VERSION is empty in build-settings.conf' }
$arch = 'x64'
$dist = if ($env:NODE_DIST_BASE) { $env:NODE_DIST_BASE.TrimEnd('/') } else { 'https://nodejs.org/dist' }
$cache = if ($env:TMG_NODE_CACHE) { $env:TMG_NODE_CACHE } else { Join-Path $root '.tmforge-cache\node' }
New-Item -ItemType Directory -Force -Path $cache | Out-Null

$shaFile = Join-Path $cache "SHASUMS256-$version.txt"
function Get-ExpectedHash([string]$name) {
  foreach ($line in Get-Content -LiteralPath $shaFile) {
    $parts = $line -split '\s+', 2
    if ($parts.Count -eq 2 -and $parts[1].Trim() -eq $name) { return $parts[0].ToLowerInvariant() }
  }
  throw "SHASUMS256.txt is missing an entry for $name"
}
function Assert-FileHash([string]$path, [string]$name) {
  $expected = Get-ExpectedHash $name
  $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant()
  if ($expected -ne $actual) { throw "checksum mismatch for $name" }
}
function Download-Cached([string]$url, [string]$dest) {
  if (Test-Path -LiteralPath $dest) { return }
  $tmp = "$dest.download.$([guid]::NewGuid().ToString('N'))"
  try {
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $tmp
    Move-Item -Force -LiteralPath $tmp -Destination $dest
  } finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -Force -LiteralPath $tmp -ErrorAction SilentlyContinue }
  }
}

$winMarker = Join-Path $cache "$version-win.ok"
$linuxMarker = Join-Path $cache "$version-linux.ok"
$winExe = Join-Path $cache "node-v$version-win-$arch\node.exe"
$linuxBin = Join-Path $cache "node-v$version-linux-$arch\bin\node"

$winReady = (Test-Path -LiteralPath $winExe) -and (Test-Path -LiteralPath $winMarker)
$linuxReady = (Test-Path -LiteralPath $linuxBin) -and (Test-Path -LiteralPath $linuxMarker)
if (-not ($winReady -and $linuxReady)) {
  Download-Cached "$dist/v$version/SHASUMS256.txt" $shaFile
}

if (-not $winReady) {
  $zipName = "node-v$version-win-$arch.zip"
  $zip = Join-Path $cache $zipName
  Download-Cached "$dist/v$version/$zipName" $zip
  Assert-FileHash $zip $zipName
  $extract = Join-Path $cache "extract-win.$([guid]::NewGuid().ToString('N'))"
  try {
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $found = Get-ChildItem -LiteralPath $extract -Recurse -File -Filter 'node.exe' | Select-Object -First 1
    if (-not $found) { throw "node.exe missing from $zipName" }
    $targetDir = Split-Path -Parent $winExe
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    Copy-Item -Force -LiteralPath $found.FullName -Destination $winExe
  } finally {
    if (Test-Path -LiteralPath $extract) { Remove-Item -Recurse -Force -LiteralPath $extract -ErrorAction SilentlyContinue }
  }
  Set-Content -LiteralPath $winMarker -Value $version -Encoding ascii
}

if (-not $linuxReady) {
  $tarName = "node-v$version-linux-$arch.tar.gz"
  $tarFile = Join-Path $cache $tarName
  Download-Cached "$dist/v$version/$tarName" $tarFile
  Assert-FileHash $tarFile $tarName
  $extract = Join-Path $cache "extract-linux.$([guid]::NewGuid().ToString('N'))"
  New-Item -ItemType Directory -Force -Path $extract | Out-Null
  try {
    & tar.exe -xzf $tarFile -C $extract "node-v$version-linux-$arch/bin/node"
    if ($LASTEXITCODE -ne 0) { throw "tar extraction failed for $tarName ($LASTEXITCODE)" }
    $found = Join-Path $extract "node-v$version-linux-$arch/bin/node"
    if (-not (Test-Path -LiteralPath $found)) { throw "bin/node missing from $tarName" }
    $targetDir = Split-Path -Parent $linuxBin
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    Copy-Item -Force -LiteralPath $found -Destination $linuxBin
  } finally {
    if (Test-Path -LiteralPath $extract) { Remove-Item -Recurse -Force -LiteralPath $extract -ErrorAction SilentlyContinue }
  }
  Set-Content -LiteralPath $linuxMarker -Value $version -Encoding ascii
}

Write-Output $winExe
Write-Output $linuxBin
