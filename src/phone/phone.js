// Shomer on the phone: a web app added to the home screen (iPhone and Android). It changes the rules on
// your computer by sending signed requests, over the same Wi-Fi or through your private GitHub repository.
// Loosening a rule needs the same password as on the computer, and the computer enforces the same waits.

import { $, $$, esc, hm, clock, timeOf, when, untilText, daysText, DAYS, lens, toggle, ico, fav, name, setIconSource, barColor, brandColor, learnBrand } from '../shared/ui.js';
import { mark, lockMoment, ANIM_MODES, SOUND_PRESETS, getAnimStyle, setAnimStyle, getSoundStyle, setSoundStyle, click, replayMark } from '../shared/logo.js';
import { seal, signRead } from '../core/remote.js';
import { relayKey, sealJSON, openJSON, GitHub } from '../core/relay.js';
import { validate, classify } from '../core/commands.js';
import { normalizeDomain } from '../core/domains.js';
import { unb64url, b64url } from '../core/crypto.js';

const PAIR_KEY = 'shomer.pair', NAME_KEY = 'shomer.phoneName';
const TABS = [['today', 'Today', 'today'], ['focus', 'Focus', 'focus'], ['limits', 'Limits', 'limits'], ['insights', 'Insights', 'insights'], ['settings', 'Settings', 'settings']];
const LEVEL = { off: 'Off', firm: 'Firm', locked: 'Locked' };
const S = { tab: 'today', fm: 25, sent: [], open: null, day: 6 };
let link = null, D = null, prev = null, err = null;
const pv = $('#pv');
const phoneName = () => localStorage.getItem(NAME_KEY) || (/iPhone/.test(navigator.userAgent) ? 'iPhone' : /iPad/.test(navigator.userAgent) ? 'iPad' : /Android/.test(navigator.userAgent) ? 'Android phone' : 'Phone');

// ---------- feedback
function toast(msg) { const t = $('#toast'); t.textContent = msg; t.classList.add('on'); clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove('on'), 3400); }
let sheetCancel = null;
function sheet(html, onCancel) { sheetCancel = onCancel || null; $('#psh').innerHTML = html; $('#pscrim').classList.add('on'); }
function close(silent) { $('#pscrim').classList.remove('on'); const c = sheetCancel; sheetCancel = null; if (!silent && c) c(); }
$('#pscrim').addEventListener('pointerdown', e => { if (e.target.id === 'pscrim') close(); });
const shake = el => el.animate([{ transform: 'none' }, { transform: 'translateX(-8px)' }, { transform: 'translateX(8px)' }, { transform: 'none' }], { duration: 300 });
const vibrate = ms => { try { navigator.vibrate?.(ms); } catch {} };

// ---------- the two ways to reach the computer
class Link {
  constructor(p) {
    this.p = p; this.k = p.k;
    // a page served over https cannot call plain http on the home network, so Wi-Fi only works from the Wi-Fi page itself
    this.lan = p.l && (location.origin === p.l || location.protocol === 'http:') ? p.l : null;
    this.gh = p.g ? new GitHub({ repo: p.g.r, token: p.g.t }) : null;
    this.etag = null; this.snap = null; this.via = null; this.at = 0;
  }
  async key() { return (this.rk ||= await relayKey(this.k)); }
  async state() {
    if (this.lan) {
      try {
        const { ts, sig } = await signRead(this.k, '/api/remote/state');
        const r = await fetch(`${this.lan}/api/remote/state?ts=${ts}&sig=${encodeURIComponent(sig)}`, { cache: 'no-store', signal: AbortSignal.timeout(4000) });
        if (r.status === 401) throw Object.assign(new Error('This phone is no longer paired. Pair it again from the computer.'), { fatal: true });
        if (r.ok) {
          this.via = 'wifi'; this.at = Date.now(); this.snap = await r.json();
          const sigs = this.snap.iconSigs || {}, lan = this.lan;
          setIconSource(d => sigs[d] ? `${lan}/api/icon?d=${encodeURIComponent(d)}&s=${encodeURIComponent(sigs[d])}` : `https://${d}/favicon.ico`);
          return this.snap;
        }
        if (r.status === 403 && !this.gh) throw new Error('Wi-Fi access is off on the computer.');
      } catch (e) { if (e.fatal || !this.gh) throw e.name === 'TimeoutError' || e instanceof TypeError ? new Error(`Can't reach ${this.p.n}. Is the phone on the same Wi-Fi?`) : e; }
    }
    if (this.gh) {
      if (!globalThis.crypto?.subtle) throw new Error('Open Shomer from the link on GitHub Pages to connect away from home.');
      const f = await this.gh.read('state.json', this.etag, 'state');
      if (f === null) throw new Error(`Waiting for ${this.p.n} to publish its first update.`);
      if (!f.unchanged) {
        this.etag = f.etag; this.snap = await openJSON(await this.key(), f.text);
        const icons = this.snap.icons || {};
        setIconSource(d => icons[d] || `https://${d}/favicon.ico`);
      }
      this.via = 'github'; this.at = Date.now();
      return this.snap;
    }
    throw new Error('No way to reach the computer.');
  }
  async command(cmd, password, secret) {
    const env = await seal(this.k, { cmd, from: phoneName(), password, secret });
    if (this.lan && this.via !== 'github') {
      try {
        const r = await fetch(`${this.lan}/api/remote/command`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(env), signal: AbortSignal.timeout(30000) });
        if (r.ok) return r.json();
      } catch (e) { if (!this.gh) return { status: 'error', error: `Can't reach ${this.p.n}.` }; }
    }
    if (this.gh) {
      await this.gh.write(`inbox/${env.id}.json`, await sealJSON(await this.key(), env), null, 'shomer: phone');
      this.etag = null;
      return { status: 'sent', id: env.id };
    }
    return { status: 'error', error: 'No way to reach the computer.' };
  }
}

