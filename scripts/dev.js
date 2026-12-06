// Run the whole service against a sandbox folder, without admin rights, and print the app's address.
//   npm run dev              service only (nothing on this computer is blocked)
//   npm run dev -- --agent   also run the browser helper, which reads your front tab
//   npm run dev -- --fresh   start from an empty sandbox (shows first-time setup)

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '.dev');
const args = process.argv.slice(2);
if (args.includes('--fresh')) fs.rmSync(root, { recursive: true, force: true });
fs.mkdirSync(root, { recursive: true });
const env = { ...process.env, SHOMER_ROOT: root, SHOMER_PORT: process.env.SHOMER_PORT || '47331', SHOMER_LAN_PORT: process.env.SHOMER_LAN_PORT || '47332' };
const port = env.SHOMER_PORT;

const kids = [];
const run = (file, label) => {
  const k = spawn(process.execPath, [path.join(here, '..', 'src', file)], { env, stdio: ['ignore', 'pipe', 'pipe'] });
  const out = d => process.stdout.write(String(d).split('\n').filter(Boolean).map(l => `[${label}] ${l}\n`).join(''));
  k.stdout.on('data', out); k.stderr.on('data', out);
  k.on('exit', c => { console.log(`[${label}] exited ${c}`); });
  kids.push(k);
};
run('service/main.js', 'service');
if (args.includes('--agent')) run('agent/main.js', 'agent');

const tokenFile = path.join(root, 'data', 'token');
for (let i = 0; i < 50 && !fs.existsSync(tokenFile); i++) await new Promise(r => setTimeout(r, 100));
const token = fs.readFileSync(tokenFile, 'utf8').trim();
console.log(`\n  Shomer (sandbox in ${root})\n  App:   http://127.0.0.1:${port}/app/#t=${encodeURIComponent(token)}\n  Demo:  http://127.0.0.1:${port}/app/?demo\n`);
const stop = () => { kids.forEach(k => k.kill('SIGTERM')); process.exit(0); };
process.on('SIGINT', stop); process.on('SIGTERM', stop);
