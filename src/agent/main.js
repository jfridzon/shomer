// Shomer agent: runs as the logged-in user, tells the service what is in front, and sends a tab
// to the "blocked" page when the service says so. It holds no rules itself.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHmac } from 'node:crypto';
import { files, PORT, PLATFORM } from '../service/paths.js';
import { hostOf } from '../core/domains.js';

const P = PLATFORM === 'win' ? await import('./win.js') : await import('./mac.js');
const BASE = `http://127.0.0.1:${PORT}`;
const wait = ms => new Promise(r => setTimeout(r, ms));
let token = null;

// Guarantee at most one agent instance runs for the current user session.
const LOCK_FILE = path.join(os.tmpdir(), `shomer-agent-${process.getuid?.() ?? 'u'}.pid`);
try {
  const prev = Number(fs.readFileSync(LOCK_FILE, 'utf8').trim());
  if (prev && prev !== process.pid) {
    try { process.kill(prev, 0); process.exit(0); } catch {}
  }
} catch {}
try { fs.writeFileSync(LOCK_FILE, String(process.pid)); } catch {}
const cleanupLock = () => { try { if (Number(fs.readFileSync(LOCK_FILE, 'utf8').trim()) === process.pid) fs.unlinkSync(LOCK_FILE); } catch {} };
process.on('exit', cleanupLock);
process.on('SIGINT', () => { cleanupLock(); process.exit(0); });
process.on('SIGTERM', () => { cleanupLock(); process.exit(0); });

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

const recent = new Map(); // canonical domain -> { url, at, cleanPolls }
let lastRedirectAt = 0;
let lastQuitAt = 0;

function logAgent(msg) {
  try {
    const f = '/tmp/shomer-agent.log';
    const line = `${new Date().toISOString()} ${msg}\n`;
    let prev = '';
    try { prev = fs.readFileSync(f, 'utf8'); } catch {}
    const lines = prev.split('\n').filter(Boolean).slice(-60);
    lines.push(line.trimEnd());
    fs.writeFileSync(f, lines.join('\n') + '\n');
  } catch {}
}

async function loop() {
  for (;;) {
    let s = null;
    try {
      s = await P.sample();
      const r = await post('/api/agent', { url: s.url, app: s.app, bundle: s.bundle, idle: s.idle, media: s.media, playing: s.playing || [] });
      const urlStr = s.url || '';
      const host = hostOf(urlStr);
      const onBlocked = !urlStr || host === '127.0.0.1' || host === 'localhost' || urlStr.includes('/blocked');

      if (!r.block && host && !onBlocked) {
        // Require 2 consecutive clean polls on a different non-blocked site before clearing cooldown,
        // and never clear within 5 seconds of the most recent redirect.
        if (Date.now() - lastRedirectAt > 5000) {
          for (const [dom, entry] of recent) {
            if (entry.url !== urlStr) {
              entry.cleanPolls = (entry.cleanPolls || 0) + 1;
              if (entry.cleanPolls >= 2) recent.delete(dom);
            }
          }
        }
      }

      if (r.block && host && !onBlocked) {
        const key = r.block.domain || host;
        const prev = recent.get(key);
        const now = Date.now();
        // Never hammer an already-redirected tab: 60s on same URL, 10s even if subdomain changed.
        if (!prev || (prev.url !== urlStr && now - prev.at > 10000) || (now - prev.at > 60000)) {
          recent.set(key, { url: urlStr, at: now, cleanPolls: 0 });
          lastRedirectAt = now;
          const sig = createHmac('sha256', token).update('icon:' + r.block.domain).digest('base64url');
          const payload = { d: r.block.domain, r: r.block.reason, l: r.block.label || '', u: r.block.until || 0, s: sig };
          if (/^https?:\/\//i.test(urlStr)) payload.orig = urlStr;
          if (r.block.usedMin != null) payload.used = Math.round(r.block.usedMin);
          if (r.block.allowMin != null) payload.allow = Math.round(r.block.allowMin);
          if (r.block.mult != null) payload.mult = Number(r.block.mult.toFixed(2));
          if (r.block.sessMin != null) payload.sess = Math.round(r.block.sessMin);
          const b = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
          logAgent(`redirect ${s.bundle || s.app} host=${host} reason=${r.block.reason}`);
          await P.redirect(s, `${BASE}/blocked?b=${b}`);
          recent.set(key, { url: urlStr, at: Date.now(), cleanPolls: 0 });
          lastRedirectAt = Date.now();
          await wait(2500); // give the browser time to commit /blocked before the next sample
        }
      } else if (r.redirect && !onBlocked && Date.now() - lastRedirectAt > 1500) {
        lastRedirectAt = Date.now();
        logAgent(`redirect-shorts ${s.bundle || s.app} url=${urlStr} -> ${r.redirect}`);
        await P.redirect(s, r.redirect);
        await wait(1200);
      }
      // an app limit ran out (or Focus / the curfew is on): close the app, at most every 10 seconds
      if (r.killApp && P.quitApp && Date.now() - lastQuitAt > 10000) {
        lastQuitAt = Date.now();
        logAgent(`quit ${r.killApp.bundle || r.killApp.name} reason=${r.killApp.reason}`);
        await P.quitApp(r.killApp);
      }
      for (const n of r.notes || []) await P.notify(n);
    } catch { await wait(4000); }
    await wait(s && s.browser ? 1500 : 4000);
  }
}

// The Shomer app runs this as its child. If the app is killed, leave too: it restarts with a fresh helper.
const parent = process.ppid;
setInterval(() => {
  if (process.platform !== 'win32' && process.ppid !== parent) process.exit(0); // re-parented to launchd
  try { process.kill(parent, 0); } catch (e) { if (e.code === 'ESRCH') process.exit(0); }
}, 5000).unref();

loop();
