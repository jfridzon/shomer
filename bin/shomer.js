#!/usr/bin/env node
// shomer: the command line for an installed Shomer.
//   shomer open | status | doctor | uninstall | version

import fs from 'node:fs';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { files, PORT, LAN_PORT, PLATFORM, HOSTS, DATA, SANDBOX } from '../src/service/paths.js';
import { BEGIN } from '../src/service/enforce/hosts.js';

const CODE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = `http://127.0.0.1:${PORT}`;
const tty = process.stdout.isTTY && !process.env.NO_COLOR;
const paint = (c, s) => tty ? `\x1b[${c}m${s}\x1b[0m` : s;
const ok = s => console.log(`  ${paint(32, '✓')} ${s}`);
const bad = s => console.log(`  ${paint(31, '✗')} ${s}`);
const note = s => console.log(`  ${paint(2, s)}`);
const hm = sec => { const m = Math.round(sec / 60); return m >= 60 ? `${Math.floor(m / 60)}h${m % 60 ? ` ${m % 60}m` : ''}` : `${m}m`; };
const clock = t => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

function token() { try { return fs.readFileSync(files.token, 'utf8').trim(); } catch { return null; } }

async function api(p) {
  const t = token();
  if (!t) throw new Error(`can't read ${files.token}`);
  const r = await fetch(BASE + p, { headers: { Authorization: `Bearer ${t}` }, signal: AbortSignal.timeout(4000) });
  if (!r.ok) throw new Error(`service answered ${r.status}`);
  return r.json();
}

async function status() {
  let s;
  try { s = await api('/api/state'); } catch (e) { console.error(`Shomer's service isn't answering (${e.message}). Try: shomer doctor`); process.exit(1); }
  const c = s.config, st = s.state;
  if (!c.setupDone) { console.log('Shomer is installed but not set up yet. Run: shomer open'); return; }
  console.log(`${paint(1, 'Shomer')}  commitment ${c.commitment.level}${st.focus ? `  ·  focus until ${clock(st.focus.end)}` : ''}${st.quiet ? '  ·  quiet hours' : ''}`);
  for (const l of st.limits.filter(l => l.applies)) {
    const tag = { off: paint(31, 'used up'), focus: paint(34, 'focus'), quiet: paint(34, 'quiet hours'), low: paint(33, `${hm(l.leftSec)} left`) }[l.status] || `${hm(l.leftSec)} left`;
    console.log(`  ${l.name.padEnd(22)} ${hm(l.usedSec).padStart(7)} / ${hm(l.allowedSec).padEnd(7)} ${tag}`);
  }
  if (st.blocked.length) console.log(`  ${paint(2, 'Blocked now:')} ${st.blocked.map(b => b.domain).join(', ')}`);
  if (s.pending.length) console.log(`  ${paint(2, 'Waiting:')} ${s.pending.length} change${s.pending.length > 1 ? 's' : ''}`);
  if (!s.agent.connected) console.log(`  ${paint(33, 'Not counting:')} the browser helper isn't running. Try: shomer doctor`);
}

async function doctor() {
  console.log(paint(1, `Shomer doctor (${PLATFORM}${SANDBOX ? ', sandbox' : ''})`));
  const [maj] = process.versions.node.split('.').map(Number);
  maj >= 22 ? ok(`Node ${process.versions.node}`) : bad(`Node ${process.versions.node}: Shomer needs Node 22 or newer`);
  fs.existsSync(DATA) ? ok(`Data folder ${DATA}`) : bad(`No data folder at ${DATA}: is Shomer installed?`);
  token() ? ok('Can read the local access token') : bad(`Can't read ${files.token}`);
  let s = null;
  try { s = await api('/api/state'); ok(`Service answering on 127.0.0.1:${PORT} (v${s.version})`); }
  catch (e) {
    bad(`Service not answering on 127.0.0.1:${PORT} (${e.message})`);
    if (PLATFORM === 'mac') note('Start it: sudo launchctl kickstart -k system/app.shomer.service');
    if (PLATFORM === 'win') note('Start it (as admin): Start-ScheduledTask -TaskName "Shomer Service"');
  }
  if (s) {
    s.config.setupDone ? ok(`Set up, commitment: ${s.config.commitment.level}`) : bad('Not set up yet: run shomer open');
    if (s.agent.connected) ok(`Browser helper reporting${s.live?.host ? ` (in front: ${s.live.host})` : ''}`);
    else {
      bad('Browser helper not reporting, so time isn\'t counted');
      if (PLATFORM === 'mac') note('Open Shomer once from Applications. If macOS asked about controlling your browser, allow it in System Settings → Privacy & Security → Automation → Shomer.');
      if (PLATFORM === 'win') note('Sign out and back in, or run: Start-ScheduledTask -TaskName "Shomer Agent"');
    }
    const want = s.state.blocked.length;
    let hosts = ''; try { hosts = fs.readFileSync(HOSTS, 'utf8'); } catch {}
    if (!want) ok('Nothing blocked right now');
    else hosts.includes(BEGIN) ? ok(`Hosts file blocks ${want} site${want > 1 ? 's' : ''}`) : bad(`${want} site(s) should be blocked but the hosts file has no Shomer section`);
    if (s.config.sync.lan) {
      try { const r = await fetch(`http://127.0.0.1:${LAN_PORT}/api/remote/state`, { signal: AbortSignal.timeout(3000) }); ok(`Phone over Wi-Fi: listening on port ${LAN_PORT} (${r.status === 401 ? 'locked to your paired phone' : r.status})`); }
      catch { bad(`Phone over Wi-Fi is on but port ${LAN_PORT} isn't answering`); }
    } else note('Phone over Wi-Fi: off');
    if (s.config.sync.github) ok(`Phone anywhere: GitHub relay ${s.config.sync.github.repo}`);
  }
}

function open() {
  if (PLATFORM === 'mac') {
    if (fs.existsSync('/Applications/Shomer.app')) return spawn('open', ['-a', '/Applications/Shomer.app'], { stdio: 'inherit' });
  } else if (PLATFORM === 'win') {
    const exe = path.join(CODE, 'Shomer.exe');
    if (fs.existsSync(exe)) return spawn(exe, [], { detached: true, stdio: 'ignore' }).unref();
  }
  const t = token();
  console.log(t ? `Open this in a browser on this computer:\n  ${BASE}/app/#t=${t}` : `Shomer's token isn't readable at ${files.token}.`);
}

function uninstall() {
  if (PLATFORM === 'mac') {
    const script = path.join(CODE, 'scripts', 'uninstall-mac.sh');
    const r = spawnSync('sudo', ['/bin/sh', script, ...process.argv.slice(3)], { stdio: 'inherit' });
    process.exit(r.status ?? 1);
  }
  if (PLATFORM === 'win') {
    console.log('Run this in PowerShell as administrator:');
    console.log(`  & "${path.join(CODE, 'scripts', 'uninstall-windows.ps1')}"`);
    return;
  }
  console.log('Shomer installs on macOS and Windows only.');
}

const HELP = `shomer <command>

  open        open the Shomer window
  status      today's limits, focus, what is blocked
  doctor      check every part of the install and say what to fix
  uninstall   remove Shomer (asks the service first: commitment rules apply)
  version     print the version`;

const cmd = process.argv[2] || 'help';
const run = { status, doctor, open, uninstall, version: () => console.log(JSON.parse(fs.readFileSync(path.join(CODE, 'package.json'), 'utf8')).version), help: () => console.log(HELP) }[cmd];
if (!run) { console.error(`Unknown command "${cmd}".\n\n${HELP}`); process.exit(2); }
await run();
