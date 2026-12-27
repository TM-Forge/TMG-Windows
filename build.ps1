# Build TMG-Windows using the latest released TMA-Windows runtime.
param(
  [string]$OutputDir = ''
)
$ErrorActionPreference = 'Stop'
if ($OutputDir) { $env:TMFORGE_APP_OUTPUT_ROOT = $OutputDir }
& (Join-Path $PSScriptRoot 'pack.ps1')
