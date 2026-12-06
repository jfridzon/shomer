// Shomer agent: runs as the logged-in user, tells the service what is in front, and sends a tab
// to the "blocked" page when the service says so. It holds no rules itself.

import fs from 'node:fs';
import { createHmac } from 'node:crypto';
import { files, PORT, PLATFORM } from '../service/paths.js';
import { hostOf } from '../core/domains.js';

const P = PLATFORM === 'win' ? await import('./win.js') : await import('./mac.js');
const BASE = `http://127.0.0.1:${PORT}`;
const wait = ms => new Promise(r => setTimeout(r, ms));
let token = null;

function readToken() {
  try { token = fs.readFileSync(files.token, 'utf8').trim(); } catch { token = null; }
  return token;
}

async function post(path, body) {
  if (!token && !readToken()) throw new Error('no token yet');
  const r = await fetch(BASE + path, { method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(5000) });
  if (r.status === 401) { token = null; throw new Error('token changed'); }
  return r.json();
}

const recent = new Map(); // host -> last redirect time, so a slow page is not hammered

async function loop() {
  for (;;) {
    let s = null;
    try {
      s = await P.sample();
      const r = await post('/api/agent', { url: s.url, app: s.app, idle: s.idle, media: s.media });
      const host = hostOf(s.url || '');
      if (r.block && host && Date.now() - (recent.get(host) || 0) > 4000) {
        recent.set(host, Date.now());
        const sig = createHmac('sha256', token).update('icon:' + r.block.domain).digest('base64url'); // lets the page show this one icon
        const q = new URLSearchParams({ d: r.block.domain, r: r.block.reason, l: r.block.label || '', u: r.block.until || '', s: sig });
        await P.redirect(s, `${BASE}/blocked?${q}`);
      }
      for (const n of r.notes || []) await P.notify(n);
    } catch { await wait(5000); }
    await wait(s && s.browser ? 2500 : 5000);
  }
}

// The Shomer app runs this as its child. If the app is killed, leave too: it restarts with a fresh helper.
const parent = process.ppid;
setInterval(() => {
  if (process.platform !== 'win32' && process.ppid !== parent) process.exit(0); // re-parented to launchd
  try { process.kill(parent, 0); } catch (e) { if (e.code === 'ESRCH') process.exit(0); }
}, 5000).unref();

loop();