class DemoLink {
  constructor(api) { this.api = api; this.via = 'demo'; this.p = { n: api.engine.config.deviceName }; }
  async state() { this.at = Date.now(); const s = await this.api.state(); return { ...s, days: s.days.slice(-7), history: Object.fromEntries(Object.entries(s.history).map(([k, v]) => [k, v.slice(-7)])) }; }
  async command(cmd, password) { return this.api.engine.submit(cmd, { from: phoneName(), password }); }
}

// ---------- commands
const cfg = () => D.config, level = () => cfg().commitment.level;
// a computer linked to another program says which settings that program owns (D.managed) and what to show instead
const M = () => D?.managed || null, can = k => !M()?.off?.includes(k);
async function act(cmd, ok) {
  let kind;
  try { kind = classify(cfg(), validate(cfg(), cmd)); } catch (e) { toast(e.message); return; }
  if (kind === 'loosen' && M()?.phone) { toast(M().phone); return; }
  let password = null, secret = null;
  if (kind === 'loosen' && level() !== 'off') {
    const auth = level() === 'firm' ? 'password' : 'guardian';
    secret = { salt: cfg().commitment.salts[auth], iter: cfg().commitment.iter[auth] };
    password = await askPassword(cmd, auth);
    if (!password) return;
  }
  const busy = toastBusy();
  let r;
  try { r = await link.command(cmd, password, secret); } catch (e) { r = { status: 'error', error: e.message }; }
  busy();
  report(r, ok, cmd);
  refresh();
}
function toastBusy() { const t = setTimeout(() => toast('Sending…'), 700); return () => clearTimeout(t); }
function report(r, ok, cmd) {
  if (!r) return;
  if (r.status === 'applied') { vibrate(10); toast(ok || r.summary); }
  else if (r.status === 'pending') toast(`${r.summary}: waits until ${untilText(r.applyAt)}`);
  else if (r.status === 'wrong_password') { vibrate([30, 40, 30]); toast('Wrong password.'); }
  else if (r.status === 'locked_out') toast(`Too many tries. Wait until ${timeOf(r.until)}.`);
  else if (r.status === 'needs_auth') toast('That needs the password.');
  else if (r.status === 'sent') { S.sent.push({ id: r.id, ok, at: Date.now(), what: cmd ? describeShort(cmd) : '' }); toast('Sent. Your computer picks it up within a minute.'); }
  else toast(r.error || 'That did not work.');
}
const describeShort = c => ({ 'focus.start': `Focus for ${hm(c.minutes)}`, 'focus.end': 'End Focus early', 'limit.update': c.minutes ? `${cfg().limits.find(l => l.id === c.id)?.name || 'Limit'}: ${hm(c.minutes)} a day` : 'Change a limit', 'adult.set': c.on ? 'Turn on the adult filter' : 'Turn off the adult filter', 'limit.add': 'Add a limit', 'limit.extend': `Add ${c.minutes} min`, 'pending.cancel': 'Cancel a waiting change', 'block.add': `Block ${c.domain}` }[c.type] || 'Change');
function askPassword(cmd, auth) {
  return new Promise(resolve => {
    const g = auth === 'guardian';
    sheet(`<h2>${g ? "Guardian's password" : 'Your password'}</h2><p class="lead">${esc(describeShort(cmd))}. ${g ? 'Hand the phone to your guardian. ' : ''}${level() === 'locked' ? 'It then waits 24 hours' : 'It then waits 15 minutes'}, and you can cancel it until then.</p>
      <div class="input"><input id="ppw" type="password" autocomplete="off" spellcheck="false"></div>
      <div class="pbtns"><button class="btn sec" id="pcx">Cancel</button><button class="btn pri" id="pok">Continue</button></div>`, () => resolve(null));
    setTimeout(() => $('#ppw')?.focus(), 350);
    const go = () => { const v = $('#ppw').value; if (!v) return shake($('#psh')); close(true); resolve(v); };
    $('#pcx').onclick = () => close(); $('#pok').onclick = go; $('#ppw').onkeydown = e => { if (e.key === 'Enter') go(); };
  });
}

