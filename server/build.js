// Owner: Time And Time Studio
// Date: 2026-09-22 20:55 +0700

const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');

function findTmeCli(projectPath) {
  const possiblePaths = [
    path.join(projectPath, 'TME', 'tme', 'bin', 'tme'),
    path.join(projectPath, 'TME', 'tme', 'bin', 'tme.cmd'),
    path.join(projectPath, 'tme', 'bin', 'tme'),
    path.join(projectPath, 'tme', 'bin', 'tme.cmd')
  ];

  for (const p of possiblePaths) {
    if (fs.existsSync(p)) {
      return p;
    }
  }

  return null;
}

function tmeCommand(tmeCli, action) {
  if (/\.(cmd|bat)$/i.test(tmeCli)) {
    return { command: 'cmd.exe', args: ['/d', '/s', '/c', tmeCli, action] };
  }
  return { command: process.execPath, args: [tmeCli, action] };
}

function runBuild(projectPath, onStdout, onStderr, onEnd) {
  const tmeCli = findTmeCli(projectPath);

  if (!tmeCli) {
    onEnd(new Error('TME CLI not found. Make sure the project has TME installed.'));
    return;
  }

  const { command, args } = tmeCommand(tmeCli, 'build');
  const isWindows = process.platform === 'win32';
  const buildProcess = spawn(command, args, {
    cwd: projectPath,
    detached: !isWindows,
    windowsHide: true,
    stdio: ['ignore', 'pipe', 'pipe']
  });

  let stdout = '';
  let stderr = '';
  let ended = false;
  const done = (err, result) => {
    if (ended) return;
    ended = true;
    if (onEnd) onEnd(err, result);
  };

  buildProcess.stdout.on('data', (data) => {
    const text = data.toString();
    stdout += text;
    if (onStdout) onStdout(text);
  });

  buildProcess.stderr.on('data', (data) => {
    const text = data.toString();
    stderr += text;
    if (onStderr) onStderr(text);
  });

  buildProcess.on('close', (code) => {
    if (code === 0) {
      done(null, { success: true, stdout, stderr });
    } else {
      const error = new Error('Build failed with exit code ' + code);
      error.stdout = stdout;
      error.stderr = stderr;
      done(error, { success: false, stdout, stderr, code });
    }
  });

  buildProcess.on('error', (err) => {
    err.stdout = stdout;
    err.stderr = stderr;
    done(err, { success: false, stdout, stderr });
  });

  return buildProcess;
}

function runBuildSync(projectPath) {
  return new Promise((resolve, reject) => {
    const stdout = [];
    const stderr = [];

    runBuild(
      projectPath,
      (data) => stdout.push(data),
      (data) => stderr.push(data),
      (err, result) => {
        if (err) {
          reject(Object.assign(err, { stdout: stdout.join(''), stderr: stderr.join('') }));
        } else {
          resolve(result);
        }
      }
    );
  });
}

module.exports = { runBuild, runBuildSync, findTmeCli };
