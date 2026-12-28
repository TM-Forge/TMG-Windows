// TMG-Windows — Performance Monitor (system GPU telemetry + app-only CPU/RAM) for Profiler SSE.
'use strict';

const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');

let prevCpuTotal = 0;
let prevCpuIdle = 0;
let initialized = false;

function readCpuTimes() {
  const cpus = os.cpus();
  if (!Array.isArray(cpus) || cpus.length === 0) return null;
  let idle = 0;
  let total = 0;
  for (const cpu of cpus) {
    const times = cpu.times || {};
    for (const value of Object.values(times)) {
      if (Number.isFinite(value)) total += value;
    }
    idle += Number.isFinite(times.idle) ? times.idle : 0;
  }
  return { idle, total };
}

function readCpuPercent() {
  const current = readCpuTimes();
  if (!current) return null;
  const dTotal = current.total - prevCpuTotal;
  const dIdle = current.idle - prevCpuIdle;
  prevCpuTotal = current.total;
  prevCpuIdle = current.idle;
  if (!initialized) {
    initialized = true;
    return 0;
  }
  if (dTotal <= 0) return 0;
  return Math.max(0, Math.min(100, Math.round(((dTotal - dIdle) / dTotal) * 1000) / 10));
}

function readMemoryInfo() {
  const total = os.totalmem();
  const free = os.freemem();
  const used = Math.max(0, total - free);
  return {
    totalMb: Math.round(total / (1024 * 1024)),
    usedMb: Math.round(used / (1024 * 1024)),
    usedPercent: total > 0 ? Math.round((used / total) * 1000) / 10 : 0,
    processRssMb: Math.round((process.memoryUsage().rss / (1024 * 1024)) * 10) / 10,
  };
}

function emptyGpuInfo() {
  return { card: null, utilPercent: null, vramUsedMb: null, vramTotalMb: null, freqMhz: null, tempC: null };
}

const appRoot = (() => {
  try { return path.resolve(require('./paths').getRoot()); } catch { return ''; }
})();
let appInfo = {
  cpuPercent: 0,
  memoryMb: Math.round((process.memoryUsage().rss / (1024 * 1024)) * 10) / 10,
  processCount: 1,
};
let appRefreshing = false;
let lastAppRefresh = 0;
let prevAppCpuSeconds = null;
let prevAppSampleTime = 0;
let prevNonWinCpu = process.cpuUsage();
const APP_SCRIPT = [
  "$ErrorActionPreference='SilentlyContinue'",
  "$root=$env:TMG_APP_ROOT",
  "$srv=[int]$env:TMG_APP_SERVER_PID",
  "$prefix=if($root){$root.TrimEnd('\\')+'\\'}else{''}",
  "$procs=Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Id -eq $srv -or ($prefix -and $_.Path -and $_.Path.StartsWith($prefix,[System.StringComparison]::OrdinalIgnoreCase)) } catch { $false } }",
  "$rss=0.0;$cpu=0.0;$count=0",
  "foreach($p in $procs){ try { $rss+=[double]$p.WorkingSet64; if($p.TotalProcessorTime){$cpu+=$p.TotalProcessorTime.TotalSeconds}; $count++ } catch {} }",
  "[pscustomobject]@{memoryMb=[math]::Round($rss/1MB,1);cpuSeconds=$cpu;processCount=$count}|ConvertTo-Json -Compress",
].join(';');

function refreshAppInfo() {
  if (process.platform !== 'win32' || appRefreshing) return;
  appRefreshing = true;
  execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', APP_SCRIPT], {
    windowsHide: true,
    timeout: 4000,
    env: { ...process.env, TMG_APP_ROOT: appRoot, TMG_APP_SERVER_PID: String(process.pid) },
  }, (error, stdout) => {
    appRefreshing = false;
    if (error || !stdout) return;
    try {
      const data = JSON.parse(stdout.trim());
      const now = Date.now();
      let cpuPercent = appInfo.cpuPercent || 0;
      if (typeof data.cpuSeconds === 'number' && Number.isFinite(data.cpuSeconds)) {
        if (prevAppCpuSeconds !== null && prevAppSampleTime > 0 && now > prevAppSampleTime) {
          const elapsedSec = (now - prevAppSampleTime) / 1000;
          const cores = Math.max(1, (os.cpus() || []).length);
          cpuPercent = Math.min(100, Math.round((Math.max(0, data.cpuSeconds - prevAppCpuSeconds) / elapsedSec / cores) * 1000) / 10);
        }
        prevAppCpuSeconds = data.cpuSeconds;
        prevAppSampleTime = now;
      }
      const memoryMb = typeof data.memoryMb === 'number' && Number.isFinite(data.memoryMb)
        ? Math.round(data.memoryMb * 10) / 10
        : appInfo.memoryMb;
      const processCount = typeof data.processCount === 'number' && Number.isFinite(data.processCount)
        ? data.processCount
        : appInfo.processCount;
      appInfo = { cpuPercent, memoryMb, processCount };
    } catch { /* ignore transient PowerShell output */ }
  });
}

