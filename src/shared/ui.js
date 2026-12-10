// Small pieces shared by the desktop app and the phone app: formatting, springs, the sliding lens,
// icons and favicons. No framework: the screens are plain HTML strings re-rendered on change.

import { siteName } from '../core/domains.js';

export const $ = (s, r = document) => r.querySelector(s);
export const $$ = (s, r = document) => [...r.querySelectorAll(s)];
export const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export const name = d => siteName(d);

/** 95 -> "1h 35m" */
export const hm = m => { m = Math.max(0, Math.round(m)); const h = Math.floor(m / 60), r = m % 60; return h ? (r ? `${h}h ${r}m` : `${h}h`) : `${r}m`; };
/** seconds left -> "12:04" or "1:02:09" */
export const clock = ms => { const t = Math.max(0, Math.ceil(ms / 1000)), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), x = t % 60; return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(x).padStart(2, '0'); };
export const timeOf = t => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
export const when = (t, now = Date.now()) => {
  const d = now - t;
  if (d < 60e3) return 'Just now';
  if (d < 3600e3) return `${Math.floor(d / 60e3)} min ago`;
  const a = new Date(t), b = new Date(now);
  if (a.toDateString() === b.toDateString()) return timeOf(t);
  const y = new Date(now - 864e5);
  if (a.toDateString() === y.toDateString()) return 'Yesterday';
  return a.toLocaleDateString([], { month: 'short', day: 'numeric' });
};
/** "until 4:00 AM", "until tomorrow 4:00 AM" */
export const untilText = (t, now = Date.now()) => {
  const a = new Date(t), b = new Date(now);
  return a.toDateString() === b.toDateString() ? timeOf(t) : `${a.toLocaleDateString([], { weekday: 'short' })} ${timeOf(t)}`;
};
export const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
export const daysText = ds => {
  const s = [...ds].sort().join('');
  if (s === '0123456') return 'Every day';
  if (s === '12345') return 'Weekdays';
  if (s === '06') return 'Weekends';
  return [1, 2, 3, 4, 5, 6, 0].filter(d => ds.includes(d)).map(d => DAYS[d]).join(', ');
};
export const hmText = s => { const [h, m] = String(s).split(':').map(Number); const d = new Date(2000, 0, 1, h, m); return timeOf(d); };

// ---------- springs: physical motion for the sliding selection lens
export class Spring {
  constructor(x, paint, k = 260, d = 31) { Object.assign(this, { x, t: x, v: 0, k, d, paint, raf: 0, last: 0 }); paint(x, 0); }
  to(t) { this.t = t; if (!this.raf) { this.last = performance.now(); this.raf = requestAnimationFrame(n => this.step(n)); } }
  step(now) {
    const dt = Math.min(0.032, (now - this.last) / 1000); this.last = now;
    for (let i = 0; i < 4; i++) { const a = -this.k * (this.x - this.t) - this.d * this.v; this.v += a * dt / 4; this.x += this.v * dt / 4; }
    this.paint(this.x, this.v);
    if (Math.abs(this.v) < 3 && Math.abs(this.x - this.t) < 0.3) { this.x = this.t; this.v = 0; this.paint(this.x, 0); this.raf = 0; return; }
    this.raf = requestAnimationFrame(n => this.step(n));
  }
}
const stretch = v => Math.min(0.05, Math.abs(v) / 9000);
const LENS = new WeakMap();
/** Slide the .lens inside `wrap` under `btn`. */
export function lens(wrap, btn, inset = 3) {
  if (!wrap || !btn) return;
  const l = $('.lens', wrap); if (!l) return;
  let f = LENS.get(wrap);
  if (!f || f.el !== l) {
    let w = btn.offsetWidth;
    const sp = new Spring(btn.offsetLeft - inset, (x, v) => { l.style.width = w + 'px'; l.style.transform = `translateX(${x}px) scale(${1 + stretch(v)},${1 - stretch(v) * 0.45})`; });
    f = b => { w = b.offsetWidth; sp.to(b.offsetLeft - inset); };
    f.el = l; LENS.set(wrap, f);
  }
  f(btn);
}
export const seg = (id, items, cur, label = '') => `<div class="seg" id="${id}" role="group" aria-label="${esc(label)}"><span class="lens"></span>${items.map(([v, t]) => `<button type="button" data-v="${v}" aria-pressed="${String(v) === String(cur)}">${t}</button>`).join('')}</div>`;
export const toggle = (id, on, label, extra = '') => `<button type="button" class="tg" id="${id}" role="switch" aria-checked="${!!on}" aria-label="${esc(label)}" ${extra}><i></i></button>`;