// ---------- screens
const lims = () => D.state.limits;
const sync = () => {
  const age = Date.now() - (link.at || 0), snapAge = D ? Date.now() - D.now : 0;
  const how = link.via === 'wifi' ? 'Wi-Fi' : link.via === 'github' ? 'GitHub' : 'demo';
  const stale = link.via === 'github' && snapAge > 3 * 6e4;
  return `<div class="note"><span class="dot ${err ? 'warn' : stale ? 'idle' : ''}"></span>${err ? esc(err) : `${esc(cfg().deviceName)} · ${how} · ${stale ? 'last update ' + when(D.now) : age < 15e3 ? 'in sync' : 'updated ' + when(link.at)}`}</div>`;
};
const top = () => `<div class="top">${mark(24, { cls: 'ac', animated: true, open: level() === 'off' && !D.state.focus })}<b>Shomer</b><span class="who">${ico('computer', 15)}${esc(cfg().deviceName)}</span></div>`;
const sentBar = () => S.sent.map(s => `<div class="sent"><span class="spin"></span><div style="flex:1"><b>${esc(s.what)}</b><div class="k">Waiting for ${esc(cfg().deviceName)}…</div></div></div>`).join('');
const pendBar = () => D.pending.map(p => `<div class="pend"><div style="flex:1"><b>${esc(p.summary)}</b><div class="k">Waits until ${untilText(p.applyAt)}</div></div><button class="mini" data-cancel="${p.id}">Cancel</button></div>`).join('');
const ring = (pct, sz, w, inner = '') => { const r = sz / 2 - w / 2 - 2, C = 2 * Math.PI * r; return `<svg width="${sz}" height="${sz}" viewBox="0 0 ${sz} ${sz}" style="flex:none"><circle cx="${sz / 2}" cy="${sz / 2}" r="${r}" fill="none" stroke="var(--track)" stroke-width="${w}"/><circle class="pring" cx="${sz / 2}" cy="${sz / 2}" r="${r}" fill="none" stroke="var(--ac)" stroke-width="${w}" stroke-linecap="${pct > 0.01 ? 'round' : 'butt'}" stroke-dasharray="${C}" stroke-dashoffset="${C * (1 - Math.max(0, Math.min(1, pct)))}" data-c="${C}" transform="rotate(-90 ${sz / 2} ${sz / 2})" style="transition:stroke-dashoffset .6s var(--ease)"/>${inner}</svg>`; };
const left = l => l.status === 'focus' ? 'Focus' : l.status === 'quiet' ? 'Quiet hours' : l.status === 'cooldown' ? 'Break' : !l.applies ? 'Not today' : l.status === 'off' ? 'Blocked' : hm(l.leftSec / 60) + ' left';

// a limit on Today: tap it for its sites, sub-limits, pace, last 7 days and quick changes
function limRow(l) {
  const open = S.open === l.id, wk = (D.history[l.id] || []).slice(-7), mx = Math.max(l.minutes, ...wk, 1);
  const subs = (l.sublimits || []).map(s => `<span class="chip ${s.status === 'off' ? 'off' : s.status === 'low' ? 'low' : 'mute'}">${fav(s.domain)}${esc(name(s.domain))} ${hm(Math.min(s.usedSec, s.allowedSec) / 60)}/${hm(s.minutes)}</span>`).join('');
  const pace = l.pacing?.enabled ? `<span class="chip ${l.pacing.zone === 'green' ? 'mute' : 'low'}">${l.pacing.multiplier.toFixed(1)}× pace</span>` : '';
  return `<div class="card glass lcard${open ? ' open' : ''}" data-lim="${esc(l.id)}" role="button" tabindex="0" aria-expanded="${open}"><div class="lrow2">${favs(l.sites)}<div style="flex:1;min-width:0"><div style="display:flex;justify-content:space-between;gap:8px"><b>${esc(l.name)}</b><span class="k">${left(l)}</span></div><div class="bar" style="margin-top:6px"><i style="width:${l.allowedSec ? Math.min(100, Math.round(l.usedSec / l.allowedSec * 100)) : 0}%;background:${barColor(l.status)}"></i></div></div></div>
   ${open ? `<div class="ldet"><div class="k">${hm(Math.min(l.usedSec, l.allowedSec) / 60)} of ${hm(l.allowedSec / 60)} today${l.bonus ? ` · ${l.bonus > 0 ? '+' : ''}${hm(l.bonus)} today only` : ''} · resets ${timeOf(D.state.nextReset)}</div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:10px">${subs || l.sites.map(d => `<span class="chip mute">${fav(d)}${esc(name(d))}</span>`).join('')}${pace}</div>
    <div class="k" style="margin-top:12px">Last 7 days</div><div class="mini7">${wk.map((m, i) => `<div><i class="${i === 6 ? 't' : m > l.minutes ? 'o' : ''}" style="height:${Math.max(3, m / mx * 54)}px"></i><span>${hm(m)}</span><em>${DAYS[new Date(D.now - (6 - i) * 864e5).getDay()][0]}</em></div>`).join('')}</div>
    <div style="display:flex;gap:8px;margin-top:12px"><button class="btn sec" style="flex:1" data-pd="${esc(l.id)}" data-d="-15" ${l.minutes <= 15 ? 'disabled' : ''}>15 min less a day</button><button class="btn sec" style="flex:1" data-more="${esc(l.id)}">+15 min today</button></div></div>` : ''}</div>`;
}
const favs = ds => fav(ds[0]) + (ds.length > 1 ? `<span class="cnt">+${ds.length - 1}</span>` : '');

