// Owner: Time And Time Studio
// Stop a child process and its descendants on Windows and POSIX.
'use strict';

const { spawnSync } = require('node:child_process');

function killProcessTree(target, signal = 'SIGTERM') {
  const pid = typeof target === 'number' ? target : target && target.pid;
  if (!pid) return;
  if (process.platform === 'win32') {
    try {
      spawnSync('taskkill.exe', ['/PID', String(pid), '/T', '/F'], {
        stdio: 'ignore',
        windowsHide: true,
      });
    } catch (error) {
      try { if (typeof target === 'object' && target.kill) target.kill(); } catch (_) {}
    }
    return;
  }
  try {
    process.kill(-pid, signal);
    return;
  } catch (_) {
    try {
      if (typeof target === 'object' && target.kill) target.kill(signal);
      else process.kill(pid, signal);
    } catch (_) {}
  }
}

module.exports = { killProcessTree };
