# Read a version setting from build-settings.conf (environment override: TMG_<KEY>).
param(
  [Parameter(Mandatory = $true)][string]$Key,
  [string]$Default = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$envName = "TMG_$Key"
$value = [Environment]::GetEnvironmentVariable($envName)
if ([string]::IsNullOrWhiteSpace($value)) {
  $conf = Join-Path $root 'build-settings.conf'
  if (Test-Path -LiteralPath $conf) {
    foreach ($line in Get-Content -LiteralPath $conf) {
      if ($line -match ('^\s*' + [regex]::Escape($Key) + '\s*=\s*(.+?)\s*$')) {
        $value = ($Matches[1] -replace '\s+#.*$', '').Trim()
        if ($value) { break }
      }
    }
  }
}
if ([string]::IsNullOrWhiteSpace($value)) {
  if ($Default) { $value = $Default } else { throw "$Key is not set in build-settings.conf" }
}
Write-Output $value