const P = {};
P.today = () => {
  const ls = lims().filter(l => l.applies), T = ls.reduce((a, l) => a + l.allowedSec, 0) / 60, U = ls.reduce((a, l) => a + Math.min(l.usedSec, l.allowedSec), 0) / 60;
  const f = D.state.focus;
  return `${top()}<h1>Today</h1>${sentBar()}${pendBar()}
   ${f ? `<div class="focusbar" data-go="focus">${ico('focus', 20)}<div style="flex:1"><b>Focus</b><div class="k">Until ${timeOf(f.end)}</div></div><b class="fleft">${clock(f.end - Date.now())}</b></div>` : ''}
   ${lims().length ? `<div class="card glass" style="display:flex;gap:16px;align-items:center;margin-bottom:12px">${ring(T ? U / T : 0, 100, 12)}<div><div class="k">Used on ${esc(cfg().deviceName)}</div><div class="big">${hm(U)}</div><div class="k">of ${hm(T)} · resets ${timeOf(D.state.nextReset)}</div></div></div>
   ${lims().map(limRow).join('')}`
   : `<div class="card glass" style="text-align:center;padding:30px 16px"><b>No limits yet</b><div class="k" style="margin-top:4px">Add one in Limits.</div></div>`}
   ${f || !can('focus') ? '' : '<button class="btn pri wide" style="margin-top:6px" data-go="focus">Start Focus</button>'}${sync()}`;
};
const resolvePhoneUntil = hhmm => {
  const [hh, mm] = String(hhmm || '21:00').split(':').map(Number);
  const now = Date.now(), d = new Date(now);
  d.setHours(Number.isFinite(hh) ? hh : 21, Number.isFinite(mm) ? mm : 0, 0, 0);
  if (d.getTime() <= now + 60_000) d.setDate(d.getDate() + 1);
  return d.getTime();
};
P.focus = () => {
  const f = D.state.focus;
  if (f) {
    const lft = f.end - Date.now(), pct = lft / (f.minutes * 6e4);
    return `${top()}<h1>Focus</h1><div class="card glass" style="display:flex;flex-direction:column;align-items:center;gap:14px;padding:26px 18px">${ring(pct, 220, 16, `<text class="fleft" x="110" y="112" text-anchor="middle" style="font-size:40px;font-weight:700;fill:var(--ink)">${clock(lft)}</text><text x="110" y="138" text-anchor="middle" style="font-size:13px;fill:var(--ink3)">until ${timeOf(f.end)}</text>`)}
     <span class="k">${lims().length} limits blocked on ${esc(cfg().deviceName)}${f.from ? ' · started on ' + esc(f.from) : ''}</span></div>
     <button class="btn sec wide" style="margin-top:12px" id="pend">${level() === 'off' ? 'End Focus' : 'End early'}</button>${sentBar()}${sync()}`;
  }
  const fMode = S.fmode || 'dur';
  const fTime = S.ft || '21:00';
  const endMs = fMode === 'until' ? resolvePhoneUntil(fTime) : Date.now() + S.fm * 6e4;
  const durM = Math.max(1, Math.min(1440, Math.round((endMs - Date.now()) / 6e4)));
  return `${top()}<h1>Focus</h1><p class="k" style="font-size:14px;margin:-6px 0 12px">Blocks every limited site on ${esc(cfg().deviceName)} right away.</p>
   <div style="margin-bottom:12px">${seg('pfmode', [['dur', 'Duration'], ['until', 'Until time']], fMode, 'Focus mode')}</div>
   ${fMode === 'dur' ? `<div class="durs">${[[25, '25 min'], [60, '1 hour'], [120, '2 hours'], [240, '4 hours']].map(([v, t]) => `<button data-pm="${v}" aria-pressed="${v === S.fm}">${t}</button>`).join('')}</div>
   <div class="card glass" style="margin-top:10px;display:flex;justify-content:space-between;align-items:center;gap:10px"><span class="k">Custom minutes</span><input id="pfcust" type="number" inputmode="decimal" min="0.05" max="1440" step="any" value="${S.fm}" style="width:90px;text-align:right;font-size:17px;font-weight:700;background:var(--track);border:0;border-radius:10px;padding:6px 10px"></div>`
   : `<div class="card glass" style="display:flex;justify-content:space-between;align-items:center;gap:10px"><span class="k">Focus until</span><input id="pftime" type="time" value="${esc(fTime)}" style="font-size:17px;font-weight:700;background:var(--track);border:0;border-radius:10px;padding:6px 10px"></div>`}
   <div class="card glass" style="margin-top:10px;display:flex;justify-content:space-between;align-items:center"><span class="k">Ends</span><b>${untilText(endMs)} · ${hm(durM)}</b></div>
   <button class="btn pri wide" style="margin-top:12px" id="pstart">Start Focus</button>
   <p class="k" style="margin:10px 4px 0">${level() === 'off' ? 'You can end it any time.' : level() === 'firm' ? 'Ending early needs your password.' : 'Ending early needs your guardian.'}</p>${sentBar()}${sync()}`;
};
P.limits = () => `${top()}<h1>Limits</h1>${sentBar()}${pendBar()}
  <div class="rows glass" style="margin-bottom:12px">${lims().map(l => `<div class="row">${fav(l.sites[0])}<div class="t"><b>${esc(l.name)}</b><span>${daysText(l.days)}</span></div><div class="step"><button data-pd="${l.id}" data-d="-15" aria-label="15 minutes less" ${l.minutes <= 15 ? 'disabled' : ''}>−</button><span>${hm(l.minutes)}</span><button data-pd="${l.id}" data-d="15" aria-label="15 minutes more">+</button></div></div>`).join('') || '<div class="row"><span class="k">None yet.</span></div>'}</div>
  <div style="display:flex;gap:8px"><button class="btn sec wide" id="padd">+ Limit</button><button class="btn sec wide" id="pblock">Block a site</button></div>
  <p class="k" style="margin:10px 4px 0">${M()?.phoneNote ? esc(M().phoneNote) : `Less time applies now. More time ${level() === 'off' ? 'applies now too' : level() === 'firm' ? 'needs your password and waits 15 minutes' : 'needs your guardian and waits 24 hours'}.`}</p>${sync()}`;
