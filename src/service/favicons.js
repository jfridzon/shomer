// Site icons, fetched from the site itself (never from a third-party icon service) and cached on disk.
// Lookups go straight to DNS, past the hosts file, so a site's icon still loads after it is blocked
// (unless the service asks for the system's lookup; see Icons).

import fs from 'node:fs';
import path from 'node:path';
import https from 'node:https';
import dns from 'node:dns';
import { normalizeDomain } from '../core/domains.js';

const TYPES = { png: 'image/png', ico: 'image/x-icon', svg: 'image/svg+xml', jpg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif' };

export function sniff(buf) {
  if (buf[0] === 0x89 && buf[1] === 0x50) return 'png';
  if (buf[0] === 0 && buf[1] === 0 && (buf[2] === 1 || buf[2] === 2)) return 'ico';
  if (buf[0] === 0xff && buf[1] === 0xd8) return 'jpg';
  if (buf.slice(0, 4).toString() === 'RIFF') return 'webp';
  if (buf.slice(0, 3).toString() === 'GIF') return 'gif';
  if (/<svg[\s>]/i.test(buf.slice(0, 1000).toString())) return 'svg';
  return null;
}

// resolve with real DNS (c-ares), not getaddrinfo, which would read the hosts file Shomer writes
function lookup(host, opts, cb) {
  dns.resolve4(host, (e4, a4) => {
    if (!e4 && a4?.length) return opts?.all ? cb(null, a4.map(a => ({ address: a, family: 4 }))) : cb(null, a4[0], 4);
    dns.resolve6(host, (e6, a6) => {
      if (!e6 && a6?.length) return opts?.all ? cb(null, a6.map(a => ({ address: a, family: 6 }))) : cb(null, a6[0], 6);
      cb(e4 || e6 || new Error('no address'));
    });
  });
}

/** GET over https, following up to 4 redirects. Resolves {url, buf} or null. */
export function get(url, { ms = 6000, max = 600000, hops = 4, lookupImpl = lookup } = {}) {
  return new Promise(resolve => {
    let u; try { u = new URL(url); } catch { return resolve(null); }
    if (u.protocol !== 'https:') return resolve(null);
    const req = https.get(u, { lookup: lookupImpl, timeout: ms, headers: { 'User-Agent': 'Mozilla/5.0 (compatible; Shomer/1.0)', Accept: '*/*' } }, res => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && hops > 0) {
        res.resume();
        return resolve(get(new URL(res.headers.location, u).href, { ms, max, hops: hops - 1, lookupImpl }));
      }
      if (res.statusCode !== 200) { res.resume(); return resolve(null); }
      const chunks = []; let n = 0;
      res.on('data', c => { n += c.length; if (n > max) { req.destroy(); resolve(null); } else chunks.push(c); });
      res.on('end', () => resolve({ url: u.href, buf: Buffer.concat(chunks) }));
      res.on('error', () => resolve(null));
    });
    req.on('timeout', () => { req.destroy(); resolve(null); });
    req.on('error', () => resolve(null));
  });
}

/**
 * Candidate icon URLs from a page, best first. Plain icons (usually transparent) come before
 * apple-touch icons, which often sit on a solid tile.
 */
export function iconLinks(html, base) {
  const out = [];
  for (const m of html.matchAll(/<link\b[^>]*>/gi)) {
    const tag = m[0];
    const rel = /rel\s*=\s*["']?([^"'>]+)/i.exec(tag)?.[1]?.toLowerCase() || '';
    if (!/icon/.test(rel) || /mask-icon/.test(rel)) continue;
    const href = /href\s*=\s*["']?([^"'\s>]+)/i.exec(tag)?.[1];
    if (!href || href.startsWith('data:')) continue;
    const sizes = /sizes\s*=\s*["']?([^"'>]+)/i.exec(tag)?.[1] || '';
    const size = /any/i.test(sizes) || /\.svg(\?|$)/i.test(href) ? 512 : Math.max(0, ...(sizes.match(/\d+/g) || ['0']).map(Number));
    const touch = rel.includes('apple-touch');
    // a sized plain icon of 32px or more beats a touch icon; an unsized one counts as 32
    const score = touch ? 40 : Math.min(size || 32, 512) + (size >= 32 ? 100 : 0);
    try { out.push({ href: new URL(href.replace(/&amp;/g, '&'), base).href, score }); } catch {}
  }
  return out.sort((a, b) => b.score - a.score).map(x => x.href);
}

export class Icons {
  // systemDNS: look sites up the normal way, through the hosts file, for a service that must not reach
  // around another program's blocking. A blocked site then shows the plain globe until it is unblocked.
  constructor(dir, { getImpl = get, systemDNS = false } = {}) {
    this.dir = dir; this.inflight = new Map();
    this.download = systemDNS ? (url, o = {}) => getImpl(url, { ...o, lookupImpl: dns.lookup }) : getImpl;
  }

  file(domain) {
    for (const ext of Object.keys(TYPES)) {
      const f = path.join(this.dir, `${domain}.${ext}`);
      if (fs.existsSync(f)) return { file: f, type: TYPES[ext] };
    }
    return null;
  }

  /** A small cached icon as a data: URL, for the phone over the GitHub relay. Null if not cached or too big. */
  dataURI(domain, max = 12000) {
    const hit = this.file(domain);
    if (!hit) return null;
    const buf = fs.readFileSync(hit.file);
    return buf.length <= max ? `data:${hit.type};base64,${buf.toString('base64')}` : null;
  }

  /** Cached icon, fetching it once if needed. Null if the site has none we can read. */
  async get(input) {
    const domain = normalizeDomain(input);
    if (!domain) return null;
    const hit = this.file(domain);
    if (hit) return hit;
    const miss = path.join(this.dir, `${domain}.none`);
    if (fs.existsSync(miss) && Date.now() - fs.statSync(miss).mtimeMs < 3 * 864e5) return null;
    if (!this.inflight.has(domain)) this.inflight.set(domain, this.fetch(domain).finally(() => this.inflight.delete(domain)));
    return this.inflight.get(domain);
  }

  async fetch(domain) {
    fs.mkdirSync(this.dir, { recursive: true });
    const page = (await this.download(`https://${domain}/`, { max: 2e6 })) || (await this.download(`https://www.${domain}/`, { max: 2e6 }));
    const urls = page ? iconLinks(page.buf.toString('utf8', 0, 300000), page.url) : [];
    urls.push(`https://${domain}/favicon.ico`, `https://www.${domain}/favicon.ico`);
    for (const u of [...new Set(urls)].slice(0, 6)) {
      const r = await this.download(u);
      if (!r || r.buf.length < 70) continue;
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
