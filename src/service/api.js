// HTTP: the desktop app, the agent and the CLI talk to 127.0.0.1 with a token.
// The phone (Wi-Fi mode) talks to a second port, and every request it makes is signed.

import http from 'node:http';
import { createHmac } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { safeEqual, randomB64, b64url } from '../core/crypto.js';
import { checkRead } from '../core/remote.js';
import { handleEnvelope, phoneSnapshot } from './inbox.js';
import { PHONE_APP_URL } from '../shared/site.js';

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.ico': 'image/x-icon', '.json': 'application/json', '.webmanifest': 'application/manifest+json', '.woff2': 'font/woff2' };

function send(res, code, body, type = 'application/json') {
  const buf = Buffer.isBuffer(body) ? body : Buffer.from(typeof body === 'string' ? body : JSON.stringify(body));
  res.writeHead(code, { 'Content-Type': type, 'Content-Length': buf.length, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' });
  res.end(buf);
}

function readBody(req, max = 256 * 1024) {
  return new Promise((resolve, reject) => {
    let n = 0; const chunks = [];
    req.on('data', c => { n += c.length; if (n > max) { reject(new Error('too large')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => { try { resolve(chunks.length ? JSON.parse(Buffer.concat(chunks).toString('utf8')) : {}); } catch { reject(new Error('bad json')); } });
    req.on('error', reject);
  });
}

/** Serve a file from one of the mounted folders, refusing anything that climbs out of it. */
function serveStatic(res, mounts, urlPath) {
  for (const [prefix, dir] of mounts) {
    if (!urlPath.startsWith(prefix)) continue;
    let rel = decodeURIComponent(urlPath.slice(prefix.length)) || 'index.html';
    if (rel.endsWith('/')) rel += 'index.html';
    const file = path.resolve(dir, rel);
    if (!file.startsWith(path.resolve(dir) + path.sep)) return send(res, 403, { error: 'forbidden' });
    let st; try { st = fs.statSync(file); } catch { return send(res, 404, 'Not found', 'text/plain'); }
    if (st.isDirectory()) return serveStatic(res, [[prefix, dir]], urlPath.replace(/\/?$/, '/'));
    return send(res, 200, fs.readFileSync(file), MIME[path.extname(file)] || 'application/octet-stream');
  }
  return false;
}

export function lanAddress() {
  for (const list of Object.values(os.networkInterfaces())) for (const a of list || []) if (a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.')) return a.address;
  return null;
}

export function lanHostname() {
  const h = os.hostname().trim();
  if (!h || h === 'localhost') return null;
  return h.endsWith('.local') ? h : `${h}.local`;
}

/** The link a phone opens (or scans) to pair. Everything after # stays on the phone. */
/**
 * A signature that lets a page load one site's icon without the full token: the block page (signed by the
 * helper with the local token) and the phone on Wi-Fi (signed by the service with the pairing key).
 * Without it, any web page or anyone on the network could probe which sites are limited.
 */
export const iconSig = (key, domain) => createHmac('sha256', String(key)).update('icon:' + domain).digest('base64url');

export function pairingLink(engine, lanPort) {
  const c = engine.config;
  const ip = c.sync.lan ? lanAddress() : null;
  const lan = ip ? `http://${ip}:${lanPort}` : null;
  const host = c.sync.lan ? lanHostname() : null;
  const lh = host ? `http://${host}:${lanPort}` : null;
  const payload = { k: c.sync.pairKey, n: c.deviceName, p: engine.platform };
  if (lan) payload.l = lan;
  if (lh && lh !== lan) payload.lh = lh;
  if (c.sync.github) payload.g = { r: c.sync.github.repo, t: c.sync.github.token };
  const frag = '#p=' + b64url(new TextEncoder().encode(JSON.stringify(payload)));
  return { link: (c.sync.github || !lan ? PHONE_APP_URL : `${lan}/phone/`) + frag, lan, relay: !!c.sync.github };
}

export function createServers({ engine, icons, token, src, port, lanPort, log, onSync, checkGithub }) {
  const mounts = [['/app/', path.join(src, 'ui')], ['/phone/', path.join(src, 'phone')], ['/core/', path.join(src, 'core')], ['/shared/', path.join(src, 'shared')]];
  const okHost = h => [`127.0.0.1:${port}`, `localhost:${port}`].includes(h);

  const local = http.createServer(async (req, res) => {
    try {
      const u = new URL(req.url, 'http://x');
      // DNS rebinding: a web page that renames itself to 127.0.0.1 still sends its own Host header
      if (!okHost(req.headers.host || '')) return send(res, 421, { error: 'wrong host' });
      if (req.method === 'GET' && (u.pathname === '/' || u.pathname === '/app')) { res.writeHead(302, { Location: '/app/' }); return res.end(); }
      if (req.method === 'GET' && u.pathname === '/blocked') return serveStatic(res, [['/', path.join(src, 'ui')]], '/blocked.html');
      if (req.method === 'GET' && !u.pathname.startsWith('/api/')) { if (serveStatic(res, mounts, u.pathname) === false) send(res, 404, 'Not found', 'text/plain'); return; }

      // images and blocked-status checks cannot send a header, so they accept a per-site HMAC signature (?s=)
      const isIcon = req.method === 'GET' && u.pathname === '/api/icon', q = u.searchParams;
      const isStatus = req.method === 'GET' && u.pathname === '/api/blocked-status';
      const auth = req.headers.authorization || (isIcon && q.get('k') ? `Bearer ${q.get('k')}` : '');
      const signed = (isIcon || isStatus) && q.get('s') && safeEqual(q.get('s'), iconSig(token, q.get('d') || ''));
      if (!signed && !safeEqual(auth, `Bearer ${token}`)) return send(res, 401, { error: 'unauthorized' });

      if (isStatus) return send(res, 200, engine.statusFor ? engine.statusFor(q.get('d') || '') : { blocked: true });
      if (req.method === 'GET' && u.pathname === '/api/state') return send(res, 200, engine.snapshot());
      if (req.method === 'POST' && u.pathname === '/api/command') {
        const b = await readBody(req);
        if (b.cmd?.type === 'sync.set' && b.cmd.github && checkGithub) {
          const chk = await checkGithub(b.cmd.github);
          if (!chk.ok) return send(res, 400, { status: 'error', error: chk.error });
        }
        const r = await engine.submit(b.cmd, { from: b.from || 'This computer', password: b.password });
        if (r.status === 'applied' && /^(sync|setup)/.test(b.cmd?.type || '')) onSync?.();
        return send(res, r.status === 'error' ? 400 : 200, r);
      }
      if (req.method === 'POST' && u.pathname === '/api/agent') return send(res, 200, engine.report(await readBody(req)));
      if (req.method === 'GET' && u.pathname === '/api/icon') {
        const hit = await icons.get(u.searchParams.get('d') || '');
        if (!hit) return send(res, 404, { error: 'no icon' });
        // an icon is someone else's file: never let it run as a page on this origin
        res.setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; sandbox");
        return send(res, 200, fs.readFileSync(hit.file), hit.type);
      }
      if (req.method === 'POST' && u.pathname === '/api/pair') {
        if (!engine.config.sync.pairKey) { engine.config.sync.pairKey = randomB64(32); engine.saveConfig(); }
        return send(res, 200, pairingLink(engine, lanPort));
      }
      if (req.method === 'GET' && u.pathname === '/api/uninstall') return send(res, 200, { allowed: engine.uninstallAllowed() });
      return send(res, 404, { error: 'not found' });
    } catch (e) { log('api error', e); return send(res, 500, { error: 'Something went wrong in the service.' }); }
  });

  const lan = http.createServer(async (req, res) => {
    try {
      const u = new URL(req.url, 'http://x');
      if (!engine.config.sync.lan) return send(res, 403, { error: 'Wi-Fi access is off on the computer.' });
      if (req.method === 'GET' && (u.pathname === '/' || u.pathname === '/phone')) { res.writeHead(302, { Location: '/phone/' }); return res.end(); }
      if (req.method === 'GET' && !u.pathname.startsWith('/api/')) { if (serveStatic(res, mounts.filter(m => m[0] !== '/app/'), u.pathname) === false) send(res, 404, 'Not found', 'text/plain'); return; }
      if (req.method === 'GET' && u.pathname === '/api/remote/state') {
        if (!(await checkRead(engine.config.sync.pairKey, '/api/remote/state', u.searchParams.get('ts'), u.searchParams.get('sig'), engine.now()))) return send(res, 401, { error: 'Not paired.' });
        const c = engine.config, icons = {};
        for (const d of new Set([...c.limits.flatMap(l => l.sites), ...c.blocked.map(b => b.domain)])) icons[d] = iconSig(c.sync.pairKey, d);
        return send(res, 200, { ...phoneSnapshot(engine), iconSigs: icons });
      }
      if (req.method === 'POST' && u.pathname === '/api/remote/command') return send(res, 200, await handleEnvelope(engine, await readBody(req)));
      if (req.method === 'GET' && u.pathname === '/api/icon') {
        const d = u.searchParams.get('d') || '', s = u.searchParams.get('s') || '';
        if (!engine.config.sync.pairKey || !safeEqual(s, iconSig(engine.config.sync.pairKey, d))) return send(res, 401, { error: 'Not paired.' });
        const hit = await icons.get(d);
        if (!hit) return send(res, 404, { error: 'no icon' });
        res.setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; sandbox");
        return send(res, 200, fs.readFileSync(hit.file), hit.type);
      }
      return send(res, 404, { error: 'not found' });
    } catch (e) { log('lan api error', e); return send(res, 500, { error: 'Something went wrong on the computer.' }); }
  });

  return {
    start() {
      return new Promise((resolve, reject) => {
        local.once('error', reject);
        local.listen(port, '127.0.0.1', () => { lan.on('error', e => log('Wi-Fi port unavailable:', e.message)); lan.listen(lanPort, '0.0.0.0', resolve); });
      });
    },
    stop() { local.close(); lan.close(); },
    local, lan,
  };
}

export function ensureToken(file) {
  try { const t = fs.readFileSync(file, 'utf8').trim(); if (t.length >= 32) return t; } catch {}
  const t = randomB64(32);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, t, { mode: 0o644 });
  return t;
}