P.insights = () => {
  const L = cfg().limits, SH = D.siteHistory;
  const SR = SH ? [...new Set(L.flatMap(l => l.sites))].map(x => ({ id: x, name: name(x), site: x, color: brandColor(x), h: (SH[x] || []).slice(-7) }))
    : L.map(l => ({ id: l.id, name: l.name, site: l.sites[0], color: brandColor(l.sites[0]), h: (D.history[l.id] || []).slice(-7) }));
  SR.forEach(x => learnBrand(x.site, render));
  const T = L.reduce((a, l) => a + l.minutes, 0), H = D.history;
  const tot = [...Array(7)].map((_, i) => SR.reduce((a, x) => a + (x.h[i] || 0), 0)), avg = tot.reduce((a, b) => a + b, 0) / 7, mx = Math.max(T, ...tot, 1);
  const under = [...Array(7)].filter((_, i) => L.every(l => ((H[l.id] || []).slice(-7)[i] || 0) <= l.minutes)).length;
  const sel = S.day, dayName = new Date(D.now - (6 - sel) * 864e5).toLocaleDateString([], { weekday: 'long', month: 'short', day: 'numeric' });
  return `${top()}<h1>Insights</h1><div class="grid" style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:12px"><div class="card glass"><div class="k">Daily average</div><div class="big" style="font-size:22px">${hm(avg)}</div></div><div class="card glass"><div class="k">Within limits</div><div class="big" style="font-size:22px">${under} of 7 days</div></div></div>
   <div class="card glass" style="margin-bottom:12px"><b>Last 7 days</b><span class="k" style="float:right">Tap a day</span>
    <div class="wk stack">${tot.map((v, i) => `<button type="button" data-day="${i}" aria-pressed="${i === sel}" aria-label="${DAYS[new Date(D.now - (6 - i) * 864e5).getDay()]}: ${hm(v)}"><span class="col" style="height:${v / mx * 120}px">${SR.map(x => x.h[i] ? `<i style="flex:${x.h[i]};background:${x.color}"></i>` : '').join('')}</span><span class="k" style="font-size:11px">${DAYS[new Date(D.now - (6 - i) * 864e5).getDay()][0]}</span></button>`).join('')}</div>
    <div class="daydet"><div style="display:flex;justify-content:space-between"><b>${esc(dayName)}</b><b>${hm(tot[sel])}</b></div>${SR.filter(x => x.h[sel]).map(x => `<div class="drow"><i style="background:${x.color}"></i>${fav(x.site)}<span style="flex:1">${esc(x.name)}</span><span>${hm(x.h[sel])}</span></div>`).join('') || '<div class="k" style="margin-top:6px">Nothing that day.</div>'}</div></div>
   <div class="k" style="margin:0 4px 6px">Where the time goes</div>
   <div class="rows glass">${SR.map(x => ({ x, a: x.h.reduce((p, q) => p + q, 0) / 7 })).sort((a, b) => b.a - a.a).map(({ x, a }, _, all) => `<div class="row">${fav(x.site)}<div class="t"><b>${esc(x.name)}</b><div class="bar" style="margin-top:6px"><i style="width:${all[0].a ? Math.round(a / all[0].a * 100) : 0}%;background:${x.color}"></i></div></div><span class="k">${hm(a)} a day</span></div>`).join('')}</div>${sync()}`;
};
P.settings = () => {
  const anim = getAnimStyle(), snd = getSoundStyle();
  return `${top()}<h1>Settings</h1>
  <div class="card glass" style="display:flex;align-items:center;gap:14px;margin-bottom:12px">${mark(40, { cls: 'ac', animated: true, open: level() === 'off' })}<div><b>${M() ? esc(M().title) : `${LEVEL[level()]} commitment`}</b><div class="k">${M() ? esc(M().detail) : `${level() === 'off' ? 'Changes apply right away' : level() === 'firm' ? 'Loosening needs your password, then waits 15 minutes' : "Loosening needs your guardian's password, then waits 24 hours"}. Set on the computer.`}</div></div></div>
  <div class="rows glass" style="margin-bottom:12px">
   <div class="row"><div class="t"><b>Adult filter</b><span>On ${esc(cfg().deviceName)}</span></div>${can('adult') ? toggle('padult', cfg().adult.on, 'Adult filter') : `<span class="k">${cfg().adult.on ? 'Always on' : 'Off'}</span>`}</div>
   <div class="row"><div class="t"><b>Lock animation</b><span>Shackle open and close style</span></div><select class="plain" id="panim">${Object.entries(ANIM_MODES).map(([k, v]) => `<option value="${k}" ${k === anim ? 'selected' : ''}>${esc(v.label)}</option>`).join('')}</select></div>
   <div class="row"><div class="t"><b>Lock sound</b><span>Mechanical click preset</span></div><select class="plain" id="psnd">${Object.entries(SOUND_PRESETS).map(([k, v]) => `<option value="${k}" ${k === snd ? 'selected' : ''}>${esc(v.label)}</option>`).join('')}</select></div>
   <div class="row"><div class="t"><b>This phone's name</b><span>What the computer shows</span></div><div class="input" style="width:150px;min-height:36px"><input id="pname" value="${esc(phoneName())}" maxlength="40" style="font-size:15px"></div></div>
   <div class="row"><div class="t"><b>Connected through</b><span>${link.via === 'demo' ? 'Demo' : [link.lan && 'Same Wi-Fi', link.gh && 'GitHub'].filter(Boolean).join(' and ')}</span></div></div>
  </div>
  ${link.via === 'demo' ? '<a class="btn sec wide" href="./">Leave the demo</a>' : '<button class="btn danger wide" id="unpair">Unpair this phone</button>'}
  <p class="k" style="margin:12px 4px 0">Shomer on the phone is a web app on your home screen, the same on iPhone and Android. Free and open source.</p>${sync()}`;
};

