# Print the configured Node.js version from build-settings.conf (or TMG_NODE_VERSION).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = ''
if ($env:TMG_NODE_VERSION) { $version = $env:TMG_NODE_VERSION.Trim() }
if (-not $version) {
  $conf = Join-Path $root 'build-settings.conf'
  if (Test-Path -LiteralPath $conf) {
    foreach ($line in Get-Content -LiteralPath $conf) {
      if ($line -match '^\s*NODE_VERSION\s*=\s*(.+?)\s*$') { $version = $Matches[1].Trim(); break }
    }
  }
}
if (-not $version) { throw 'NODE_VERSION is not set in build-settings.conf' }
Write-Output $version.TrimStart('v')