// ---------- light follows the pointer across glass (subtle; no bright spot)
export function glassLight() {
  document.addEventListener('pointermove', e => {
    const el = e.target.closest?.('.lg');
    if (!el) return;
    const r = el.getBoundingClientRect();
    el.style.setProperty('--mx', (e.clientX - r.left) + 'px');
    el.style.setProperty('--my', (e.clientY - r.top) + 'px');
  }, { passive: true });
}

// ---------- icons (24px grid, stroked)
export const ICON = {
  today: '<circle cx="12" cy="12" r="8.5" opacity=".3"/><path d="M12 3.5a8.5 8.5 0 0 1 7.6 12.3"/><circle cx="12" cy="12" r="2.2" fill="currentColor" stroke="none"/>',
  insights: '<path d="M3.5 3.5v14A3 3 0 0 0 6.5 20.5h14"/><path d="M7.5 15l3.5-4 3 2.5 5-6"/>',
  limits: '<path d="M10 2.5h4"/><circle cx="12" cy="14" r="7.5"/><path d="M12 14l2.8-2.8"/><path d="M19 6.5l1.3-1.3"/>',
  blocked: '<circle cx="12" cy="12" r="9"/><path d="M5.6 5.6l12.8 12.8"/>',
  adult: '<path d="M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z"/>',
  devices: '<rect x="1.5" y="5" width="12.5" height="8.5" rx="1.5"/><path d="M.5 17h14.5"/><rect x="17.5" y="7.5" width="5" height="11" rx="1.3"/>',
  settings: '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
  focus: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1.3" fill="currentColor" stroke="none"/>',
  phone: '<rect x="6" y="2" width="12" height="20" rx="3"/><path d="M10.5 18.5h3"/>',
  computer: '<rect x="2.5" y="4" width="19" height="12.5" rx="2"/><path d="M8 20.5h8M12 16.5v4"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  moon: '<path d="M20 14.5A8.5 8.5 0 1 1 9.5 4a7 7 0 0 0 10.5 10.5z"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>',
  check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  copy: '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>',
  wifi: '<path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.5 16a5 5 0 0 1 7 0"/><circle cx="12" cy="19.3" r="1" fill="currentColor" stroke="none"/>',
  cloud: '<path d="M7 18.5h10.5a4 4 0 0 0 .5-7.97A6 6 0 0 0 6.4 9.1 4.75 4.75 0 0 0 7 18.5z"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
};
export const ico = (k, s = 18) => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICON[k] || ''}</svg>`;

// ---------- favicons: the site's real icon, no white tile; a letter while it loads or if it has none.
// On the computer the service fetches and caches them; elsewhere (phone, demo) the site's own /favicon.ico.
// Never a third-party icon service, which would learn which sites you limit.
let iconBase = null;
export function setIconSource(f) { iconBase = f || null; }
export function iconURL(d) {
  if (!d || !/^[a-z0-9.-]+$/.test(d)) return null;
  return iconBase ? iconBase(d) : `https://${d}/favicon.ico`;
}
// Real favicons, fetched live (no icons ship with the app). Until one loads, or if a site has none,
// a quiet globe holds the place.
const GLOBE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.4 2.6 3.6 5.4 3.6 8.5s-1.2 5.9-3.6 8.5c-2.4-2.6-3.6-5.4-3.6-8.5S9.6 6.1 12 3.5z"/></svg>';
// icons already shown once are drawn straight in on the next render, so screens that refresh never flicker
const shown = new Set();
globalThis.__favOk = img => { img.parentNode?.classList.add('ok'); shown.add(img.getAttribute('src')); };
export function fav(d, cls = 'fav') {
  const u = iconURL(d), seen = !!u && shown.has(u);
  return `<span class="${cls}${seen ? ' ok still' : ''}" aria-hidden="true">${GLOBE}${u ? `<img src="${esc(u)}" alt=""${seen ? '' : ' loading="lazy"'} onload="__favOk(this)" onerror="this.remove()">` : ''}</span>`;
}
/** One color rule for limit bars everywhere: blue while there is time, orange when low, grey when closed. */
export const barColor = status => status === 'ok' || status === 'free' ? 'var(--ac)' : status === 'low' ? 'var(--warn)' : 'var(--ink3)';
// ---------- a site's own color, for charts: crisp, airy light pastels (not grey, not neon)
const BRAND = {
  'youtube.com': '#FF8FA3', 'tiktok.com': '#6EDCD9', 'instagram.com': '#C4A5FF', 'reddit.com': '#FFAD7A', 'x.com': '#90B4FA',
  'twitter.com': '#7CC4FA', 'facebook.com': '#7DA8F8', 'netflix.com': '#FA9198', 'hulu.com': '#7BE3B5', 'twitch.tv': '#B5A0FF',
  'pinterest.com': '#F794AD', 'amazon.com': '#FFC278', 'linkedin.com': '#7FB5F0', 'discord.com': '#9BA6FF', 'spotify.com': '#7CE0A6',
  'espn.com': '#FF9898', 'disneyplus.com': '#82AAFF', 'roblox.com': '#FF9AA8', 'chess.com': '#8FE09A', 'snapchat.com': '#FCE47F',
  'whatsapp.com': '#7BE3AC', 'primevideo.com': '#7BC8FA', 'max.com': '#8AAEFF', 'ebay.com': '#FF9E94', 'cnn.com': '#FA959E',
};
const FALLBACK = ['#7DA8F8', '#6EDCD9', '#C4A5FF', '#7BE3B5', '#FFAD7A', '#FF8FA3', '#9BA6FF', '#7CC4FA'];
const learned = (() => { try { return JSON.parse(localStorage.getItem('shomer.brand') || '{}'); } catch { return {}; } })();
const hashOf = d => [...d].reduce((a, c) => (a * 31 + c.charCodeAt(0)) >>> 0, 7);
const pastelize = (r, g, b) => '#' + [r, g, b].map(v => Math.round(v * 0.56 + 255 * 0.44).toString(16).padStart(2, '0')).join('');
/** The color a chart uses for a site. Unknown sites get a steady light pastel fallback until read. */
export function brandColor(d) { return BRAND[d] || learned[d] || FALLBACK[hashOf(d) % FALLBACK.length]; }
/** Read the most common vivid color of a site's icon and lift it into a clean light pastel. */
export function learnBrand(d, done) {
  if (BRAND[d] || learned[d]) return;
  const u = iconURL(d); if (!u || /^https?:\/\//.test(u) && new URL(u, location.href).origin !== location.origin) return;
  const img = new Image();
  img.onload = () => {
    try {
      const c = document.createElement('canvas'); c.width = c.height = 24;
      const x = c.getContext('2d', { willReadFrequently: true }); x.drawImage(img, 0, 0, 24, 24);
      const px = x.getImageData(0, 0, 24, 24).data, bins = new Map();
      for (let i = 0; i < px.length; i += 4) {
        const [r, g, b, a] = [px[i], px[i + 1], px[i + 2], px[i + 3]];
        const mx = Math.max(r, g, b), mn = Math.min(r, g, b);
        if (a < 160 || mx - mn < 60 || mx < 70) continue;   // skip clear, grey, white and near-black
        const k = `${r >> 5},${g >> 5},${b >> 5}`, e = bins.get(k) || { n: 0, r: 0, g: 0, b: 0 };
        e.n++; e.r += r; e.g += g; e.b += b; bins.set(k, e);
      }
      const top = [...bins.values()].sort((a, b) => b.n - a.n)[0];
      if (!top) return;
      const hex = pastelize(top.r / top.n, top.g / top.n, top.b / top.n);
      learned[d] = hex; localStorage.setItem('shomer.brand', JSON.stringify(learned)); done?.();
    } catch {}
  };
  img.src = u;
}
export const favs = ds => fav(ds[0]) + (ds.length > 1 ? `<span class="cnt">+${ds.length - 1}</span>` : '');