// ---------- render
function render() {
  if (!D) return;
  pv.innerHTML = P[S.tab]();
  $$('[data-go]', pv).forEach(b => b.onclick = () => go(b.dataset.go));
  $$('[data-pm]', pv).forEach(b => b.onclick = () => { S.fm = +b.dataset.pm; render(); });
  $$('[data-cancel]', pv).forEach(b => b.onclick = () => act({ type: 'pending.cancel', id: b.dataset.cancel }, 'Cancelled'));
  $$('[data-lim]', pv).forEach(c => c.onclick = e => { if (e.target.closest('button')) return; S.open = S.open === c.dataset.lim ? null : c.dataset.lim; vibrate(5); render(); });
  $$('[data-day]', pv).forEach(b => b.onclick = () => { S.day = +b.dataset.day; vibrate(5); render(); });
  $$('[data-more]', pv).forEach(b => b.onclick = () => act({ type: 'limit.extend', id: b.dataset.more, minutes: 15 }, '15 more minutes today'));
  $$('[data-pd]', pv).forEach(b => b.onclick = () => { const l = cfg().limits.find(x => x.id === b.dataset.pd); act({ type: 'limit.update', id: l.id, minutes: Math.max(15, l.minutes + +b.dataset.d) }, `${l.name}: ${hm(Math.max(15, l.minutes + +b.dataset.d))} a day`); });
  const on = (id, f) => { const el = $('#' + id, pv); if (el) el.onclick = f; };
  const pfmode = $('#pfmode', pv); if (pfmode) { lens(pfmode, $('[aria-pressed=true]', pfmode), 3); $$('button', pfmode).forEach(b => b.onclick = () => { S.fmode = b.dataset.v; render(); }); }
  const pfc = $('#pfcust', pv); if (pfc) pfc.onchange = () => { const v = Number(pfc.value); if (Number.isFinite(v) && v >= 0.05 && v <= 1440) { S.fm = Math.round(v * 100) / 100; render(); } };
  const pft = $('#pftime', pv); if (pft) pft.onchange = () => { if (pft.value) { S.ft = pft.value; render(); } };
  on('pstart', () => {
    if ((S.fmode || 'dur') === 'until') {
      const u = resolvePhoneUntil(S.ft || '21:00');
      const m = Math.max(0.05, Math.min(1440, Math.round(((u - Date.now()) / 6e4) * 100) / 100));
      act({ type: 'focus.start', minutes: m, until: u }, 'Focus started');
    } else {
      act({ type: 'focus.start', minutes: Math.max(0.05, Math.min(1440, S.fm)) }, 'Focus started');
    }
  });
  on('pend', () => act({ type: 'focus.end' }, 'Focus ended'));
  on('padd', addLimit);
  on('pblock', blockSite);
  on('unpair', () => { if (!confirm(`Unpair from ${cfg().deviceName}? Pair again by scanning the code on the computer.`)) return; localStorage.removeItem(PAIR_KEY); location.replace('./'); });
  const pa = $('#padult', pv); if (pa) pa.onclick = () => { const v = pa.getAttribute('aria-checked') !== 'true'; pa.setAttribute('aria-checked', v); act({ type: 'adult.set', on: v }, v ? 'Adult filter on' : 'Adult filter off'); };
  const pm = $('.mk', pv); if (pm) { pm.style.cursor = 'pointer'; pm.onclick = () => replayMark(pm, { openFirst: true }); }
  const pan = $('#panim', pv); if (pan) pan.onchange = () => { setAnimStyle(pan.value); if (pm) replayMark(pm, { openFirst: true, style: pan.value }); toast('Animation updated'); };
  const pss = $('#psnd', pv); if (pss) pss.onchange = () => { setSoundStyle(pss.value); click(pss.value); toast('Sound updated'); };
  const pn = $('#pname', pv); if (pn) pn.onchange = () => { localStorage.setItem(NAME_KEY, pn.value.trim().slice(0, 40) || phoneName()); toast('Saved'); };
}
function go(t) { S.tab = t; paintTabs(); render(); pv.scrollTop = 0; }
function paintTabs() {
  const t = $('#tabs'); t.hidden = false;
  if (!$('button', t)) { t.innerHTML = '<span class="lens"></span>' + TABS.filter(([k]) => k !== 'focus' || can('focus')).map(([k, n, i]) => `<button data-t="${k}">${ico(i, 22)}${n}</button>`).join(''); $$('button', t).forEach(x => x.onclick = () => { vibrate(5); go(x.dataset.t); }); }
  $$('button', t).forEach(x => x.dataset.t === S.tab ? x.setAttribute('aria-current', 'page') : x.removeAttribute('aria-current'));
  requestAnimationFrame(() => lens(t, $('[aria-current]', t), 4));
}
function addLimit() {
  let am = 30;
  sheet(`<h2>Add a limit</h2><div class="input"><input id="pdom" placeholder="Website, like hulu.com" autocomplete="off" autocapitalize="off" spellcheck="false" inputmode="url"></div><div class="durs" style="margin-top:12px">${[[15, '15 min'], [30, '30 min'], [60, '1 hour'], [120, '2 hours']].map(([v, t]) => `<button data-am="${v}" aria-pressed="${v === am}">${t}</button>`).join('')}</div><div class="pbtns"><button class="btn sec" id="pcx">Cancel</button><button class="btn pri" id="pok">Add</button></div>`);
  $$('[data-am]', $('#psh')).forEach(b => b.onclick = () => { am = +b.dataset.am; $$('[data-am]', $('#psh')).forEach(x => x.setAttribute('aria-pressed', x === b)); });
  $('#pcx').onclick = () => close();
  $('#pok').onclick = () => { const d = normalizeDomain($('#pdom').value); if (!d) return shake($('#psh')); close(true); act({ type: 'limit.add', sites: [d], minutes: am }, `${name(d)}: ${hm(am)} a day`); };
}
function blockSite() {
  sheet(`<h2>Block a site</h2><p class="lead">It won't open in any browser on ${esc(cfg().deviceName)}.</p><div class="input"><input id="pdom" placeholder="example.com" autocomplete="off" autocapitalize="off" spellcheck="false" inputmode="url"></div><div class="pbtns"><button class="btn sec" id="pcx">Cancel</button><button class="btn pri" id="pok">Block</button></div>`);
  $('#pcx').onclick = () => close();
  $('#pok').onclick = () => { const d = normalizeDomain($('#pdom').value); if (!d) return shake($('#psh')); close(true); act({ type: 'block.add', domain: d }, `${d} blocked`); };
}

