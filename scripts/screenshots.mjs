// Regenerates docs/images/*.png: the real service UI with the demo's sample data, the browser helper
// pretending Twitch is in front, and the phone paired over Wi-Fi. macOS only (uses scripts/snap.swift).
//   node scripts/screenshots.mjs
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { sample } from '../src/shared/demo.js';
import { randomB64, b64url } from '../src/core/crypto.js';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const outDir = path.join(repo, 'docs', 'images');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'shomer-shots-'));
const PORT = 47361, LAN = 47362, base = `http://127.0.0.1:${PORT}`;
const wait = ms => new Promise(r => setTimeout(r, ms));

const { c, u, ev } = sample(Date.now());
c.sync = { pairKey: randomB64(32), lan: true, github: null };
c.phones = [];
fs.mkdirSync(path.join(root, 'data'), { recursive: true });
for (const [k, v] of Object.entries({ config: c, usage: u, events: ev })) fs.writeFileSync(path.join(root, 'data', `${k}.json`), JSON.stringify(v));

const svc = spawn(process.execPath, [path.join(repo, 'src/service/main.js')], { env: { ...process.env, SHOMER_ROOT: root, SHOMER_PORT: PORT, SHOMER_LAN_PORT: LAN, SHOMER_PLATFORM: 'mac' }, stdio: 'ignore' });
try {
  let token = null;
  for (let i = 0; i < 40 && !token; i++) { await wait(250); try { token = fs.readFileSync(path.join(root, 'data', 'token'), 'utf8').trim(); } catch {} }
  const H = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  await wait(500);
  const cmd = async (cmd) => (await fetch(`${base}/api/command`, { method: 'POST', headers: H, body: JSON.stringify({ cmd }) })).json();
  await cmd({ type: 'commit.set', level: 'firm', newPassword: 'screenshot' });
  const agent = setInterval(() => fetch(`${base}/api/agent`, { method: 'POST', headers: H, body: JSON.stringify({ url: 'https://www.twitch.tv/directory', app: 'Arc', idle: 2 }) }).catch(() => {}), 1000);
  // fetch every icon once so the pages show them straight away
  const domains = [...c.limits.flatMap(l => l.sites), ...c.blocked.map(b => b.domain)];
  await Promise.all(domains.map(d => fetch(`${base}/api/icon?d=${d}&k=${token}`).catch(() => {})));

  fs.mkdirSync(outDir, { recursive: true });
  const pair = b64url(new TextEncoder().encode(JSON.stringify({ k: c.sync.pairKey, n: c.deviceName, p: 'mac', l: `http://127.0.0.1:${LAN}` })));
  const shots = [
    ['app-light.png', `${base}/app/?platform=mac#t=${token}`, 1280, 800, 'light', 4],
    ['app-dark.png', `${base}/app/?platform=mac#t=${token}`, 1280, 800, 'dark', 4],
    ['phone-light.png', `http://127.0.0.1:${LAN}/phone/#p=${pair}`, 390, 844, 'light', 6],
    ['phone-dark.png', `http://127.0.0.1:${LAN}/phone/#p=${pair}`, 390, 844, 'dark', 6],
  ];
  for (const [file, url, w, h, mode, delay] of shots) {
    process.stdout.write(execFileSync('swift', [path.join(repo, 'scripts/snap.swift'), url, path.join(outDir, file), String(w), String(h), mode, String(delay)], { encoding: 'utf8' }));
  }
  clearInterval(agent);
} finally {
  svc.kill();
  fs.rmSync(root, { recursive: true, force: true });
}
