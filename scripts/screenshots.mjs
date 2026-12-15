// Regenerates docs/images/*.png with purely synthetic demo data (zero personal data):
//   - Native macOS Shomer.app: Today, Insights, Limits, light and dark (build it first: npm run build:mac)
//   - Native iOS ShomeriOS in the booted Simulator: Today, Limits, Insights, light and dark, when
//     apple/build/ios-sim has a simulator build (see apple/README.md)
//   - with --web: the phone web app and the /blocked page (not used by the README any more)
// While capturing, a fake browser helper keeps a YouTube video in front so the live timer has something to show.
//   - with --device: native iOS on a connected, unlocked iPhone (install it first: apple/scripts/install-ios.sh)
// Usage: node scripts/screenshots.mjs [--web] [--no-sim] [--device] [--keep]   (--keep leaves the demo service running)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { sample } from '../src/shared/demo.js';
import { randomB64, b64url, sign } from '../src/core/crypto.js';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const outDir = path.join(repo, 'docs', 'images');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'shomer-shots-'));
const PORT = 47361, LAN = 47362, base = `http://127.0.0.1:${PORT}`;
const wait = ms => new Promise(r => setTimeout(r, ms));

const { c, u, ev } = sample(Date.now());
c.sync = { pairKey: randomB64(32), lan: true, github: null };
c.phones = [];
fs.mkdirSync(path.join(root, 'data'), { recursive: true });
for (const [k, v] of Object.entries({ config: c, usage: u, events: ev })) {
  fs.writeFileSync(path.join(root, 'data', `${k}.json`), JSON.stringify(v));
}

const svc = spawn(process.execPath, [path.join(repo, 'src/service/main.js')], {
  env: { ...process.env, SHOMER_ROOT: root, SHOMER_PORT: String(PORT), SHOMER_LAN_PORT: String(LAN), SHOMER_PLATFORM: 'mac' },
  stdio: 'ignore',
});

