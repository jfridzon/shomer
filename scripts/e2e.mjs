// End-to-end checks against a real install (CI runs this on fresh Mac and Windows machines).
//   node scripts/e2e.mjs setup          finish setup with one limit and example.com blocked
//   node scripts/e2e.mjs blocked        the hosts file and Chrome policy block example.com
//   node scripts/e2e.mjs firm           turn on a firm commitment (password 2468)
//   node scripts/e2e.mjs clean          nothing of Shomer is left in hosts or browser policies
import fs from 'node:fs';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { files, PORT, HOSTS, PLATFORM, MANAGED_PREFS } from '../src/service/paths.js';
import { BEGIN } from '../src/service/enforce/hosts.js';

const wait = ms => new Promise(r => setTimeout(r, ms));
const fail = m => { console.error('FAIL: ' + m); process.exit(1); };
const pass = m => console.log('ok: ' + m);

async function command(cmd) {
  const token = fs.readFileSync(files.token, 'utf8').trim();
  const r = await fetch(`http://127.0.0.1:${PORT}/api/command`, { method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ cmd }) });
  const j = await r.json();
  if (j.status !== 'applied') fail(`${cmd.type}: ${JSON.stringify(j)}`);
  pass(`${cmd.type} applied`);
}

const hosts = () => { try { return fs.readFileSync(HOSTS, 'utf8'); } catch { return ''; } };
const chromePolicy = () => {
  if (PLATFORM === 'mac') { try { return fs.readFileSync(path.join(MANAGED_PREFS, 'com.google.Chrome.plist'), 'utf8'); } catch { return ''; } }
  try { return execFileSync('reg', ['query', 'HKLM\\SOFTWARE\\Policies\\Google\\Chrome\\URLBlocklist'], { encoding: 'utf8' }); } catch { return ''; }
};
async function until(what, f, ms = 15000) {
  for (const t0 = Date.now(); Date.now() - t0 < ms; await wait(300)) if (f()) return pass(what);
  fail(what);
}

const step = process.argv[2];
if (step === 'setup') await command({ type: 'setup.finish', deviceName: 'CI', limits: [{ name: 'YouTube', sites: ['youtube.com'], minutes: 30 }], blocked: ['example.com'], adult: true, level: 'off' });
else if (step === 'blocked') {
  await until('hosts file blocks example.com', () => hosts().includes('0.0.0.0 example.com') && hosts().includes(BEGIN));
  await until('Chrome policy blocks example.com', () => chromePolicy().includes('example.com'));
} else if (step === 'firm') await command({ type: 'commit.set', level: 'firm', newPassword: '2468' });
else if (step === 'clean') {
  await until('hosts file has no Shomer lines', () => !hosts().includes(BEGIN), 5000);
  await until('Chrome policy removed', () => !chromePolicy().includes('example.com'), 5000);
} else fail(`unknown step "${step}"`);
