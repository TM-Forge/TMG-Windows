// SPDX-License-Identifier: GPL-3.0-or-later
// Owner: Time And Time Studio
// Native microphone capture for the Sound Tool. Linux uses the PipeWire /
// PulseAudio CLI bridge (pactl for source discovery, parec for raw PCM);
// Windows uses the bundled tmg-microphone.exe winmm helper. The TMA content
// shell denies getUserMedia microphone access, so audio is captured by the
// Node server and streamed to the browser as s16le 48 kHz mono.
'use strict';

const { spawn, execFile } = require('node:child_process');
const path = require('node:path');
const { promisify } = require('node:util');
const execFileAsync = promisify(execFile);

const DEFAULT_WINDOWS_HELPER = path.join(__dirname, '..', 'tmg-microphone.exe');

const SAMPLE_RATE = 48000;
const CHANNELS = 1;
const BYTES_PER_SAMPLE = 2;

function decodeSources(payload) {
  let parsed;
  try { parsed = JSON.parse(payload); } catch { throw new Error('pactl returned invalid source JSON'); }
  if (!Array.isArray(parsed)) throw new Error('pactl returned no source list');
  return parsed.map((s) => ({
    name: String(s.name ?? ''),
    description: String(s.description ?? s.name ?? ''),
    monitor: s.properties?.['device.class'] === 'monitor' ||
      String(s.name ?? '').endsWith('.monitor') ||
      (s.monitor_of_sink != null && Number(s.monitor_of_sink) >= 0 && Number(s.monitor_of_sink) < 0xffffffff),
  })).filter((s) => s.name);
}

function pcmLevel(buffer) {
  const samples = Math.floor(buffer.length / BYTES_PER_SAMPLE);
  if (!samples) return 0;
  let sum = 0;
  for (let i = 0; i < samples; i += 1) {
    const value = buffer.readInt16LE(i * BYTES_PER_SAMPLE) / 32768;
    sum += value * value;
  }
  return Math.sqrt(sum / samples);
}

function decodeWindowsDevices(payload) {
  let parsed;
  try { parsed = JSON.parse(String(payload || '').trim() || '[]'); }
  catch { throw new Error('tmg-microphone returned invalid JSON'); }
  if (!Array.isArray(parsed)) throw new Error('tmg-microphone returned no device list');
  return parsed.map((d) => {
    const index = Number(d && d.index);
    if (!Number.isInteger(index) || index < 0) return null;
    const name = String((d && d.name) || '').trim() || `Microphone ${index}`;
    return { name: String(index), description: name };
  }).filter(Boolean);
}

