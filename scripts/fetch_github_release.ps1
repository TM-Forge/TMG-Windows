# Download a release asset from a TM-Forge GitHub repository.
#
# Usage:
#   scripts\fetch_github_release.ps1 -Repo TMA-Windows -Pattern 'tma-windows-*.zip' -Output path\tma.zip [-Tag latest]
#
# REPO may be "TMA-Windows" (resolved under TM-Forge) or "owner/repo".
param(
  [Parameter(Mandatory = $true)][string]$Repo,
  [Parameter(Mandatory = $true)][string]$Pattern,
  [Parameter(Mandatory = $true)][string]$Output,
  [string]$Tag = 'latest'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Fail([string]$message) {
  throw "fetch_github_release: $message"
}

$slug = if ($Repo -match '/') { $Repo } else { "TM-Forge/$Repo" }
$api = if ($Tag -eq 'latest') {
  "https://api.github.com/repos/$slug/releases/latest"
} else {
  "https://api.github.com/repos/$slug/releases/tags/$Tag"
}

$headers = @{
  Accept = 'application/vnd.github+json'
  'User-Agent' = 'TM-Forge-release-fetch'
}
$token = if ($env:GITHUB_TOKEN) { $env:GITHUB_TOKEN } elseif ($env:GH_TOKEN) { $env:GH_TOKEN } else { '' }
if ($token) { $headers.Authorization = "Bearer $token" }

try {
  $release = Invoke-RestMethod -Uri $api -Headers $headers -Method Get
} catch {
  Fail "cannot read release metadata for $slug ($Tag): $($_.Exception.Message)"
}

$assets = @($release.assets)
if ($assets.Count -eq 0) { Fail "release $slug ($Tag) has no downloadable assets" }

$asset = $assets | Where-Object { $_.name -like $Pattern } | Select-Object -First 1
if (-not $asset) {
  $available = ($assets | ForEach-Object { $_.name }) -join ', '
  Fail "no asset matching '$Pattern' in $slug ($Tag); available: $available"
}
$shaAsset = $assets | Where-Object { $_.name -eq ($asset.name + '.sha256') } | Select-Object -First 1

$outDir = Split-Path -Parent $Output
if ($outDir) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
$tmp = "$Output.download.$([guid]::NewGuid().ToString('N'))"
$shaTmp = $null
try {
  Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url `
    -Headers @{ 'User-Agent' = 'TM-Forge-release-fetch' } -OutFile $tmp
  if ($shaAsset) {
    $shaTmp = "$tmp.sha256"
    Invoke-WebRequest -UseBasicParsing -Uri $shaAsset.browser_download_url `
      -Headers @{ 'User-Agent' = 'TM-Forge-release-fetch' } -OutFile $shaTmp
    $expected = ((Get-Content -Raw $shaTmp) -split '\s+')[0].ToLowerInvariant()
    $actual = (Get-FileHash -Algorithm SHA256 $tmp).Hash.ToLowerInvariant()
    if ($expected -notmatch '^[0-9a-f]{64}$' -or $expected -ne $actual) {
      Fail "checksum mismatch for $($asset.name)"
    }
  }
  Move-Item -Force -LiteralPath $tmp -Destination $Output
} finally {
  if (Test-Path -LiteralPath $tmp) { Remove-Item -Force -LiteralPath $tmp -ErrorAction SilentlyContinue }
  if ($shaTmp -and (Test-Path -LiteralPath $shaTmp)) { Remove-Item -Force -LiteralPath $shaTmp -ErrorAction SilentlyContinue }
}

Write-Output $Output
