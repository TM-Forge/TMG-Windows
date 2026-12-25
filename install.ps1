# Install TMG into %USERPROFILE%\TMWorks\tmg, replacing any previous copy.
$ErrorActionPreference = 'Stop'

$appName = 'tmg'
$source = $PSScriptRoot
$root = if ($env:TMWORKS_ROOT) { $env:TMWORKS_ROOT } else { Join-Path $env:USERPROFILE 'TMWorks' }
$dest = Join-Path $root $appName

if (-not (Test-Path -LiteralPath (Join-Path $source 'tma.exe'))) {
  throw "tma.exe not found - run install.ps1 from the extracted package folder"
}
$sourceFull = [IO.Path]::GetFullPath($source).TrimEnd('\')
$destFull = [IO.Path]::GetFullPath($dest).TrimEnd('\')
if ($sourceFull -ieq $destFull) {
  Write-Host "TMG is already installed at $dest"
  exit 0
}

New-Item -ItemType Directory -Force -Path $root | Out-Null
$temp = Join-Path $root (".$appName.install." + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $temp | Out-Null
try {
  Copy-Item -Path (Join-Path $source '*') -Destination $temp -Recurse -Force
  if (Test-Path -LiteralPath $dest) { Remove-Item -Recurse -Force -LiteralPath $dest }
  Move-Item -LiteralPath $temp -Destination $dest
} catch {
  if (Test-Path -LiteralPath $temp) { Remove-Item -Recurse -Force -LiteralPath $temp -ErrorAction SilentlyContinue }
  throw
}

Write-Host "ติดตั้ง $appName แล้วที่: $dest"
Write-Host "รันได้ด้วย: $(Join-Path $dest 'run-tmg.bat')"