function readAppUsage() {
  if (process.platform === 'win32') {
    const now = Date.now();
    if (now - lastAppRefresh >= 1000) {
      lastAppRefresh = now;
      refreshAppInfo();
    }
    return appInfo;
  }
  const now = Date.now();
  if (!prevAppSampleTime) {
    prevAppSampleTime = now;
    prevAppCpuSeconds = 0;
    appInfo = {
      cpuPercent: 0,
      memoryMb: Math.round((process.memoryUsage().rss / (1024 * 1024)) * 10) / 10,
      processCount: 1,
    };
    return appInfo;
  }
  const currentCpu = process.cpuUsage();
  const usage = { user: currentCpu.user - prevNonWinCpu.user, system: currentCpu.system - prevNonWinCpu.system };
  prevNonWinCpu = currentCpu;
  const elapsedMs = Math.max(1, now - prevAppSampleTime);
  const cores = Math.max(1, (os.cpus() || []).length);
  const cpuPercent = Math.min(100, Math.round(((usage.user + usage.system) / 1000 / elapsedMs / cores) * 1000 * 100) / 10);
  prevAppSampleTime = now;
  appInfo = {
    cpuPercent,
    memoryMb: Math.round((process.memoryUsage().rss / (1024 * 1024)) * 10) / 10,
    processCount: 1,
  };
  return appInfo;
}

let gpuInfo = emptyGpuInfo();
let gpuRefreshing = false;
let lastGpuRefresh = 0;
const GPU_SCRIPT = [
  "$ErrorActionPreference='SilentlyContinue'",
  "$engines=Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine",
  "$max=0",
  "foreach($e in $engines){$v=[double]$e.UtilizationPercentage;if($v -gt $max){$max=$v}}",
  "$adapter=Get-CimInstance Win32_VideoController|Select-Object -First 1",
  "$card=if($adapter){$adapter.Name}else{$null}",
  "$vram=if($adapter -and $adapter.AdapterRAM -gt 0){[math]::Round([double]$adapter.AdapterRAM/1MB)}else{$null}",
  "$util=if($engines){[math]::Round($max,1)}else{$null}",
  "[pscustomobject]@{card=$card;utilPercent=$util;vramUsedMb=$null;vramTotalMb=$vram;freqMhz=$null;tempC=$null}|ConvertTo-Json -Compress",
].join(';');

function refreshGpuInfo() {
  if (gpuRefreshing) return;
  gpuRefreshing = true;
  execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', GPU_SCRIPT], {
    windowsHide: true,
    timeout: 4000,
  }, (error, stdout) => {
    gpuRefreshing = false;
    if (error || !stdout) return;
    try {
      const data = JSON.parse(stdout.trim());
      const next = emptyGpuInfo();
      if (typeof data.card === 'string' && data.card) next.card = data.card;
      if (typeof data.utilPercent === 'number' && Number.isFinite(data.utilPercent)) next.utilPercent = data.utilPercent;
      if (typeof data.vramUsedMb === 'number' && Number.isFinite(data.vramUsedMb)) next.vramUsedMb = data.vramUsedMb;
      if (typeof data.vramTotalMb === 'number' && Number.isFinite(data.vramTotalMb)) next.vramTotalMb = data.vramTotalMb;
      gpuInfo = next;
    } catch { /* ignore transient PowerShell output */ }
  });
}

function readGpuInfo() {
  if (process.platform === 'win32') {
    const now = Date.now();
    if (now - lastGpuRefresh >= 1500) {
      lastGpuRefresh = now;
      refreshGpuInfo();
    }
    return gpuInfo;
  }
  return emptyGpuInfo();
}

function getSnapshot() {
  return {
    ts: Date.now(),
    cpuPercent: readCpuPercent(),
    memory: readMemoryInfo(),
    app: readAppUsage(),
    gpu: readGpuInfo(),
  };
}

module.exports = { getSnapshot };
