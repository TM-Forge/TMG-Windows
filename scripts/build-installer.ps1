# Build the TMG Windows setup .exe with the release zip embedded as a resource.
param(
  [Parameter(Mandatory = $true)][string]$PayloadZip,
  [Parameter(Mandatory = $true)][string]$OutFile
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'installer\Setup.cs'
if (-not (Test-Path -LiteralPath $PayloadZip)) { throw "Installer payload zip is missing: $PayloadZip" }
if (-not (Test-Path -LiteralPath $source)) { throw "Installer source is missing: $source" }

$candidates = @(
  (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
  (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$csc = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $csc) {
  $found = Get-ChildItem -Path (Join-Path $env:WINDIR 'Microsoft.NET') -Filter 'csc.exe' -Recurse -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
  if ($found) { $csc = $found.FullName }
}
if (-not $csc) { throw 'csc.exe (.NET Framework compiler) was not found' }

$outDir = Split-Path -Parent $OutFile
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}
if (Test-Path -LiteralPath $OutFile) { Remove-Item -Force -LiteralPath $OutFile }

$compilerArgs = @(
  '/nologo',
  '/target:winexe',
  '/optimize+',
  "/out:$OutFile",
  '/r:System.dll',
  '/r:System.Core.dll',
  '/r:System.Drawing.dll',
  '/r:System.Windows.Forms.dll',
  '/r:System.IO.Compression.dll',
  '/r:System.IO.Compression.FileSystem.dll',
  '/r:Microsoft.CSharp.dll',
  "/resource:$PayloadZip,payload.zip",
  $source
)
& $csc @compilerArgs
if ($LASTEXITCODE -ne 0) { throw "Installer compilation failed ($LASTEXITCODE)" }
if (-not (Test-Path -LiteralPath $OutFile)) { throw "Installer output is missing: $OutFile" }
Write-Host "Built setup installer: $OutFile"
