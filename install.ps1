# Install TMG into %USERPROFILE%\TM-Forge\TMG, replacing any previous copy.
# Also creates Desktop and Start Menu shortcuts for the installed app.
$ErrorActionPreference = 'Stop'

$appName = 'TMG'
$appId = 'tmg'
$appTitle = 'TMG'
$source = $PSScriptRoot
if ((Test-Path -LiteralPath (Join-Path $source 'setup.exe')) -and $env:TMFORGE_CLI_INSTALL -ne '1') {
  $setupProc = Start-Process -FilePath (Join-Path $source 'setup.exe') -Wait -PassThru
  exit $setupProc.ExitCode
}
$root = if ($env:TMFORGE_ROOT) { $env:TMFORGE_ROOT } else { Join-Path $env:USERPROFILE 'TM-Forge' }
$dest = Join-Path $root $appName

if (-not (Test-Path -LiteralPath (Join-Path $source 'tma.exe'))) {
  throw "tma.exe not found - run install.ps1 from the extracted package folder"
}
$sourceFull = [IO.Path]::GetFullPath($source).TrimEnd('\')
$destFull = [IO.Path]::GetFullPath($dest).TrimEnd('\')
if ($sourceFull -ieq $destFull) {
  Write-Host "TMG is already installed at $dest"
} else {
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
}

function New-TmgShortcut([string]$linkPath) {
  $folder = Split-Path -Parent $linkPath
  if (-not (Test-Path -LiteralPath $folder)) {
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
  }
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($linkPath)
  $shortcut.TargetPath = Join-Path $dest 'run-tmg.exe'
  $shortcut.WorkingDirectory = $dest
  $shortcut.Description = 'TMG - Time Mini Game Studio'
  $icon = Join-Path $dest 'favicon.ico'
  if (-not (Test-Path -LiteralPath $icon)) { $icon = Join-Path $dest 'tma.exe' }
  if (Test-Path -LiteralPath $icon) { $shortcut.IconLocation = "$icon,0" }
  $shortcut.Save()
}

$desktop = [Environment]::GetFolderPath('Desktop')
if ($desktop) {
  $desktopLink = Join-Path $desktop "$appTitle.lnk"
  New-TmgShortcut $desktopLink
  Write-Host "เพิ่มทางลัดบนเดสก์ท็อปแล้วที่: $desktopLink"
}
$programs = [Environment]::GetFolderPath('Programs')
if ($programs) {
  $startMenuLink = Join-Path $programs "$appTitle.lnk"
  New-TmgShortcut $startMenuLink
  Write-Host "เพิ่มทางลัดใน Start Menu แล้วที่: $startMenuLink"
}

Write-Host "รันได้ด้วย: $(Join-Path $dest 'run-tmg.exe')"