function createAudioCapture({
  spawnFn = spawn,
  execFn = execFileAsync,
  platform = process.platform,
  helperPath = process.env.TMG_MICROPHONE_HELPER || DEFAULT_WINDOWS_HELPER,
} = {}) {
  const isWindows = platform === 'win32';
  let child = null;
  let source = '';
  let chunks = [];
  let bytes = 0;
  let level = 0;
  let lastError = '';
  let spawned = null;

  async function listSources() {
    if (isWindows) {
      const { stdout } = await execFn(helperPath, ['--list'], {
        timeout: 5000, maxBuffer: 2 * 1024 * 1024,
      });
      return decodeWindowsDevices(stdout);
    }
    const { stdout } = await execFn('pactl', ['-f', 'json', 'list', 'sources'], {
      timeout: 3000, maxBuffer: 2 * 1024 * 1024,
    });
    return decodeSources(stdout);
  }

  async function listMicrophones() {
    if (isWindows) {
      const all = await listSources();
      const sources = all.map(({ name, description }) => ({ name, description }));
      return { sources, defaultSource: sources.length ? sources[0].name : '' };
    }
    const [all, defaultSource] = await Promise.all([
      listSources(),
      execFn('pactl', ['get-default-source'], { timeout: 3000 })
        .then(({ stdout }) => String(stdout).trim()).catch(() => ''),
    ]);
    const sources = all.filter((s) => !s.monitor).map(({ name, description }) => ({ name, description }));
    return { sources, defaultSource };
  }

  function drain() {
    if (!chunks.length) return Buffer.alloc(0);
    const data = Buffer.concat(chunks);
    chunks = [];
    return data;
  }

  function resetState() {
    chunks = [];
    bytes = 0;
    level = 0;
    lastError = '';
  }

  async function stop() {
    const proc = child;
    child = null;
    source = '';
    const data = drain();
    if (proc) {
      try { proc.kill('SIGTERM'); } catch { /* already exited */ }
    }
    const durationSec = data.length / BYTES_PER_SAMPLE / CHANNELS / SAMPLE_RATE;
    const finalLevel = level;
    level = 0;
    return { pcm: data.toString('base64'), bytes: data.length, durationSec, level: finalLevel };
  }

  async function start(device = '') {
    await stop();
    resetState();
    const { sources, defaultSource } = await listMicrophones();
    if (!sources.length) {
      throw new Error(isWindows
        ? 'No microphone input device found (Windows audio capture)'
        : 'No microphone input source found (PipeWire/PulseAudio required)');
    }
    let selected = typeof device === 'string' ? device : '';
    if (!selected) selected = defaultSource || sources[0].name;
    if (!sources.some((s) => s.name === selected)) {
      if (selected && selected !== defaultSource) {
        throw new Error('Selected microphone source is unavailable: ' + selected);
      }
      selected = sources[0].name;
    }
    let proc;
    try {
      if (isWindows) {
        proc = spawnFn(helperPath, ['--record', selected], { stdio: ['pipe', 'pipe', 'pipe'] });
      } else {
        proc = spawnFn('parec', [
          '--raw', '--format=s16le', `--rate=${SAMPLE_RATE}`, `--channels=${CHANNELS}`,
          '--latency-msec=20', `--device=${selected}`,
        ], { stdio: ['ignore', 'pipe', 'pipe'] });
      }
    } catch (error) {
      throw new Error('Could not start microphone capture: ' + error.message);
    }
    if (!proc || !proc.stdout) throw new Error('Could not start microphone capture');
    child = proc;
    source = selected;
    proc.stdout.on('data', (chunk) => {
      if (child !== proc) return;
      const data = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
      if (!data.length) return;
      chunks.push(data);
      bytes += data.length;
      level = pcmLevel(data);
    });
    proc.stderr?.on('data', () => { /* parec diagnostics are not fatal */ });
    proc.on('error', (error) => {
      if (child === proc) {
        child = null;
        lastError = 'Microphone capture failed: ' + error.message;
      }
    });
    proc.on('exit', (code) => {
      if (child === proc) {
        child = null;
        if (code && !lastError) lastError = 'Microphone capture stopped (exit ' + code + ')';
      }
    });
    // Wait until the process actually spawned or failed; spawn() reports ENOENT
    // asynchronously through the error event.
    await new Promise((resolve, reject) => {
      if (proc.pid) { resolve(); return; }
      const cleanup = () => {
        proc.removeListener('spawn', onSpawn);
        proc.removeListener('error', onError);
      };
      const onSpawn = () => { cleanup(); resolve(); };
      const onError = (error) => {
        cleanup();
        if (child === proc) child = null;
        lastError = 'Microphone capture failed: ' + error.message;
        reject(new Error(lastError));
      };
      proc.once('spawn', onSpawn);
      proc.once('error', onError);
      spawned = proc;
    }).catch((error) => {
      spawned = null;
      throw error;
    });
    spawned = null;
    return { source: selected, sampleRate: SAMPLE_RATE, channels: CHANNELS, bytesPerSample: BYTES_PER_SAMPLE };
  }

  function poll() {
    const data = drain();
    return {
      active: Boolean(child),
      source,
      pcm: data.toString('base64'),
      bytes: data.length,
      level,
      error: lastError || null,
    };
  }

  function status() {
    return {
      active: Boolean(child),
      source,
      bytes,
      level,
      error: lastError || null,
    };
  }

  function stopSync() {
    if (child) {
      try { child.kill('SIGTERM'); } catch { /* already exited */ }
      child = null;
    }
    source = '';
  }

  return { listSources, listMicrophones, start, poll, stop, status, stopSync };
}

module.exports = { createAudioCapture, decodeSources, decodeWindowsDevices, pcmLevel, SAMPLE_RATE, CHANNELS };
