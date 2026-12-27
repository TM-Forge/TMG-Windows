# Fetch TMG-Runtime native runtime templates from GitHub Releases.
# RUNTIME_VERSION=latest resolves the latest release; a numeric value pins it.
# The resolved templates are cached under .tmforge-cache/tmr/<version>/ (not in the repo root).
param(
  [string]$Version = ''
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Version) {
  $Version = (& (Join-Path $PSScriptRoot 'build-settings.ps1') -Key 'RUNTIME_VERSION' -Default 'latest').Trim()
}
if (-not $Version) { $Version = 'latest' }

function Fail([string]$message) { throw "fetch_tmr: $message" }

$apiBase = if ($env:TMR_API_BASE) { $env:TMR_API_BASE.TrimEnd('/') } else { 'https://api.github.com/repos/TM-Forge/TMG-Runtime' }
$releaseBase = if ($env:TMR_RELEASE_BASE) { $env:TMR_RELEASE_BASE.TrimEnd('/') } else { 'https://github.com/TM-Forge/TMG-Runtime/releases/download' }
$tag = if ($Version -eq 'latest') { 'latest' } elseif ($Version -match '^v') { $Version } else { "v$Version" }
$api = if ($tag -eq 'latest') { "$apiBase/releases/latest" } else { "$apiBase/releases/tags/$tag" }
$headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'TMG-release-fetch' }
$token = if ($env:GITHUB_TOKEN) { $env:GITHUB_TOKEN } elseif ($env:GH_TOKEN) { $env:GH_TOKEN } else { '' }
if ($token) { $headers.Authorization = "Bearer $token" }
$release = Invoke-RestMethod -Uri $api -Headers $headers -Method Get
$resolved = ([string]$release.tag_name).TrimStart('v')
if (-not $resolved) { Fail "cannot resolve TMG-Runtime release version ($tag)" }

$cache = if ($env:TMG_TMR_CACHE) { $env:TMG_TMR_CACHE } else { Join-Path $root '.tmforge-cache\tmr' }
$dest = Join-Path $cache $resolved
New-Item -ItemType Directory -Force -Path $dest | Out-Null
$assets = @('tmr-linux', 'tmr-linux-setup', 'tmr-windows.exe', 'tmr-windows-setup.exe', 'tmr-android-template.apk', 'tmr-manifest.json')
$allAssets = @($release.assets)
foreach ($name in $assets) {
  $asset = $allAssets | Where-Object { $_.name -eq $name } | Select-Object -First 1
  if (-not $asset) { Fail "release v$resolved has no asset: $name" }
  $target = Join-Path $dest $name
  $shaPath = "$target.sha256"
  $want = ''
  if (Test-Path -LiteralPath $shaPath) {
    $want = ((Get-Content -Raw -LiteralPath $shaPath) -split '\s+')[0].ToLowerInvariant()
  }
  if ((Test-Path -LiteralPath $target) -and ($want -match '^[0-9a-f]{64}$')) {
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $target).Hash.ToLowerInvariant()
    if ($got -eq $want) { continue }
  }
  $shaAsset = $allAssets | Where-Object { $_.name -eq "$name.sha256" } | Select-Object -First 1
  $url = if ($env:TMR_RELEASE_BASE) { "$releaseBase/$name" } else { $asset.browser_download_url }
  $shaUrl = if ($env:TMR_RELEASE_BASE) { "$releaseBase/$name.sha256" } elseif ($shaAsset) { $shaAsset.browser_download_url } else { $null }
  $tmp = "$target.download.$([guid]::NewGuid().ToString('N'))"
  $tmpSha = "$tmp.sha256"
  try {
    Invoke-WebRequest -UseBasicParsing -Uri $url -Headers @{ 'User-Agent' = 'TMG-release-fetch' } -OutFile $tmp
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $tmp).Hash.ToLowerInvariant()
    if ($shaUrl) {
      Invoke-WebRequest -UseBasicParsing -Uri $shaUrl -Headers @{ 'User-Agent' = 'TMG-release-fetch' } -OutFile $tmpSha
      $expected = ((Get-Content -Raw -LiteralPath $tmpSha) -split '\s+')[0].ToLowerInvariant()
      if ($expected -notmatch '^[0-9a-f]{64}$' -or $expected -ne $actual) {
        Fail "checksum mismatch for $name v$resolved"
      }
    } else {
      $expected = $actual
    }
    Move-Item -Force -LiteralPath $tmp -Destination $target
    [IO.File]::WriteAllText($shaPath, "$expected  $name`n", (New-Object System.Text.UTF8Encoding($false)))
  } finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -Force -LiteralPath $tmp -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $tmpSha) { Remove-Item -Force -LiteralPath $tmpSha -ErrorAction SilentlyContinue }
  }
}
Write-Output $resolved
