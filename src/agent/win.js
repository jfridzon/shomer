// Windows: one long-lived PowerShell process answers "what is in front?" so each sample is fast.

import { spawn } from 'node:child_process';
import readline from 'node:readline';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT = path.join(path.dirname(fileURLToPath(import.meta.url)), 'win-sampler.ps1');
let ps = null, lines = null;
const waiting = [];

function start() {
  ps = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', SCRIPT], { windowsHide: true, stdio: ['pipe', 'pipe', 'ignore'] });
  lines = readline.createInterface({ input: ps.stdout });
  lines.on('line', l => { const w = waiting.shift(); if (w) { clearTimeout(w.t); try { w.resolve(JSON.parse(l)); } catch { w.resolve(null); } } });
  ps.on('exit', () => { ps = null; while (waiting.length) { const w = waiting.shift(); clearTimeout(w.t); w.resolve(null); } });
}

function ask(line, ms = 8000) {
  if (!ps) start();
  return new Promise(resolve => {
    const w = { resolve, t: setTimeout(() => { const i = waiting.indexOf(w); if (i >= 0) waiting.splice(i, 1); ps?.kill(); resolve(null); }, ms) };
    waiting.push(w);
    ps.stdin.write(line.replace(/[\r\n]/g, ' ') + '\n');
  });
}

export async function sample() {
  const s = await ask('sample');
  if (!s) return { app: null, url: null, idle: 0, browser: false };
  // the address bar often shows "youtube.com/watch?v=..." without the scheme
  return { app: s.app, browser: !!s.browser, url: s.url || null, idle: Number(s.idle) || 0, media: false };
}

export async function redirect(_s, to) { await ask('redirect ' + to); }
export async function notify(text) { await ask('notify ' + text); }
