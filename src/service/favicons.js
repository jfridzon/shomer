// Site icons, fetched from the site itself (never from a third-party icon service) and cached on disk.
// Fetched when a site is added, before it can be blocked by the hosts file.

import fs from 'node:fs';
import path from 'node:path';
import { normalizeDomain } from '../core/domains.js';

const TYPES = { png: 'image/png', ico: 'image/x-icon', svg: 'image/svg+xml', jpg: 'image/jpeg', webp: 'image/webp' };

function sniff(buf) {
  if (buf[0] === 0x89 && buf[1] === 0x50) return 'png';
  if (buf[0] === 0 && buf[1] === 0 && buf[2] === 1) return 'ico';
  if (buf[0] === 0xff && buf[1] === 0xd8) return 'jpg';
  if (buf.slice(0, 4).toString() === 'RIFF') return 'webp';
  if (/<svg[\s>]/i.test(buf.slice(0, 600).toString())) return 'svg';
  return null;
}

async function get(url, ms = 6000) {
  const ctl = new AbortController(), t = setTimeout(() => ctl.abort(), ms);
  try {
    const r = await fetch(url, { signal: ctl.signal, redirect: 'follow', headers: { 'User-Agent': 'Mozilla/5.0 Shomer/1.0', Accept: '*/*' } });
    if (!r.ok) return null;
    return { url: r.url, buf: Buffer.from(await r.arrayBuffer()) };
  } catch { return null; } finally { clearTimeout(t); }
}

/** Candidate icon URLs from a page, biggest first. */
export function iconLinks(html, base) {
  const out = [];
  for (const m of html.matchAll(/<link\b[^>]*>/gi)) {
    const tag = m[0];
    const rel = /rel\s*=\s*["']?([^"'>]+)/i.exec(tag)?.[1]?.toLowerCase() || '';
    if (!/icon/.test(rel) || /mask-icon/.test(rel)) continue;
    const href = /href\s*=\s*["']?([^"'\s>]+)/i.exec(tag)?.[1];
    if (!href) continue;
    const size = Math.max(0, ...((/sizes\s*=\s*["']?([^"'>]+)/i.exec(tag)?.[1] || '').match(/\d+/g) || [0]).map(Number));
    try { out.push({ href: new URL(href.replace(/&amp;/g, '&'), base).href, size: rel.includes('apple-touch') ? Math.max(size, 180) : size }); } catch {}
  }
  return out.sort((a, b) => b.size - a.size).map(x => x.href);
}

export class Icons {
  constructor(dir, bundled) { this.dir = dir; this.bundled = bundled; this.inflight = new Map(); }

  file(domain) {
    for (const d of [this.dir, this.bundled]) {
      if (!d) continue;
      for (const ext of Object.keys(TYPES)) {
        const f = path.join(d, `${domain}.${ext}`);
        if (fs.existsSync(f)) return { file: f, type: TYPES[ext] };
      }
    }
    return null;
  }

  /** Cached icon, fetching it once if needed. Null if the site has none we can read. */
  async get(input) {
    const domain = normalizeDomain(input);
    if (!domain) return null;
    const hit = this.file(domain);
    if (hit) return hit;
    const miss = path.join(this.dir, `${domain}.none`);
    if (fs.existsSync(miss) && Date.now() - fs.statSync(miss).mtimeMs < 7 * 864e5) return null;
    if (!this.inflight.has(domain)) this.inflight.set(domain, this.fetch(domain).finally(() => this.inflight.delete(domain)));
    return this.inflight.get(domain);
  }

  async fetch(domain) {
    fs.mkdirSync(this.dir, { recursive: true });
    const page = (await get(`https://${domain}/`)) || (await get(`https://www.${domain}/`));
    const urls = page ? iconLinks(page.buf.toString('utf8', 0, 200000), page.url) : [];
    urls.push(`https://${domain}/favicon.ico`, `https://www.${domain}/favicon.ico`);
    for (const u of urls.slice(0, 6)) {
      const r = await get(u);
      if (!r || r.buf.length < 70 || r.buf.length > 600000) continue;
      const ext = sniff(r.buf);
      if (!ext) continue;
      const f = path.join(this.dir, `${domain}.${ext}`);
      fs.writeFileSync(f, r.buf);
      return { file: f, type: TYPES[ext] };
    }
    fs.writeFileSync(path.join(this.dir, `${domain}.none`), '');
    return null;
  }
}