let agentTimer = null;
try {
  let token = null;
  for (let i = 0; i < 40 && !token; i++) {
    await wait(250);
    try { token = fs.readFileSync(path.join(root, 'data', 'token'), 'utf8').trim(); } catch {}
  }
  const H = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  await wait(400);
  const cmd = async (cmd) => (await fetch(`${base}/api/command`, { method: 'POST', headers: H, body: JSON.stringify({ cmd }) })).json();
  // shots taken late at night would otherwise show every limit in the demo's quiet hours
  await cmd({ type: 'quiet.set', on: false, from: '23:00', to: '07:00' });
  await cmd({ type: 'commit.set', level: 'firm', newPassword: 'screenshot' });

  const sendAgent = () => fetch(`${base}/api/agent`, {
    method: 'POST',
    headers: H,
    body: JSON.stringify({ url: 'https://www.youtube.com/watch?v=demo', app: 'Arc', idle: 2 }),
  }).catch(() => {});
  await sendAgent();
  agentTimer = setInterval(sendAgent, 1000);

  const domains = [...c.limits.flatMap(l => l.sites), ...c.blocked.map(b => b.domain)];
  await Promise.all(domains.map(d => fetch(`${base}/api/icon?d=${d}&k=${token}`).catch(() => {})));

  fs.mkdirSync(outDir, { recursive: true });
  const macBin = path.join(repo, 'dist', 'Shomer.app', 'Contents', 'MacOS', 'Shomer');
  if (fs.existsSync(macBin)) {
    const macShots = [
      ['app-dark.png', 'dark', 'today'],
      ['app-light.png', 'light', 'today'],
      ['mac-insights-dark.png', 'dark', 'insights'],
      ['mac-insights-light.png', 'light', 'insights'],
      ['mac-limits-dark.png', 'dark', 'limits'],
      ['mac-limits-light.png', 'light', 'limits'],
    ];
    for (const [file, appearance, tab] of macShots) {
      await sendAgent();
      execFileSync(macBin, [], {
        env: {
          ...process.env,
          SHOMER_PORT: String(PORT),
          SHOMER_DATA: path.join(root, 'data'),
          SHOMER_HELPER: 'off',
          SHOMER_APPEARANCE: appearance,
          SHOMER_TAB: tab,
          SHOMER_SNAP: path.join(outDir, file),
        },
        timeout: 20000,
      });
      console.log(`Captured ${path.join(outDir, file)}`);
    }
  }

  // Capture Phone PWA first while Focus is off, then enable Focus for interactive /blocked screenshots
  const pair = b64url(new TextEncoder().encode(JSON.stringify({ k: c.sync.pairKey, n: c.deviceName, p: 'mac', l: `http://127.0.0.1:${LAN}` })));
  const phoneShots = !process.argv.includes('--web') ? [] : [
    ['phone-light.png', `http://127.0.0.1:${LAN}/phone/#p=${pair}`, 390, 844, 'light', 7],
    ['phone-dark.png', `http://127.0.0.1:${LAN}/phone/#p=${pair}`, 390, 844, 'dark', 7],
  ];
  for (const [file, url, w, h, mode, delay] of phoneShots) {
    process.stdout.write(execFileSync('swift', [path.join(repo, 'scripts/snap.swift'), url, path.join(outDir, file), String(w), String(h), mode, String(delay)], { encoding: 'utf8' }));
  }

  // Optional native iOS Simulator capture if built & booted (skip with --no-sim)
  const simApp = path.join(repo, 'apple', 'build', 'ios-sim', 'Build', 'Products', 'Release-iphonesimulator', 'ShomeriOS.app');
  if (!process.argv.includes('--no-sim') && fs.existsSync(simApp)) {
    try {
      const booted = execFileSync('xcrun', ['simctl', 'list', 'devices', 'booted'], { encoding: 'utf8' });
      if (booted.includes('(Booted)')) {
        const sim = (...a) => execFileSync('xcrun', ['simctl', ...a], { stdio: 'ignore' });
        sim('status_bar', 'booted', 'override', '--time', '9:41', '--batteryState', 'charged', '--batteryLevel', '100', '--cellularBars', '4', '--wifiBars', '3');
        sim('install', 'booted', simApp);
        for (const mode of ['light', 'dark']) {
          sim('ui', 'booted', 'appearance', mode);
          for (const tab of ['today', 'limits', 'insights']) {
            try { sim('terminate', 'booted', 'io.github.jfridzon.shomer'); } catch {}
            execFileSync('xcrun', ['simctl', 'launch', 'booted', 'io.github.jfridzon.shomer'], {
              env: { ...process.env, SIMCTL_CHILD_SHOMER_TAB: tab, SIMCTL_CHILD_SHOMER_SIM_PAIR: `#p=${pair}` },
              stdio: 'ignore',
            });
            await sendAgent();
            await wait(4500);
            const file = path.join(outDir, `ios-${tab}-${mode}.png`);
            sim('io', 'booted', 'screenshot', file);
            console.log(`Captured ${file}`);
          }
        }
      }
    } catch (e) {
      console.error('Simulator capture skipped:', e.message);
    }
  }

  // Native iOS on a connected iPhone (--device): the installed app runs in snapshot mode against this demo over Wi-Fi.
  // Its real pairing, widgets and Live Activity are untouched (see apple/ShomeriOS/PhoneSnapshots.swift).
  if (process.argv.includes('--device')) {
    // the address of the interface that carries the default route (Wi-Fi, or the iPhone's own hotspot)
    const iface = execFileSync('route', ['-n', 'get', 'default'], { encoding: 'utf8' }).match(/interface: (\S+)/)?.[1] || 'en0';
    const ip = process.env.SHOMER_LAN_IP || Object.values(os.networkInterfaces()[iface] || []).find(a => a.family === 'IPv4')?.address;
    if (!ip) throw new Error(`No IPv4 address on ${iface}; set SHOMER_LAN_IP`);
    const devPair = b64url(new TextEncoder().encode(JSON.stringify({ k: c.sync.pairKey, n: c.deviceName, p: 'mac', l: `http://${ip}:${LAN}` })));
    const listFile = path.join(root, 'devices.json');
    execFileSync('xcrun', ['devicectl', 'list', 'devices', '--json-output', listFile], { stdio: 'ignore' });
    const dev = JSON.parse(fs.readFileSync(listFile, 'utf8')).result.devices
      .find(d => d.hardwareProperties?.platform === 'iOS' && d.hardwareProperties?.reality === 'physical' && d.connectionProperties?.tunnelState !== 'unavailable');
    if (!dev) throw new Error('No connected iPhone');
    const id = dev.identifier, bundle = 'io.github.jfridzon.shomer';
    const env = JSON.stringify({ SHOMER_PHONE_SNAPS: '1', SHOMER_SIM_PAIR: `#p=${devPair}` });
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', id, '--terminate-existing', '--environment-variables', env, bundle], { stdio: 'inherit' });
    const pulled = path.join(root, 'phone');
    let done = false;
    for (let i = 0; i < 40 && !done; i++) {
      await wait(5000);
      await sendAgent();
      fs.rmSync(pulled, { recursive: true, force: true });
      try {
        execFileSync('xcrun', ['devicectl', 'device', 'copy', 'from', '--device', id, '--domain-type', 'appDataContainer',
          '--domain-identifier', bundle, '--source', 'Documents/snaps', '--destination', pulled], { stdio: 'ignore' });
      } catch {}
      if (fs.existsSync(path.join(pulled, 'error.txt'))) throw new Error(fs.readFileSync(path.join(pulled, 'error.txt'), 'utf8'));
      done = fs.existsSync(path.join(pulled, 'done.txt'));
    }
    if (!done) throw new Error('iPhone capture timed out (is the phone unlocked?)');
    // back to the real computer
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', id, '--terminate-existing', bundle], { stdio: 'ignore' });
    for (const mode of ['dark', 'light']) {
      const shots = ['today', 'limits', 'insights'].map(t => path.join(pulled, `phone-${t}-${mode}.png`));
      const out = path.join(outDir, `iphone-${mode}.png`);
      execFileSync('swift', [path.join(repo, 'scripts/phone-frame.swift'), out, mode, ...shots], { stdio: 'inherit' });
      console.log(`Captured ${out}`);
    }
  }

  if (process.argv.includes('--keep')) {
    console.log(`Demo service left running on ${base} (data ${root}). Ctrl-C to stop.`);
    await new Promise(() => {});
  }
  // Turn Focus on so /blocked stays active instead of redirecting via /api/blocked-status
  if (!process.argv.includes('--web')) throw Object.assign(new Error('done'), { quiet: true });
  await cmd({ type: 'focus.start', minutes: 25 });
  const blockedPayload = {
    h: 'instagram.com',
    r: 'focus',
    u: Date.now() + 25 * 60_000,
    o: 'https://instagram.com/',
    sig: sign(c.sync.pairKey, 'blocked:instagram.com'),
  };
  const blockedUrl = `${base}/blocked?b=${b64url(new TextEncoder().encode(JSON.stringify(blockedPayload)))}`;
  const blockedShots = [
    ['blocked-dark.png', blockedUrl, 1280, 800, 'dark', 2.4],
    ['blocked-light.png', blockedUrl, 1280, 800, 'light', 2.4],
  ];
  for (const [file, url, w, h, mode, delay] of blockedShots) {
    process.stdout.write(execFileSync('swift', [path.join(repo, 'scripts/snap.swift'), url, path.join(outDir, file), String(w), String(h), mode, String(delay)], { encoding: 'utf8' }));
  }
} catch (e) {
  if (!e.quiet) throw e;
} finally {
  if (agentTimer) clearInterval(agentTimer);
  svc.kill();
  await wait(300);
  fs.rmSync(root, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
}
