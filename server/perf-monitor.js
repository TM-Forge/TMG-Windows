// TMG-Windows — System Performance Monitor (CPU / RAM / GPU) for Profiler SSE.
// Uses Node OS metrics and leaves GPU telemetry empty when no portable Windows
// provider is available.
'use strict';

const os = require('node:os');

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

function readGpuInfo() {
  return { card: null, utilPercent: null, vramUsedMb: null, vramTotalMb: null, freqMhz: null, tempC: null };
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
