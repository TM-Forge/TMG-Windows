# Print the configured Node.js version from build-settings.conf (or TMG_NODE_VERSION).
$ErrorActionPreference = 'Stop'
$version = (& (Join-Path $PSScriptRoot 'build-settings.ps1') -Key 'NODE_VERSION').Trim()
Write-Output $version.TrimStart('v')
