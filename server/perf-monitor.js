// TMG-Windows — System Performance Monitor (CPU / RAM / GPU) for Profiler SSE.
'use strict';

const os = require('node:os');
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
    gpu: readGpuInfo(),
  };
}

module.exports = { getSnapshot };
