// TMG — System Performance Monitor (CPU / RAM / GPU) for Profiler SSE.
// Linux uses /proc and DRM sysfs; Windows uses Node's OS metrics and leaves
// GPU telemetry empty when no portable provider is available.
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

let prevCpuTotal = 0;
let prevCpuIdle = 0;

function readCpuPercentLinux() {
  try {
    const first = fs.readFileSync('/proc/stat', 'utf8').split('\n')[0];
    const parts = first.trim().split(/\s+/).slice(1).map(Number);
    const idle = (parts[3] || 0) + (parts[4] || 0);
    const total = parts.reduce((a, b) => a + (Number.isFinite(b) ? b : 0), 0);
    const dTotal = total - prevCpuTotal;
    const dIdle = idle - prevCpuIdle;
    prevCpuTotal = total;
    prevCpuIdle = idle;
    if (dTotal <= 0) return 0;
    return Math.max(0, Math.min(100, Math.round(((dTotal - dIdle) / dTotal) * 1000) / 10));
  } catch {
    return null;
  }
}

function readCpuPercentPortable() {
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
  const dTotal = total - prevCpuTotal;
  const dIdle = idle - prevCpuIdle;
  prevCpuTotal = total;
  prevCpuIdle = idle;
  if (prevCpuInitialized === false) {
    prevCpuInitialized = true;
    return 0;
  }
  if (dTotal <= 0) return 0;
  return Math.max(0, Math.min(100, Math.round(((dTotal - dIdle) / dTotal) * 1000) / 10));
}

let prevCpuInitialized = false;

function readCpuPercent() {
  if (process.platform === 'linux') return readCpuPercentLinux();
  return readCpuPercentPortable();
}

function processRssMb() {
  return Math.round((process.memoryUsage().rss / (1024 * 1024)) * 10) / 10;
}

function readMemoryInfoLinux() {
  try {
    const raw = fs.readFileSync('/proc/meminfo', 'utf8');
    let totalKb = 0;
    let availKb = 0;
    for (const line of raw.split('\n')) {
      if (line.startsWith('MemTotal:')) totalKb = parseInt(line.replace(/\D+/g, ''), 10) || 0;
      else if (line.startsWith('MemAvailable:')) availKb = parseInt(line.replace(/\D+/g, ''), 10) || 0;
    }
    const usedKb = Math.max(0, totalKb - availKb);
    return {
      totalMb: Math.round(totalKb / 1024),
      usedMb: Math.round(usedKb / 1024),
      usedPercent: totalKb > 0 ? Math.round((usedKb / totalKb) * 1000) / 10 : 0,
      processRssMb: processRssMb(),
    };
  } catch {
    return readMemoryInfoPortable();
  }
}

function readMemoryInfoPortable() {
  const total = os.totalmem();
  const free = os.freemem();
  const used = Math.max(0, total - free);
  return {
    totalMb: Math.round(total / (1024 * 1024)),
    usedMb: Math.round(used / (1024 * 1024)),
    usedPercent: total > 0 ? Math.round((used / total) * 1000) / 10 : 0,
    processRssMb: processRssMb(),
  };
}

function readMemoryInfo() {
  if (process.platform === 'linux') return readMemoryInfoLinux();
  return readMemoryInfoPortable();
}

function readIntFile(filePath) {
  try {
    const n = parseInt(fs.readFileSync(filePath, 'utf8').trim(), 10);
    return Number.isFinite(n) ? n : null;
  } catch {
    return null;
  }
}

function emptyGpuInfo() {
  return { card: null, utilPercent: null, vramUsedMb: null, vramTotalMb: null, freqMhz: null, tempC: null };
}

function readGpuInfoLinux() {
  try {
    const drmDir = '/sys/class/drm';
    const entries = fs.readdirSync(drmDir).filter((e) => /^card\d+$/.test(e));
    for (const card of entries) {
      const devDir = path.join(drmDir, card, 'device');
      const busy = readIntFile(path.join(devDir, 'gpu_busy_percent'));
      const vramUsed = readIntFile(path.join(devDir, 'mem_info_vram_used'));
      const vramTotal = readIntFile(path.join(devDir, 'mem_info_vram_total'));
      const gtCur = readIntFile(path.join(drmDir, card, 'gt_cur_freq_mhz'));
      const gtMax = readIntFile(path.join(drmDir, card, 'gt_max_freq_mhz'));

      let tempC = null;
      try {
        const hwmonBase = path.join(devDir, 'hwmon');
        const hwmons = fs.readdirSync(hwmonBase);
        for (const h of hwmons) {
          const t = readIntFile(path.join(hwmonBase, h, 'temp1_input'));
          if (t !== null) {
            tempC = Math.round(t / 100) / 10;
            break;
          }
        }
      } catch { /* no hwmon */ }

      if (busy !== null || vramUsed !== null || gtCur !== null) {
        const utilPercent = busy !== null
          ? busy
          : (gtCur !== null && gtMax > 0 ? Math.min(100, Math.round((gtCur / gtMax) * 100)) : null);
        return {
          card,
          utilPercent,
          vramUsedMb: vramUsed !== null ? Math.round(vramUsed / (1024 * 1024)) : null,
          vramTotalMb: vramTotal !== null ? Math.round(vramTotal / (1024 * 1024)) : null,
          freqMhz: gtCur,
          tempC,
        };
      }
    }
  } catch {
    // DRM sysfs unavailable
  }
  return emptyGpuInfo();
}

function readGpuInfo() {
  if (process.platform === 'linux') return readGpuInfoLinux();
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
