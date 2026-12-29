# Owner: Time And Time Studio
# Runs the TMG Studio server and the TMA-Windows app together.
#
#   .\run-tmg.ps1
#
# The window is opened by tma.exe with the required --app-id, --size and
# --open-url options. Closing the app window stops the server this launcher
# started; an already-running server is reused and left running.
#
# Environment: TMG_PORT (default 8652), TMG_HOME
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$tma = Join-Path $root 'tma.exe'
$serverEntry = Join-Path $root 'server\server.js'

if (-not (Test-Path -LiteralPath $tma)) {
  throw "shared TMA runtime not found (expected $tma); run build.ps1 first"
}
if (-not (Test-Path -LiteralPath $serverEntry)) {
  throw "server not found: $serverEntry"
}
$bundledNode = Join-Path $root 'node.exe'
$nodePath = $null
if (Test-Path -LiteralPath $bundledNode) {
  $nodePath = $bundledNode
} else {
  $node = Get-Command node -ErrorAction SilentlyContinue
  if ($node) { $nodePath = $node.Path }
}
if (-not $nodePath) {
  throw 'bundled Node runtime not found (expected node.exe beside run-tmg.ps1)'
}

$port = if ($env:TMG_PORT) { [int]$env:TMG_PORT } else { 8652 }
if ($port -lt 1 -or $port -gt 65535) { throw "invalid TMG_PORT: $port" }

function Test-TmgHealth([int]$candidate) {
  try {
    $response = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$candidate/api/health" -TimeoutSec 1
    if ($response.StatusCode -ne 200) { return $false }
    $payload = $response.Content | ConvertFrom-Json
    return ($payload.status -eq 'ok')
  } catch {
    return $false
  }
}

$serverProcess = $null
$serverLog = $null
$serverUrl = $null

if (Test-TmgHealth $port) {
  $serverUrl = "http://127.0.0.1:$port/"
  Write-Host "TMG server already running on $serverUrl - reusing it."
} else {
  Write-Host "Starting the TMG server on http://127.0.0.1:$port/ ..."
  $env:TMG_PORT = "$port"
  $serverLog = Join-Path ([IO.Path]::GetTempPath()) "tmg-server-$([guid]::NewGuid().ToString('N')).log"
  $errLog = "$serverLog.err"
  $serverProcess = Start-Process -FilePath $nodePath `
    -ArgumentList "`"$serverEntry`"" `
    -WorkingDirectory $root -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput $serverLog -RedirectStandardError $errLog
  $foundPort = $null
  $deadline = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $deadline) {
    for ($candidate = $port; $candidate -lt $port + 20 -and $candidate -le 65535; $candidate++) {
      if (Test-TmgHealth $candidate) { $foundPort = $candidate; break }
    }
    if ($foundPort) { break }
    if ($serverProcess.HasExited) { break }
    Start-Sleep -Milliseconds 150
  }
  if (-not $foundPort) {
    $details = if (Test-Path -LiteralPath $errLog) { (Get-Content -Raw $errLog).Trim() } else { '' }
    if (-not $serverProcess.HasExited) { & taskkill.exe /PID $serverProcess.Id /T /F | Out-Null }
    Remove-Item -Force -LiteralPath $serverLog, $errLog -ErrorAction SilentlyContinue
    $serverProcess = $null
    throw "the TMG server did not answer on http://127.0.0.1:$port/ $details"
  }
  $serverUrl = "http://127.0.0.1:$foundPort/"
  Write-Host "TMG server ready at $serverUrl"
}

$exitCode = 0
try {
  $tmaArgs = @('--app-id', 'TMG', '--size', '1280x720', '--open-url', $serverUrl)
  $iconFile = Join-Path $root 'favicon.ico'
  if (Test-Path -LiteralPath $iconFile) { $tmaArgs += @('--icon', $iconFile) }
  $tmaProcess = Start-Process -FilePath $tma -ArgumentList $tmaArgs -WorkingDirectory $root -PassThru
  $tmaProcess.WaitForExit()
  $exitCode = $tmaProcess.ExitCode
} finally {
  if ($serverProcess -and -not $serverProcess.HasExited) {
    & taskkill.exe /PID $serverProcess.Id /T /F | Out-Null
  }
  if ($serverLog) {
    Remove-Item -Force -LiteralPath $serverLog, "$serverLog.err" -ErrorAction SilentlyContinue
  }
}
exit $exitCode