// ---------- updates
async function refresh() {
  try { D = await link.state(); err = null; }
  catch (e) { err = e.message; if (e.fatal) { localStorage.removeItem(PAIR_KEY); } if (!D) return hello(e.message); }
  // results of requests sent through GitHub
  for (const r of D.results || []) { const i = S.sent.findIndex(s => s.id === r.id); if (i >= 0) { const s = S.sent.splice(i, 1)[0]; report(r, s.ok); } }
  S.sent = S.sent.filter(s => Date.now() - s.at < 15 * 6e4);
  const was = prev;
  prev = { level: level(), focus: !!D.state.focus };
  if (was) {
    const rank = { off: 0, firm: 1, locked: 2 };
    if (rank[prev.level] > rank[was.level]) lockMoment(true, `${LEVEL[prev.level]} commitment`, '', { size: 110 });
    else if (rank[prev.level] < rank[was.level]) lockMoment(false, prev.level === 'off' ? 'Commitment off' : `${LEVEL[prev.level]} commitment`, '', { size: 110 });
    else if (prev.focus && !was.focus) lockMoment(true, 'Focus', `Until ${timeOf(D.state.focus.end)}`, { size: 110 });
    else if (!prev.focus && was.focus) lockMoment(false, 'Focus is over', '', { size: 110 });
  }
  if ($('#pscrim').classList.contains('on')) return; // don't redraw under an open sheet
  paintTabs(); render();
}
setInterval(() => { if (document.visibilityState === 'visible' && link) refresh(); }, 4000);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && link) refresh(); });
setInterval(() => {
  const f = D?.state.focus; if (!f) return;
  $$('.fleft').forEach(e => { e.textContent = clock(f.end - Date.now()); });
  const r = $('.pring'); if (r && S.tab === 'focus') r.setAttribute('stroke-dashoffset', r.dataset.c * (1 - (f.end - Date.now()) / (f.minutes * 6e4)));
}, 1000);

function hello(msg) {
  $('#tabs').hidden = true; pv.classList.add('solo');
  pv.innerHTML = `<div class="hello">${mark(92, { cls: 'ac', animated: true, open: true })}<h1>Shomer</h1><p>${esc(msg || 'Time limits and blocking for your computer, from your phone.')}</p>
   ${msg ? '<button class="btn pri wide" id="retry" style="max-width:320px">Try again</button>' : `<div class="card glass" style="text-align:left;max-width:340px"><b>Pair with your computer</b><ol style="margin:8px 0 0;padding-left:18px;color:var(--ink2);line-height:1.7"><li>On the computer, open Shomer › Phone.</li><li>Tap “Show pairing code”.</li><li>Scan it with this phone’s camera.</li></ol></div><a class="btn sec wide" style="max-width:340px;margin-top:12px" href="?demo">See the demo</a>`}</div>`;
  const r = $('#retry'); if (r) r.onclick = () => location.reload();
}

// ---------- boot
(async () => {
  if ('serviceWorker' in navigator && location.protocol === 'https:') navigator.serviceWorker.register('sw.js').catch(() => {});
  const m = /#p=([A-Za-z0-9_-]+)/.exec(location.hash);
  let fresh = false;
  if (m) {
    try {
      const p = JSON.parse(new TextDecoder().decode(unb64url(m[1])));
      if (!p.k) throw new Error();
      const before = localStorage.getItem(PAIR_KEY);
      fresh = !before || JSON.parse(before).k !== p.k;
      localStorage.setItem(PAIR_KEY, JSON.stringify(p));
    } catch { return hello('That pairing code did not work. Show a new one on the computer.'); }
  }
  if (new URLSearchParams(location.search).has('demo')) {
    const { demoApi } = await import('../shared/demo.js');
    link = new DemoLink(demoApi());
  } else {
    const saved = localStorage.getItem(PAIR_KEY);
    if (!saved) return hello();
    link = new Link(JSON.parse(saved));
    // the address keeps the pairing, so a copy added to the home screen (which has its own storage) opens already paired
    history.replaceState(null, '', location.pathname + location.search + '#p=' + b64url(new TextEncoder().encode(saved)));
  }
  if (fresh) {
    pv.classList.add('solo'); pv.innerHTML = '';
    const r = await link.command({ type: 'hello' }).catch(e => ({ status: 'error', error: e.message }));
    if (r.status === 'error') { localStorage.removeItem(PAIR_KEY); return hello(r.error); }
    await lockMoment(true, 'Paired', `with ${link.p.n}`, { size: 110, hold: 700 });
    pv.classList.remove('solo');
  }
  await refresh();
})();
