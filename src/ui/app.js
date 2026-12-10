// Shomer desktop app. Every screen is drawn from one snapshot of the service (GET /api/state) and every
// change is a command (POST /api/command). The service decides; this file only shows and asks.

import { $, $$, esc, hm, clock, timeOf, when, untilText, daysText, hmText, DAYS, lens, Spring, seg, toggle, glassLight, ico, fav, favs, setIconSource, name, barColor, brandColor, learnBrand } from '../shared/ui.js';
import { mark, animateMark, lockMoment, click, ANIM_MODES, SOUND_PRESETS, getAnimStyle, setAnimStyle, getSoundStyle, setSoundStyle } from '../shared/logo.js';
import { toSVG } from '../shared/qr.js';
import { normalizeDomain, POPULAR } from '../core/domains.js';
import { PACING_PRESETS } from '../core/model.js';
import { REPO_URL } from '../shared/site.js';
import { connect } from './api.js';

const S = { view: 'today', period: 7, advanced: false, hidden: {} };
const NAV = [['today', 'Today'], ['insights', 'Insights'], ['limits', 'Limits'], ['blocked', 'Blocked sites'], ['adult', 'Adult filter'], ['devices', 'Phone'], ['settings', 'Settings']];
const LEVEL = {
  off: { t: 'Off', d: 'Change anything, anytime.', n: 1, s: 'Not locked' },
  firm: { t: 'Firm', d: 'Loosening a rule needs your password and waits 15 minutes.', n: 2, s: 'Password + 15 min' },
  locked: { t: 'Locked', d: "Loosening needs your guardian's password and waits 24 hours.", n: 3, s: 'Guardian + 24 h' },
};
const PALETTE = ['#3B6CF6', '#8B5CF6', '#14B8A6', '#F59E0B', '#EC6B4D', '#22A06B', '#64748B', '#0EA5E9'];

let api = null, D = null, lastHTML = '', lastView = '', prev = null;
const view = $('#view');

// ---------- data helpers
const cfg = () => D.config;
const lims = () => D.state.limits;
const level = () => cfg().commitment.level;
// A service linked to another program says which settings that program owns (D.managed.off) and what to show instead.
const M = () => D.managed || null;
const can = k => !M()?.off?.includes(k);
const commitTitle = () => M()?.title || (level() === 'off' ? 'Commitment off' : `${LEVEL[level()].t} commitment`);
const colorOf = id => PALETTE[Math.max(0, cfg().limits.findIndex(l => l.id === id)) % PALETTE.length];
const dayStart = () => D.state.nextReset - 864e5;
const hist = id => D.history[id] || new Array(28).fill(0);
// what Insights charts: each site in its own brand color when the service reports per-site time, otherwise each limit
const series = () => D.siteHistory
  ? [...new Set(cfg().limits.flatMap(l => l.sites))].map(x => ({ id: x, name: name(x), site: x, color: brandColor(x), h: D.siteHistory[x] || new Array(28).fill(0) }))
  : cfg().limits.map(l => ({ id: l.id, name: l.name, site: l.sites[0], color: colorOf(l.id), h: hist(l.id) }));
const allowedMin = l => l.allowedSec / 60, usedMin = l => l.usedSec / 60;
const applying = () => lims().filter(l => l.applies);
const blockedVisits = since => D.events.filter(e => e.kind === 'blocked' && e.t >= since);
const REASON = { limit: 'Daily limit', sublimit: 'Site cap', cooldown: 'Session break', focus: 'Focus', quiet: 'Quiet hours', always: 'Always blocked', schedule: 'Scheduled' };

// ---------- feedback
const tip = $('#tip');
const showTip = (html, x, y) => { tip.innerHTML = html; tip.classList.add('on'); tip.style.left = Math.min(innerWidth - tip.offsetWidth - 10, x + 14) + 'px'; tip.style.top = Math.max(8, y - tip.offsetHeight - 12) + 'px'; };
const hideTip = () => tip.classList.remove('on');
function toast(msg) {
  const t = $('#toast'); t.textContent = msg; t.classList.add('on');
  clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove('on'), 3600);
}
let sheetCancel = null;
function openSheet(html, onCancel) {
  sheetCancel = onCancel || null;
  $('#sheet').innerHTML = html; $('#scrim').classList.add('on');
  setTimeout(() => { const f = $('#sheet input:not([type=range]):not([type=time])'); if (f && !matchMedia('(pointer:coarse)').matches) f.focus(); }, 320);
}
function closeSheet(silent = false) {
  $('#scrim').classList.remove('on');
  const c = sheetCancel; sheetCancel = null;
  if (!silent && c) c();
}
$('#scrim').addEventListener('pointerdown', e => { if (e.target.id === 'scrim') closeSheet(); });
document.addEventListener('keydown', e => { if (e.key === 'Escape' && $('#scrim').classList.contains('on')) closeSheet(); });
const shake = el => el.animate([{ transform: 'none' }, { transform: 'translateX(-9px)' }, { transform: 'translateX(8px)' }, { transform: 'translateX(-4px)' }, { transform: 'none' }], { duration: 340 });

// ---------- commands: send, ask for a password when the commitment needs one, report what happened
async function act(cmd, o = {}) {
  let r = await api.command(cmd);
  if (r.status === 'needs_auth') r = await askAuth(cmd, r);
  if (!r) return null;
  if (r.status === 'applied') { if (!o.quiet) toast(o.ok || r.summary); }
  else if (r.status === 'pending') toast(`${r.summary}: waits until ${untilText(r.applyAt)}. You can cancel it on Today.`);
  else if (r.status === 'locked_out') toast(`Too many wrong passwords. Try again at ${timeOf(r.until)}.`);
  else if (r.status === 'error') toast(r.error || 'That did not work.');
  await refresh();
  return r;
}
function askAuth(cmd, r) {
  return new Promise(resolve => {
    const g = r.auth === 'guardian';
    const wait = r.delayMs >= 864e5 ? 'It then waits 24 hours' : r.delayMs ? 'It then waits 15 minutes' : '';
    openSheet(`<h2>${g ? "Your guardian's password" : 'Your password'}</h2>
      <p class="lead">${esc(r.summary)}. ${g ? 'Hand the computer to your guardian to type it. ' : ''}${wait ? wait + ', and you can cancel it until then.' : ''}</p>
      <div class="fld"><label for="pw">${g ? 'Guardian password' : 'Password'}</label><div class="input"><input id="pw" type="password" autocomplete="off" spellcheck="false"></div><div class="err" id="pwe"></div></div>
      <div class="foot"><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="okp">Continue</button></div>`, () => resolve(null));
    const go = async () => {
      const pw = $('#pw').value; if (!pw) return $('#pw').focus();
      $('#okp').disabled = true;
      const x = await api.command(cmd, pw);
      $('#okp').disabled = false;
      if (x.status === 'wrong_password') { shake($('#sheet')); $('#pwe').textContent = 'Wrong password.'; $('#pw').select(); return; }
      if (x.status === 'locked_out') { $('#pwe').textContent = `Too many tries. Wait until ${timeOf(x.until)}.`; return; }
      closeSheet(true); resolve(x);
    };
    $('#cx').onclick = () => closeSheet(); $('#okp').onclick = go;
    $('#pw').onkeydown = e => { if (e.key === 'Enter') go(); };
  });
}

// ---------- shell
function renderShell() {
  $('#brand').innerHTML = `${mark(34, { cls: 'ac', animated: true })}<span style="color:var(--ac);font-size:20px;font-weight:750">Shomer</span>`;
  const mk = $('#brand svg');
  if (mk) {
    mk.style.cursor = 'pointer';
    mk.onclick = async () => {
      await animateMark(mk, false, { sound: true });
      await new Promise(r => setTimeout(r, 140));
      await animateMark(mk, true, { sound: true });
    };
  }
  const n = $('#nav');
  n.innerHTML = '<span class="lens"></span>' + NAV.map(([k, t]) => `<button type="button" data-v="${k}">${ico(k === 'devices' ? 'phone' : k)}<span class="lbl">${t}</span><span class="n" data-n="${k}"></span></button>`).join('');
  const l = $('.lens', n);
  const sp = new Spring(0, (y, v) => { l.style.transform = `translateY(${y}px) scale(${1 - Math.min(0.015, Math.abs(v) / 30000)},${1 + Math.min(0.05, Math.abs(v) / 9000)})`; }, 230, 29);
  const cur = () => $(`[data-v="${S.view}"]`, n);
  renderShell.place = () => { const b = cur(); if (b) sp.to(b.offsetTop); };
  $$('button', n).forEach(b => { b.onclick = () => go(b.dataset.v); b.onpointerenter = () => sp.to(b.offsetTop); });
  n.onpointerleave = () => renderShell.place();
  addEventListener('resize', () => renderShell.place());
  $('#cstatus').onclick = () => go('settings');
}
function paintShell() {
  $$('#nav button').forEach(b => b.dataset.v === S.view ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'));
  renderShell.place();
  $('[data-n=limits]').textContent = cfg().limits.length || '';
  $('[data-n=blocked]').textContent = cfg().blocked.filter(b => b.on).length || '';
  $('[data-n=devices]').textContent = cfg().phones.length || '';
  const shut = level() !== 'off' || !!D.state.focus;
  const st = $('#cstatus');
  if (!$('.mk', st)) st.innerHTML = mark(34, { open: !shut, animated: true, cls: 'ac' }) + '<div><b></b><span></span></div>';
  $('b', st).textContent = D.state.focus ? 'Focus on' : commitTitle();
  $('span', st).textContent = D.state.focus ? 'Until ' + timeOf(D.state.focus.end) : M()?.short || LEVEL[level()].s;
  const svg = $('.mk', st);
  if (svg.classList.contains('open') === shut) animateMark(svg, shut, { sound: false });
}
function go(v) { S.view = v; render(true); view.scrollTop = 0; }

// ---------- views
const V = {};
const head = (small, title, right = '') => `<div class="head"><div><small>${small}</small><h1>${title}</h1></div>${right ? `<div class="acts">${right}</div>` : ''}</div>`;

function topBars() {
  let h = '';
  const f = D.state.focus;
  if (f) h += `<div class="focusbar">${ico('focus', 22)}<div style="flex:1"><b>Focus</b><div class="k">Every limited site is blocked until ${timeOf(f.end)}${f.from && f.from !== 'This computer' ? ' · started on ' + esc(f.from) : ''}</div></div><b class="fleft" style="font-size:22px">${clock(f.end - Date.now())}</b><button class="btn sec lg" id="fend">${level() === 'off' ? 'End' : 'End early'}</button></div>`;
  else if (D.state.quiet) h += `<div class="focusbar">${ico('moon', 22)}<div style="flex:1"><b>Quiet hours</b><div class="k">Limited sites are blocked until ${timeOf(D.state.quiet.until)}</div></div></div>`;
  for (const p of D.pending) h += `<div class="pend">${ico('clock', 20)}<div style="flex:1"><b>${esc(p.summary)}</b><div class="k">${p.ready ? 'Ready. Apply it with the password' : `Waiting until ${untilText(p.applyAt)}`}${p.from && p.from !== 'This computer' ? ' · asked from ' + esc(p.from) : ''}</div></div>${p.ready ? `<button class="mini lg pri" data-apply="${p.id}">Apply</button>` : ''}<button class="mini lg" data-cancel="${p.id}">Cancel</button></div>`;
  return h;
}

V.today = () => {
  const ls = applying(), T = ls.reduce((a, l) => a + allowedMin(l), 0), U = ls.reduce((a, l) => a + Math.min(usedMin(l), allowedMin(l)), 0);
  const pct = T ? U / T : 0, C = 2 * Math.PI * 52;
  const date = new Date().toLocaleDateString([], { weekday: 'long', month: 'long', day: 'numeric' });
  const right = `${D.state.focus || !can('focus') ? '' : '<button class="btn sec lg" id="focus">Focus</button>'}<button class="btn pri lg" data-add>+ Add limit</button>`;
  if (!cfg().limits.length) return head(date, 'Today', right) + `<div class="card glass empty">${mark(56, { cls: 'ac' })}<h2>No limits yet</h2><p class="k">Pick a site and how many minutes it gets each day.</p><button class="btn pri lg" data-add>+ Add your first limit</button></div>`;
  const yest = cfg().limits.reduce((a, l) => a + (hist(l.id)[26] || 0), 0);
  return head(date, 'Today', right) + `
  <div class="grid" style="grid-template-columns:minmax(0,1.5fr) minmax(0,1fr);margin-bottom:14px">
   <div class="card glass lg" style="display:flex;align-items:center;gap:22px;flex-wrap:wrap">
    <svg class="ring" width="128" height="128" viewBox="0 0 128 128" role="img" aria-label="${hm(U)} of ${hm(T)} used"><circle cx="64" cy="64" r="52" fill="none" stroke="var(--track)" stroke-width="14"/><circle id="ringv" cx="64" cy="64" r="52" fill="none" stroke="var(--ac)" stroke-width="14" stroke-linecap="${pct > 0.01 ? 'round' : 'butt'}" stroke-dasharray="${C}" style="stroke-dashoffset:${C * (1 - pct)}" transform="rotate(-90 64 64)"/><text x="64" y="61" text-anchor="middle" style="font-size:24px;font-weight:700;fill:var(--ink)">${Math.round(pct * 100)}%</text><text x="64" y="80" text-anchor="middle" style="font-size:11px;fill:var(--ink3)">of today</text></svg>
    <div style="display:flex;flex-direction:column;gap:6px"><span class="k">Used across your limits</span><span class="big">${hm(U)} <span style="font-size:15px;color:var(--ink3);font-weight:500">of ${hm(T)}</span></span>${yest ? `<span class="k">Yesterday: ${hm(yest)}</span>` : ''}<span class="k">Resets at ${timeOf(D.state.nextReset)}</span></div>
   </div>
   <div class="card glass lg" style="display:flex;flex-direction:column;gap:10px">${liveCard()}
    <div class="stats"><div><div class="k">Blocked visits</div><b>${blockedVisits(dayStart()).length}</b></div><div><div class="k">Limits reached</div><b>${lims().filter(l => l.usedSec >= l.allowedSec && l.applies).length}</b></div><div><div class="k">Waiting changes</div><b>${D.pending.length}</b></div></div>
   </div></div>
  <div class="grid">${lims().map(limCard).join('')}</div>`;
};
function liveCard() {
  const L = D.live, ag = D.agent.connected;
  if (!ag) return `<div class="live"><span class="dot idle"></span>Not counting</div><span class="k">The browser helper is not running. ${D.platform === 'win' ? 'Sign out and back in, or run “shomer doctor”.' : 'Open Shomer from Applications, or run “shomer doctor”.'}</span>`;
  const l = L && L.limitIds.length ? lims().find(x => x.id === L.limitIds[0]) : null;
  if (!l) return `<div class="live"><span class="dot ${L && L.host ? '' : 'idle'}"></span>${L && L.host ? 'Watching' : 'Idle'}</div><span class="k">${L && L.host ? `${esc(L.host)} has no limit` : 'No limited site in front'}</span>`;
  const st = l.status, left = l.leftSec / 60;
  const pace = l.pacing?.enabled ? ` · ${l.pacing.multiplier.toFixed(1)}× (${l.pacing.zone})` : '';
  return `<div class="live"><span class="dot ${L.counting ? '' : 'idle'}"></span>${L.counting ? 'Counting now' : 'Paused (idle)'}${esc(pace)}</div>
   <div style="display:flex;align-items:center;gap:10px">${fav(l.sites[0])}<b style="font-size:16px">${esc(l.name)}</b><span class="chip ${st === 'low' ? 'low' : st === 'ok' ? '' : 'off'}" style="margin-left:auto">${st === 'off' ? 'Blocked' : st === 'cooldown' ? 'Break' : hm(left) + ' left'}</span></div>
   <div class="bar"><i style="width:${Math.min(100, Math.round(l.usedSec / l.allowedSec * 100))}%;background:${barColor(st)}"></i></div>
   <span class="k">${hm(usedMin(l))} of ${hm(allowedMin(l))}${L.app ? ' · ' + esc(L.app) : ''}</span>`;
}
function chipFor(l) {
  if (!l.applies) return '<span class="chip mute">Not today</span>';
  if (l.status === 'focus') return '<span class="chip off">Focus</span>';
  if (l.status === 'quiet') return '<span class="chip off">Quiet hours</span>';
  if (l.status === 'cooldown') return `<span class="chip low">Break until ${timeOf(l.pacing.cooldownUntil)}</span>`;
  if (l.status === 'off') return `<span class="chip off">Blocked until ${timeOf(D.state.nextReset)}</span>`;
  return `<span class="chip ${l.status === 'low' ? 'low' : ''}">${hm(l.leftSec / 60)} left</span>`;
}
function paceBadge(l) {
  const p = l.pacing;
  if (!p?.enabled) return '';
  const cls = p.zone === 'red' ? 'low' : p.zone === 'amber' ? 'low' : 'mute';
  const sess = p.sessionSec >= 60 ? `${hm(p.sessionSec / 60)} straight · ` : '';
  return `<span class="chip ${cls}" title="Continuous session burn rate">${sess}${p.multiplier.toFixed(1)}× pace</span>`;
}
function limCard(l) {
  const wk = hist(l.id).slice(-7), mx = Math.max(l.minutes, ...wk) || 1, st = l.status;
  const lockNote = level() === 'off' ? '' : level() === 'firm' ? 'More time needs your password' : 'More time needs your guardian';
  const pct = l.allowedSec ? Math.min(100, Math.round(l.usedSec / l.allowedSec * 100)) : 0;
  const subs = (l.sublimits || []).map(s => `<span class="chip ${s.status === 'off' ? 'off' : s.status === 'low' ? 'low' : 'mute'}">${fav(s.domain)}${esc(name(s.domain))} ${hm(Math.min(s.usedSec, s.allowedSec) / 60)}/${hm(s.minutes)}</span>`).join('');
  return `<div class="lim glass lg" tabindex="0" data-id="${l.id}"><div class="top"><div class="favs">${favs(l.sites)}</div><div class="nm"><div><b>${esc(l.name)}${l.sites.length > 1 ? `<span style="font-weight:400;color:var(--ink3);font-size:13px"> · ${l.sites.length} sites</span>` : ''}</b><span>${hm(Math.min(usedMin(l), allowedMin(l)))} / ${hm(allowedMin(l))}${l.bonus ? ` (+${hm(l.bonus)})` : ''}</span></div><div class="bar"><i style="width:${pct}%;background:${barColor(st)}"></i></div></div>${paceBadge(l)}${chipFor(l)}</div>
  <div class="more"><div><div class="in"><div><div class="k" style="margin-bottom:6px">Last 7 days</div><div class="spark">${wk.map((m, i) => `<i class="${i === 6 ? 't' : m >= l.minutes ? 'o' : ''}" style="height:${Math.max(3, m / mx * 40)}px" data-tip="${DAYS[new Date(D.now - (6 - i) * 864e5).getDay()]} · ${hm(m)}"></i>`).join('')}</div></div>
  <div><div class="k" style="margin-bottom:6px">${daysText(l.days)}</div><div style="display:flex;gap:6px;flex-wrap:wrap">${subs || (l.sites.slice(0, 6).map(d => `<span class="chip mute">${fav(d)}${esc(d)}</span>`).join('') + (l.sites.length > 6 ? `<span class="chip mute">+${l.sites.length - 6}</span>` : ''))}</div></div>
  <div class="acts">${lockNote ? `<span class="k">${lockNote}</span>` : ''}<button class="mini lg" data-more="${l.id}" data-m="5">+5 min</button><button class="mini lg" data-more="${l.id}" data-m="15">+15 min</button><button class="mini lg" data-edit="${l.id}">Edit</button></div></div></div></div></div>`;
}

V.insights = () => {
  const days = S.period, idx = [...Array(days)].map((_, i) => 28 - days + i);
  const L = cfg().limits, SR = series();
  SR.forEach(x => learnBrand(x.site, () => render(true)));
  const right = seg('per', [[7, 'Week'], [14, '2 weeks'], [28, 'Month']], days, 'Period');
  const any = SR.some(x => x.h.some(v => v > 0));
  if (!any) return head(`Last ${days} days`, 'Insights', right) + `<div class="card glass empty">${ico('insights', 40)}<h2>Nothing to show yet</h2><p class="k">Charts fill in as you browse sites that have a limit.</p></div>`;
  const tot = i => SR.reduce((a, x) => a + (x.h[i] || 0), 0);
  const per = idx.map(tot), prevIdx = idx.map(i => i - days).filter(i => i >= 0);
  const avg = per.reduce((a, b) => a + b, 0) / days, pavg = prevIdx.length ? prevIdx.map(tot).reduce((a, b) => a + b, 0) / prevIdx.length : 0;
  const ch = pavg ? Math.round((avg - pavg) / pavg * 100) : null;
  const under = Math.round(idx.filter(i => L.every(l => (hist(l.id)[i] || 0) <= l.minutes)).length / days * 100);
  const bv = blockedVisits(D.now - days * 864e5);
  const late = bv.filter(e => { const h = new Date(e.t).getHours(); return h >= 22 || h < 4; }).length;
  const top = SR.map(x => ({ x, sum: idx.reduce((a, i) => a + (x.h[i] || 0), 0), prev: prevIdx.reduce((a, i) => a + (x.h[i] || 0), 0) })).sort((a, b) => b.sum - a.sum);
  const order = [1, 2, 3, 4, 5, 6, 0];
  return head(`Last ${days} days`, 'Insights', right) + `
  <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(160px,1fr));margin-bottom:14px">
   <div class="card glass lg"><div class="k">Daily average</div><div class="big">${hm(avg)}</div>${ch === null ? '<div class="k">First period</div>' : `<div class="delta ${ch <= 0 ? 'good' : 'bad'}">${ch > 0 ? '+' : ''}${ch}% vs previous</div>`}</div>
   <div class="card glass lg"><div class="k">Days within limits</div><div class="big">${under}%</div><div class="k">${Math.round(under * days / 100)} of ${days} days</div></div>
   <div class="card glass lg"><div class="k">Blocked visits</div><div class="big">${bv.length}</div><div class="k">${bv.length ? `${Math.round(late / bv.length * 100)}% after 10 PM` : 'None'}</div></div>
  </div>
  <div class="card glass" style="margin-bottom:14px"><div style="display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap;margin-bottom:10px"><b style="font-size:15px">Time per day</b><div class="legend" id="legend">${SR.map(x => `<button type="button" data-id="${esc(x.id)}" aria-pressed="${!S.hidden[x.id]}"><i style="background:${x.color}"></i>${esc(x.name)}</button>`).join('')}</div></div><div class="fig" id="stack"><svg></svg></div></div>
  <div class="grid" style="grid-template-columns:${D.heat ? 'minmax(0,1.3fr) minmax(0,1fr)' : 'minmax(0,1fr)'}">
   ${D.heat ? `<div class="card glass"><b style="font-size:15px">When you browse</b><div class="k" style="margin-bottom:12px">Minutes on limited sites by hour, last 4 weeks</div><div class="heat">${order.map(d => `<span>${DAYS[d]}</span>` + D.heat[d].map((v, h) => `<i style="background:color-mix(in srgb,var(--ac) ${Math.min(100, v * 3)}%,var(--track))" data-tip="${DAYS[d]} ${h % 12 || 12} ${h < 12 ? 'AM' : 'PM'} · ${v} min"></i>`).join('')).join('')}<span></span>${[...Array(24)].map((_, h) => `<span style="text-align:center">${h % 6 ? '' : (h % 12 || 12) + (h < 12 ? 'a' : 'p')}</span>`).join('')}</div></div>` : ''}
   <div class="card glass"><b style="font-size:15px">Where the time goes</b><div style="display:flex;flex-direction:column;gap:12px;margin-top:12px">${top.map(o => { const d = o.prev ? Math.round((o.sum - o.prev) / o.prev * 100) : null; return `<div style="display:flex;align-items:center;gap:10px">${fav(o.x.site)}<div style="flex:1"><div style="display:flex;justify-content:space-between;gap:8px"><span>${esc(o.x.name)}</span><span style="font-variant-numeric:tabular-nums">${hm(o.sum / days)}<span class="k">/day</span></span></div><div class="bar" style="margin-top:5px"><i style="width:${top[0].sum ? Math.round(o.sum / top[0].sum * 100) : 0}%;background:${o.x.color}"></i></div></div><span class="delta ${d === null ? '' : d <= 0 ? 'good' : 'bad'}" style="width:46px;text-align:right">${d === null ? '' : (d > 0 ? '+' : '') + d + '%'}</span></div>`; }).join('')}</div></div>
  </div>`;
};
function drawChart() {
  const box = $('#stack'); if (!box) return;
  const s = $('svg', box), days = S.period, idx = [...Array(days)].map((_, i) => 28 - days + i), vis = series().filter(x => !S.hidden[x.id]);
  const draw = () => {
    const W = box.clientWidth, H = box.clientHeight, ml = 36, mb = 24, mt = 8, iw = W - ml, ih = H - mb - mt;
    if (W < 50) return;
    const tot = idx.map(i => vis.reduce((a, x) => a + (x.h[i] || 0), 0)), lim = Object.keys(S.hidden).some(k => S.hidden[k]) ? 0 : cfg().limits.reduce((a, l) => a + l.minutes, 0);
    const mx = Math.max(60, lim, ...tot) * 1.08, y = v => mt + ih - v / mx * ih, bw = iw / days;
    const stepM = mx > 600 ? 240 : mx > 300 ? 120 : 60;
    let g = '';
    for (let t = 0; t <= mx; t += stepM) g += `<line x1="${ml}" x2="${W}" y1="${y(t)}" y2="${y(t)}" stroke="var(--sep)"/><text x="${ml - 6}" y="${y(t) + 4}" text-anchor="end">${t / 60}h</text>`;
    idx.forEach((i, k) => {
      let acc = 0; const x = ml + k * bw + bw * 0.18, w = bw * 0.64;
      vis.forEach((sr, j) => { const v = sr.h[i] || 0; if (!v) return; const top = y(acc + v); g += `<rect x="${x}" y="${top}" width="${w}" height="${Math.max(0, y(acc) - top - (j < vis.length - 1 ? 1.5 : 0))}" rx="${Math.min(4, w / 3)}" fill="${sr.color}" opacity=".92"/>`; acc += v; });
      const dt = new Date(D.now - (27 - i) * 864e5);
      if (W > 520 || k % 2 === 0) g += `<text x="${x + w / 2}" y="${H - 6}" text-anchor="middle">${days > 14 ? dt.getDate() : DAYS[dt.getDay()]}</text>`;
      g += `<rect class="hit" data-k="${k}" x="${ml + k * bw}" y="${mt}" width="${bw}" height="${ih}" fill="transparent"/>`;
    });
    if (lim) g += `<line x1="${ml}" x2="${W}" y1="${y(lim)}" y2="${y(lim)}" stroke="var(--ink3)" stroke-dasharray="4 4"/><text x="${W}" y="${y(lim) - 6}" text-anchor="end">Your limits: ${hm(lim)}</text>`;
    s.innerHTML = g;
    $$('.hit', s).forEach(r => {
      r.onpointermove = e => { const i = idx[+r.dataset.k]; const dt = new Date(D.now - (27 - i) * 864e5); r.setAttribute('fill', 'var(--track)'); showTip(`<b>${dt.toLocaleDateString([], { weekday: 'long', month: 'short', day: 'numeric' })}</b>` + vis.map(sr => `<div style="display:flex;gap:16px;justify-content:space-between"><span><i style="display:inline-block;width:8px;height:8px;border-radius:2px;background:${sr.color}"></i> ${esc(sr.name)}</span><span>${hm(sr.h[i] || 0)}</span></div>`).join(''), e.clientX, e.clientY); };
      r.onpointerleave = () => { r.setAttribute('fill', 'transparent'); hideTip(); };
    });
  };
  draw();
  drawChart.ro?.disconnect(); drawChart.ro = new ResizeObserver(draw); drawChart.ro.observe(box);
}

V.limits = () => {
  const q = cfg().quiet;
  return head(`${cfg().limits.length} limits`, 'Limits', '<button class="btn pri lg" data-add>+ New limit</button>') + `
  <div class="lbl-k">Daily time limits</div>
  <div class="rows glass" style="margin-bottom:18px">${cfg().limits.map(l => `<div class="row tap" data-edit="${l.id}" role="button" tabindex="0"><div class="favs">${favs(l.sites)}</div><div class="t"><b>${esc(l.name)}</b><span>${esc(l.sites.join(', '))}</span></div><span class="k">${daysText(l.days)}</span><b style="width:70px;text-align:right;font-variant-numeric:tabular-nums">${hm(l.minutes)}</b><span class="k" aria-hidden="true">›</span></div>`).join('') || '<div class="row"><span class="k">None yet. Sites with a limit can be used for a set time each day.</span></div>'}</div>
  ${can('quiet') || M()?.quiet ? `<div class="lbl-k">Quiet hours</div>
  <div class="rows glass"><div class="row"><div style="width:32px;height:32px;border-radius:9px;display:grid;place-items:center;background:color-mix(in srgb,var(--ac) 14%,transparent)" class="ac">${ico('moon', 17)}</div>${can('quiet') ? `<div class="t"><b>Every limited site, ${hmText(q.from)} to ${hmText(q.to)}</b><span>Sites on the blocked list stay blocked anyway</span></div><button class="mini lg" id="qedit">Change</button>${toggle('quiet', q.on, 'Quiet hours')}` : `<div class="t"><b>${esc(M().quiet.title)}</b><span>${esc(M().quiet.text)}</span></div>`}</div></div>` : ''}`;
};

V.blocked = () => {
  const B = cfg().blocked, bv = D.events.filter(e => e.kind === 'blocked').slice(0, 12);
  return head('In every browser, on any network', 'Blocked sites') + `
  <div class="card glass" style="margin-bottom:14px"><label for="addb" class="k">Block a site</label><div class="input" style="margin-top:8px"><input id="addb" placeholder="example.com" autocomplete="off" spellcheck="false" autocapitalize="off"><button class="btn pri lg" id="addbtn" style="height:32px">Block</button></div>
  ${POPULAR.some(d => !B.some(b => b.domain === d)) ? `<div class="sug" style="margin-top:12px">${POPULAR.filter(d => !B.some(b => b.domain === d)).map(d => `<button type="button" class="lg" data-qb="${d}">${fav(d)}${esc(name(d))}</button>`).join('')}</div>` : ''}</div>
  <div class="rows glass" style="margin-bottom:18px">${B.map(b => `<div class="row">${fav(b.domain)}<div class="t"><b>${esc(name(b.domain))}</b><span>${esc(b.domain)} · ${b.window ? `${daysText(b.window.days)}, ${hmText(b.window.from)} to ${hmText(b.window.to)}` : 'Always'}</span></div>${can('block.window') ? `<button class="mini lg" data-bedit="${b.id}">Edit</button>` : ''}${toggle('b_' + b.id, b.on, 'Block ' + b.domain)}</div>`).join('') || '<div class="row"><span class="k">Nothing blocked yet.</span></div>'}</div>
  ${M()?.blocked ? `<p class="k" style="margin:-6px 4px 18px">${esc(M().blocked)}</p>` : ''}
  ${bv.length ? `<div class="lbl-k">Recent blocked visits</div><div class="rows glass">${bv.map(e => `<div class="row">${fav(e.host)}<div class="t"><b>${esc(name(e.host))}</b><span>${REASON[e.reason] || ''}</span></div><span class="k">${when(e.t, D.now)}</span></div>`).join('')}</div>` : ''}`;
};

V.adult = () => {
  const on = cfg().adult.on;
  if (!can('adult') && M()?.adult) return head(M().adult.small || 'Always on', 'Adult filter') + `
  <div class="card glass" style="display:flex;align-items:center;gap:16px;margin-bottom:14px"><div style="flex:1"><b style="font-size:16px">Block adult websites</b><div class="k">${esc(M().adult.text)}</div></div><span class="chip">${on ? 'On' : 'Off'}</span></div>
  ${M().adult.rows?.length ? `<div class="rows glass">${M().adult.rows.map(([b, t]) => `<div class="row"><div class="t"><b>${esc(b)}</b><span>${esc(t)}</span></div></div>`).join('')}</div>` : ''}`;
  return head('Optional', 'Adult filter') + `
  <div class="card glass" style="display:flex;align-items:center;gap:16px;margin-bottom:14px"><div style="flex:1"><b style="font-size:16px">Block adult websites</b><div class="k">Filtered by Cloudflare for Families inside your browsers, with SafeSearch forced on</div></div>${toggle('adult', on, 'Adult filter')}</div>
  <div class="lbl-k">When it is on</div>
  <div class="rows glass" style="margin-bottom:18px">
   <div class="row"><div class="t"><b>Adult sites don't load</b><span>Chrome, Edge, Brave, Vivaldi, Opera, Arc and Firefox look up sites through the family filter</span></div></div>
   <div class="row"><div class="t"><b>SafeSearch on Google, Bing and YouTube</b><span>Explicit results are hidden</span></div></div>
   <div class="row"><div class="t"><b>Private windows</b><span>Blocked, so the filter applies to every window</span></div>${toggle('priv', cfg().privateWindows, 'Block private windows')}</div>
  </div>
  <p class="k" style="margin:0 4px">Safari ${D.platform === 'win' ? '' : 'and apps '}use the computer's own DNS. To cover ${D.platform === 'win' ? 'apps' : 'them'} too, set your network's DNS to 1.1.1.3 and 1.0.0.3.${level() !== 'off' ? ` Turning the filter off follows your ${LEVEL[level()].t} commitment.` : ''}</p>`;
};

V.devices = () => {
  const sy = cfg().sync, ph = cfg().phones, rv = D.events.filter(e => e.kind === 'remote' || (e.from && e.from !== 'This computer')).slice(0, 8);
  const ready = sy.lan || sy.github;
  return head('Your phone changes the same rules', 'Phone') + `
  <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(240px,1fr));margin-bottom:14px">
   <div class="card glass lg"><div style="display:flex;gap:10px;align-items:center">${ico('computer', 22)}<b style="font-size:15px">${esc(cfg().deviceName)}</b><span class="chip" style="margin-left:auto">This computer</span></div><div class="k" style="margin-top:10px">${D.platform === 'win' ? 'Windows' : 'macOS'} · Shomer ${esc(D.version)}${api.demo ? ' · demo' : ''}</div></div>
   ${ph.map(p => `<div class="card glass lg"><div style="display:flex;gap:10px;align-items:center">${ico('phone', 22)}<b style="font-size:15px">${esc(p.name)}</b><span class="live" style="margin-left:auto"><span class="dot ${D.now - p.lastSeen < 300e3 ? '' : 'idle'}"></span>${when(p.lastSeen, D.now)}</span></div><div class="k" style="margin-top:10px;display:flex;justify-content:space-between;align-items:center">Paired ${new Date(p.pairedAt).toLocaleDateString([], { month: 'short', day: 'numeric' })}<button class="mini lg" data-unpair="${p.id}">Remove</button></div></div>`).join('')}
  </div>
  <div class="lbl-k">How the phone reaches this computer</div>
  <div class="rows glass" style="margin-bottom:14px">
   <div class="row"><div style="width:32px;height:32px;border-radius:9px;display:grid;place-items:center;background:color-mix(in srgb,var(--ac) 14%,transparent)" class="ac">${ico('wifi', 17)}</div><div class="t"><b>Same Wi-Fi</b><span>The phone talks to this computer directly. Every request is signed.</span></div>${toggle('lan', sy.lan, 'Same Wi-Fi')}</div>
   <div class="row"><div style="width:32px;height:32px;border-radius:9px;display:grid;place-items:center;background:color-mix(in srgb,var(--ac) 14%,transparent)" class="ac">${ico('cloud', 17)}</div><div class="t"><b>Anywhere, through GitHub</b><span>${sy.github ? `Encrypted notes in ${esc(sy.github.repo)}` : 'Free. Uses a private repository of yours; GitHub only sees encrypted notes.'}</span></div>${sy.github ? '<button class="mini lg" id="ghoff">Disconnect</button>' : '<button class="mini lg" id="ghset">Set up</button>'}</div>
  </div>
  <div class="card glass" style="display:flex;gap:18px;align-items:center;flex-wrap:wrap;margin-bottom:18px"><div style="flex:1;min-width:220px"><b style="font-size:16px">Add a phone</b><div class="k" style="margin-top:4px">${ready ? 'Scan the code with the phone’s camera, then add Shomer to its home screen. iPhone or Android.' : 'Turn on Same Wi-Fi or GitHub first.'}</div></div><button class="btn pri lg" id="pair" ${ready ? '' : 'disabled'}>Show pairing code</button></div>
  ${rv.length ? `<div class="lbl-k">Recent changes from the phone</div><div class="rows glass">${rv.map(e => `<div class="row"><div class="t"><b>${esc(e.text)}</b><span>${esc(e.from || '')}</span></div><span class="k">${when(e.t, D.now)}</span></div>`).join('')}</div>` : ''}`;
};

V.settings = () => {
  const L = LEVEL[level()], c = cfg();
  const shut = level() !== 'off';
  return head(`Shomer ${esc(D.version)}`, 'Settings', seg('mode', [['simple', 'Simple'], ['adv', 'Advanced']], S.advanced ? 'adv' : 'simple', 'Detail')) + `
  <div class="card glass lg" style="display:flex;align-items:center;gap:16px;margin-bottom:18px;flex-wrap:wrap">${mark(44, { cls: 'ac', open: !shut, animated: true })}<div style="flex:1;min-width:200px"><b style="font-size:16px">${esc(commitTitle())}</b><div class="k">${esc(M()?.detail || L.d)}</div></div>${can('commitment') ? '<button class="btn sec lg" id="chcommit">Change</button>' : ''}</div>
  <div class="lbl-k">General</div>
  <div class="rows glass" style="margin-bottom:18px">
   <div class="row"><div class="t"><b>Computer name</b><span>What your phone calls it</span></div><div class="input" style="width:200px;min-height:36px"><input id="dname" value="${esc(c.deviceName)}" maxlength="40" style="font-size:14px"></div></div>
   <div class="row"><div class="t"><b>Day starts at</b><span>${esc(M()?.settingsNote || "Limits refill at this time")}</span></div>${can('resetHour') ? `<select class="plain" id="reset">${[...Array(13)].map((_, h) => `<option value="${h}" ${h === c.resetHour ? 'selected' : ''}>${h === 0 ? '12:00 AM' : h === 12 ? '12:00 PM' : h + ':00 AM'}</option>`).join('')}</select>` : `<b>${hmText(`${c.resetHour}:00`)}</b>`}</div>
   ${can('private') ? `<div class="row"><div class="t"><b>Block private windows</b><span>Incognito, InPrivate and guest windows</span></div>${toggle('priv', c.privateWindows, 'Block private windows')}</div>` : ''}
   <div class="row"><div class="t"><b>Lock animation</b><span>How the Shomer mark opens and closes</span></div><select class="plain" id="animStyle">${Object.entries(ANIM_MODES).map(([k, v]) => `<option value="${k}" ${k === getAnimStyle() ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select></div>
   <div class="row"><div class="t"><b>Lock sound</b><span>Mechanical click on lock events</span></div><div style="display:flex;gap:8px;align-items:center"><select class="plain" id="soundStyle">${Object.entries(SOUND_PRESETS).map(([k, v]) => `<option value="${k}" ${k === getSoundStyle() ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select><button type="button" class="mini lg" id="testSound">Test</button></div></div>
  </div>
  <div class="lbl-k">Your data</div>
  <div class="rows glass" style="margin-bottom:18px">
   <div class="row"><div class="t"><b>Usage history</b><span>60 days, kept only on this computer</span></div><button class="btn sec lg" id="csv">Export CSV</button></div>
  </div>
  ${S.advanced ? `<div class="lbl-k">Protection</div>
  <div class="rows glass" style="margin-bottom:18px">
   <div class="row"><div class="t"><b>Service</b><span>${M()?.service ? esc(M().service) : `Runs as ${D.platform === 'win' ? 'SYSTEM' : 'root'} and repairs the hosts file and browser policies every minute`}</span></div><span class="chip">${api.demo ? 'Demo' : 'Running'}</span></div>
   <div class="row"><div class="t"><b>Browser helper</b><span>Reads the front tab to count time</span></div><span class="chip ${D.agent.connected ? '' : 'low'}">${D.agent.connected ? 'Connected' : 'Not running'}</span></div>
   ${M() ? '' : `<div class="row"><div class="t"><b>VPN and proxy extensions</b><span>${shut ? 'Blocked while a commitment is on' : 'Blocked when a commitment is on'}</span></div></div>`}
   ${can('uninstall') ? `<div class="row"><div class="t"><b>Uninstall</b><span>${D.uninstallAllowed ? (level() === 'off' ? 'Allowed: commitment is off' : 'Allowed for the next hour') : 'Needs permission first, like any other loosening'}</span></div>${D.uninstallAllowed ? '' : '<button class="btn sec lg" id="uninst">Allow</button>'}</div>` : M()?.uninstall ? `<div class="row"><div class="t"><b>Uninstall</b><span>${esc(M().uninstall)}</span></div></div>` : ''}
  </div>
  <div class="lbl-k">About</div>
  <div class="rows glass"><div class="row"><div class="t"><b>Open source</b><span>Free, MIT license</span></div><a class="btn sec lg" href="${REPO_URL}" target="_blank" rel="noopener">GitHub</a></div></div>` : '<p class="k" style="margin:0 4px">Protection, uninstall and version are in Advanced.</p>'}`;
};

// ---------- render and wire
function render(force = false) {
  if (!D) return;
  const html = topBars() + V[S.view]();
  const first = lastView !== S.view;
  paintShell();
  if (!force && !first && html === lastHTML) return;
  const open = $('.lim:hover, .lim:focus-within', view)?.dataset.id;
  const top = view.scrollTop;
  lastHTML = html; lastView = S.view;
  view.innerHTML = html;
  if (open) $(`.lim[data-id="${open}"]`, view)?.classList.add('open');
  if (!first) view.scrollTop = top;
  wire(first);
}
function wire(first) {
  const v = view;
  $$('[data-add]', v).forEach(b => b.onclick = () => openLimit());
  $$('[data-edit]', v).forEach(b => { b.onclick = e => { e.stopPropagation(); openLimit(cfg().limits.find(l => l.id === b.dataset.edit)); }; b.onkeydown = e => { if (e.key === 'Enter') b.click(); }; });
  $$('.lim', v).forEach(el => el.onpointerleave = () => el.classList.remove('open'));
  $$('[data-more]', v).forEach(b => b.onclick = e => { e.stopPropagation(); act({ type: 'limit.extend', id: b.dataset.more, minutes: +b.dataset.m }); });
  $$('[data-cancel]', v).forEach(b => b.onclick = () => act({ type: 'pending.cancel', id: b.dataset.cancel }, { ok: 'Cancelled' }));
  $$('[data-apply]', v).forEach(b => b.onclick = () => act({ type: 'pending.apply', id: b.dataset.apply }));
  $$('.seg', v).forEach(sg => {
    lens(sg, $('[aria-pressed=true]', sg));
    $$('button', sg).forEach(b => b.onclick = () => {
      $$('button', sg).forEach(x => x.setAttribute('aria-pressed', x === b)); lens(sg, b);
      if (sg.id === 'per') { S.period = +b.dataset.v; setTimeout(() => render(true), 240); }
      if (sg.id === 'mode') { S.advanced = b.dataset.v === 'adv'; setTimeout(() => render(true), 240); }
    });
  });
  $$('.tg', v).forEach(t => t.onclick = async () => {
    const on = t.getAttribute('aria-checked') !== 'true';
    t.setAttribute('aria-checked', on);
    let r;
    if (t.id === 'adult') r = await act({ type: 'adult.set', on }, { ok: on ? 'Adult filter on' : 'Adult filter off' });
    else if (t.id === 'priv') r = await act({ type: 'private.set', on }, { ok: on ? 'Private windows blocked' : 'Private windows allowed' });
    else if (t.id === 'quiet') r = await act({ type: 'quiet.set', on }, { ok: on ? 'Quiet hours on' : 'Quiet hours off' });
    else if (t.id === 'lan') r = await act({ type: 'sync.set', lan: on }, { ok: on ? 'Phone can connect over Wi-Fi' : 'Wi-Fi access off' });
    else if (t.id.startsWith('b_')) r = await act({ type: 'block.update', id: t.id.slice(2), on });
    if (!r || r.status !== 'applied') render(true);
  });
  $$('[data-tip]', v).forEach(el => { el.onpointermove = e => showTip(esc(el.dataset.tip), e.clientX, e.clientY); el.onpointerleave = hideTip; });
  $$('#legend button', v).forEach(b => b.onclick = () => { S.hidden[b.dataset.id] = !S.hidden[b.dataset.id]; b.setAttribute('aria-pressed', !S.hidden[b.dataset.id]); drawChart(); });
  const ab = $('#addbtn', v);
  if (ab) {
    const add = async () => {
      const d = normalizeDomain($('#addb').value);
      if (!d) { shake($('#addb').parentNode); return toast('Type a site like example.com'); }
      const r = await act({ type: 'block.add', domain: d }, { ok: `${d} is blocked` });
      if (r?.status === 'applied') { const i = $('#addb'); if (i) i.value = ''; }
    };
    ab.onclick = add; $('#addb').onkeydown = e => { if (e.key === 'Enter') add(); };
  }
  $$('[data-qb]', v).forEach(b => b.onclick = () => act({ type: 'block.add', domain: b.dataset.qb }, { ok: `${b.dataset.qb} is blocked` }));
  $$('[data-bedit]', v).forEach(b => b.onclick = () => openBlock(cfg().blocked.find(x => x.id === b.dataset.bedit)));
  $$('[data-unpair]', v).forEach(b => b.onclick = () => act({ type: 'phone.remove', id: b.dataset.unpair }, { ok: 'Phone removed' }));
  const on = (id, f) => { const el = $('#' + id, v); if (el) el.onclick = f; };
  on('focus', openFocus);
  on('fend', () => act({ type: 'focus.end' }));
  on('qedit', openQuiet);
  on('chcommit', openCommit);
  on('ghset', openRelay);
  on('ghoff', () => act({ type: 'sync.set', github: null }, { ok: 'GitHub disconnected' }));
  on('pair', openPair);
  on('uninst', () => act({ type: 'uninstall.request' }, { ok: 'Uninstall allowed for one hour' }));
  on('csv', exportCSV);
  const dn = $('#dname', v); if (dn) dn.onchange = () => act({ type: 'settings.set', deviceName: dn.value }, { ok: 'Saved' });
  const rs = $('#reset', v); if (rs) rs.onchange = () => act({ type: 'settings.set', resetHour: +rs.value });
  const as = $('#animStyle', v); if (as) as.onchange = () => { setAnimStyle(as.value); toast('Animation updated'); };
  const ss = $('#soundStyle', v); if (ss) ss.onchange = () => { const k = setSoundStyle(ss.value); if (k !== 'off') click(k, { unlock: false }); };
  const ts = $('#testSound', v); if (ts) ts.onclick = () => { const k = getSoundStyle(); if (k === 'off') toast('Sound is off'); else click(k, { unlock: false }); };
  // top bars are outside V.* but inside the view
  $$('#view .focusbar #fend').forEach(b => b.onclick = () => act({ type: 'focus.end' }));
  drawChart();
  if (first && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
    $$('.bar i', v).forEach(i => { const w = i.style.width; i.style.transition = 'none'; i.style.width = '0'; requestAnimationFrame(() => requestAnimationFrame(() => { i.style.transition = ''; i.style.width = w; })); });
    const r = $('#ringv', v); if (r) { const o = r.style.strokeDashoffset; r.style.transition = 'none'; r.style.strokeDashoffset = 2 * Math.PI * 52; requestAnimationFrame(() => requestAnimationFrame(() => { r.style.transition = ''; r.style.strokeDashoffset = o; })); }
  }
}

function exportCSV() {
  const rows = ['day,limit,minutes'];
  cfg().limits.forEach(l => hist(l.id).forEach((m, i) => rows.push(`${D.days[i]},"${l.name.replace(/"/g, '""')}",${m}`)));
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([rows.join('\n')], { type: 'text/csv' }));
  a.download = `shomer-${D.state.day}.csv`; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  toast(`Exported ${rows.length - 1} rows`);
}

// ---------- sheets
function openFocus() {
  let mode = 'dur', m = 60;
  const def = new Date(Date.now() + 60 * 6e4);
  let hhmm = `${String(def.getHours()).padStart(2, '0')}:${String(def.getMinutes()).padStart(2, '0')}`;
  const resolveUntil = () => {
    const [hh, mm] = hhmm.split(':').map(Number);
    const now = Date.now(), d = new Date(now);
    d.setHours(Number.isFinite(hh) ? hh : 21, Number.isFinite(mm) ? mm : 0, 0, 0);
    if (d.getTime() <= now + 60_000) d.setDate(d.getDate() + 1);
    return d.getTime();
  };
  const endMs = () => mode === 'until' ? resolveUntil() : Date.now() + m * 6e4;
  const paint = () => {
    const end = endMs(), durMin = Math.max(1, Math.round((end - Date.now()) / 6e4));
    openSheet(`<div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap"><h2>Focus</h2>${seg('fmode', [['dur', 'Duration'], ['until', 'Until time']], mode, 'Focus mode')}</div>
    <p class="lead">Blocks every limited site until ${untilText(end)} (${hm(durMin)}). ${level() === 'off' ? 'You can end it any time.' : level() === 'firm' ? 'Ending early needs your password and waits 15 minutes.' : 'Ending early needs your guardian.'}</p>
    ${mode === 'dur' ? `<div class="durs" style="margin-top:16px">${[[25, '25 min'], [60, '1 hour'], [120, '2 hours'], [240, '4 hours']].map(([v, t]) => `<button type="button" data-m="${v}" aria-pressed="${v === m}">${t}</button>`).join('')}</div>
    <div class="fld" style="margin-top:14px"><label for="fcust">Custom minutes</label><div class="input"><input id="fcust" type="number" min="0.05" max="1440" step="any" value="${m}" style="font-size:15px"><span class="k" style="padding-right:6px">${m < 1 ? Math.round(m * 60) + 's' : hm(m)}</span></div></div>`
    : `<div class="fld" style="margin-top:16px"><label for="funtil">Focus until</label><div class="input"><input id="funtil" type="time" value="${hhmm}" style="font-size:16px"><span class="k" style="padding-right:6px">${untilText(end)} · ${hm(durMin)}</span></div></div>`}
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:16px">${cfg().limits.map(l => `<span class="chip mute">${fav(l.sites[0])}${esc(l.name)}</span>`).join('')}</div>
    <div class="foot"><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="okf">Start</button></div>`);
    const sh = $('#sheet');
    const sg = $('#fmode', sh); if (sg) { lens(sg, $('[aria-pressed=true]', sg)); $$('button', sg).forEach(b => b.onclick = () => { mode = b.dataset.v; paint(); }); }
    $$('[data-m]', sh).forEach(b => b.onclick = () => { m = +b.dataset.m; paint(); });
    const fc = $('#fcust', sh); if (fc) fc.oninput = () => { const v = Number(fc.value); if (Number.isFinite(v) && v >= 0.05 && v <= 1440) { m = Math.round(v * 100) / 100; const e = endMs(); $('.lead', sh).textContent = `Blocks every limited site until ${untilText(e)} (${m < 1 ? Math.round(m * 60) + 's' : hm(m)}).`; } };
    const fu = $('#funtil', sh); if (fu) fu.onchange = () => { if (fu.value) { hhmm = fu.value; paint(); } };
    $('#cx').onclick = () => closeSheet();
    $('#okf').onclick = () => {
      closeSheet(true);
      if (mode === 'until') {
        const u = resolveUntil(), dm = Math.max(0.05, Math.min(1440, Math.round(((u - Date.now()) / 6e4) * 100) / 100));
        act({ type: 'focus.start', minutes: dm, until: u }, { quiet: true });
      } else {
        act({ type: 'focus.start', minutes: Math.max(0.05, Math.min(1440, m)) }, { quiet: true });
      }
    };
  };
  paint();
}

function openLimit(l) {
  const ed = !!l, fixedSites = ed && !can('limit.sites');
  const f = ed
    ? { name: l.name, sites: [...l.sites], mins: l.minutes, kind: 'time', days: [...l.days], sublimits: { ...(l.sublimits || {}) }, pacing: { ...PACING_PRESETS.off, ...(l.pacing || {}) } }
    : { name: '', sites: [], mins: 30, kind: 'time', days: [0, 1, 2, 3, 4, 5, 6], sublimits: {}, pacing: { ...PACING_PRESETS.off } };
  const pacingPresetKey = p => {
    if (!p.enabled) return 'off';
    for (const [k, v] of Object.entries(PACING_PRESETS)) {
      if (k !== 'off' && v.graceMinutes === p.graceMinutes && v.rampMinutes === p.rampMinutes && v.maxMultiplier === p.maxMultiplier && v.cooldownMinutes === p.cooldownMinutes && v.breakMinutes === p.breakMinutes) return k;
    }
    return 'custom';
  };
  const sugg = q => POPULAR.filter(d => !f.sites.includes(d) && (!q || d.includes(q) || name(d).toLowerCase().includes(q))).slice(0, 10);
  const paint = () => {
    const pKey = pacingPresetKey(f.pacing);
    openSheet(`<div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap"><h2>${ed ? 'Edit limit' : 'New limit'}</h2>${ed ? '' : seg('kind', [['time', 'Time limit'], ['block', 'Always block']], f.kind, 'Kind')}</div>
    ${fixedSites ? `<div class="fld"><div class="lb">${f.sites.length > 1 ? 'Sites, sharing one daily timer' : 'Site'}</div><div style="display:flex;gap:6px;flex-wrap:wrap">${f.sites.map(d => `<span class="chip mute">${fav(d)}${esc(d)}</span>`).join('')}</div></div>` : `<div class="fld"><label for="site">Sites</label><div class="input" id="sbox">${f.sites.map((d, i) => `<span class="pill">${fav(d)}${esc(d)}<button type="button" data-rm="${i}" aria-label="Remove ${esc(d)}">×</button></span>`).join('')}<input id="site" placeholder="${f.sites.length ? 'Add another' : 'Type a site, like youtube.com'}" autocomplete="off" spellcheck="false" autocapitalize="off"></div><div class="sug" id="sug">${sugg('').map(d => `<button type="button" class="lg" data-s="${d}">${fav(d)}${esc(name(d))}</button>`).join('')}</div>${f.sites.length > 1 ? `<span class="k">${can('limit.group') ? 'These sites share one daily timer.' : 'Each site gets its own limit.'}</span>` : ''}</div>`}
    ${f.kind === 'time' ? `<div class="fld"><div class="lb" style="display:flex;justify-content:space-between"><span>Time per day</span><b id="mv" style="font-size:20px;color:var(--ink)">${hm(f.mins)}</b></div><div class="range"><input type="range" id="mins" min="5" max="240" step="5" value="${Math.min(240, f.mins)}" aria-label="Minutes per day" style="--p:${(Math.min(240, f.mins) - 5) / 235 * 100}%"></div><div class="sug">${[15, 30, 45, 60, 90, 120].map(m => `<button type="button" class="np lg" data-p="${m}" aria-pressed="${m === f.mins}">${hm(m)}</button>`).join('')}</div></div>
    ${f.sites.length > 1 ? `<div class="fld"><div class="lb">Sub-limits inside this group</div><span class="k">Optional daily cap per site inside ${hm(f.mins)}.</span><div class="rows glass" style="margin-top:4px">${f.sites.map(d => { const v = f.sublimits[d]; return `<div class="row" style="min-height:44px;padding:8px 12px">${fav(d)}<div class="t"><b>${esc(name(d))}</b></div><select class="plain" data-sub="${esc(d)}"><option value="">No cap</option>${[5, 10, 15, 20, 30, 45, 60, 90].filter(x => x <= f.mins).map(x => `<option value="${x}" ${v === x ? 'selected' : ''}>Max ${hm(x)}</option>`).join('')}${v && ![5, 10, 15, 20, 30, 45, 60, 90].includes(v) ? `<option value="${v}" selected>Max ${hm(v)}</option>` : ''}</select></div>`; }).join('')}</div></div>` : ''}
    <div class="fld"><div class="lb">Continuous session pace</div><span class="k">Burn budget faster during long non-stop sessions so short breaks keep you green.</span>
      <div class="sug" style="margin-top:4px">${[['off', 'Off'], ['gentle', 'Gentle'], ['balanced', 'Balanced'], ['strict', 'Strict']].map(([k, lbl]) => `<button type="button" class="np lg" data-pace="${k}" aria-pressed="${pKey === k}">${lbl}</button>`).join('')}</div>
      ${f.pacing.enabled ? `<div class="k" style="margin-top:6px">Green (1.0×): first ${f.pacing.graceMinutes}m · Ramps to ${f.pacing.maxMultiplier.toFixed(1)}× by ${f.pacing.graceMinutes + f.pacing.rampMinutes}m · Resets after ${f.pacing.cooldownMinutes}m break${f.pacing.breakMinutes ? ` · ${f.pacing.breakMinutes}m pause at max` : ''}.</div>
      <details class="adv" style="margin-top:4px"><summary style="margin-top:4px">Fine-tune pace</summary>
        <div class="rows glass" style="margin-top:8px">
          <div class="row" style="padding:8px 12px"><div class="t"><b>Green zone</b><span>1.0× straight minutes</span></div><select class="plain" id="pgrace">${[5, 10, 15, 20, 30, 45].map(v => `<option value="${v}" ${v === f.pacing.graceMinutes ? 'selected' : ''}>${v}m</option>`).join('')}</select></div>
          <div class="row" style="padding:8px 12px"><div class="t"><b>Ramp window</b><span>Minutes to reach max pace</span></div><select class="plain" id="pramp">${[10, 15, 20, 30, 45].map(v => `<option value="${v}" ${v === f.pacing.rampMinutes ? 'selected' : ''}>${v}m</option>`).join('')}</select></div>
          <div class="row" style="padding:8px 12px"><div class="t"><b>Max burn rate</b><span>Speed past ${f.pacing.graceMinutes + f.pacing.rampMinutes}m straight</span></div><select class="plain" id="pmult">${[1.5, 1.75, 2.0, 2.5, 3.0, 4.0].map(v => `<option value="${v}" ${v === f.pacing.maxMultiplier ? 'selected' : ''}>${v}×</option>`).join('')}</select></div>
          <div class="row" style="padding:8px 12px"><div class="t"><b>Break to reset</b><span>Minutes off site back to 1.0×</span></div><select class="plain" id="pcool">${[5, 10, 15, 20, 30].map(v => `<option value="${v}" ${v === f.pacing.cooldownMinutes ? 'selected' : ''}>${v}m</option>`).join('')}</select></div>
          <div class="row" style="padding:8px 12px"><div class="t"><b>Forced pause at max</b><span>Auto-lock briefly at red zone</span></div><select class="plain" id="pbrk">${[0, 5, 10, 15].map(v => `<option value="${v}" ${v === f.pacing.breakMinutes ? 'selected' : ''}>${v ? v + 'm break' : 'Off'}</option>`).join('')}</select></div>
        </div>
      </details>` : ''}
    </div>
    ${can('limit.days') ? `<div class="fld"><div class="lb">Days</div><div class="days">${[1, 2, 3, 4, 5, 6, 0].map(d => `<button type="button" data-d="${d}" aria-pressed="${f.days.includes(d)}" aria-label="${DAYS[d]}">${DAYS[d][0]}</button>`).join('')}</div></div>` : ''}
    ${can('limit.name') ? `<details class="adv"><summary>Name</summary><div class="input" style="margin-top:10px"><input id="lname" value="${esc(f.name)}" placeholder="${esc(f.sites[0] ? name(f.sites[0]) : 'Automatic')}" maxlength="40" style="font-size:14px"></div></details>` : ''}` : '<p class="lead" style="margin-top:16px">These sites will not open in any browser.</p>'}
    ${ed && level() !== 'off' ? `<p class="k" style="margin:14px 0 0">${esc(M()?.limitNote || `Less time applies now. More time or removing it follows your ${LEVEL[level()].t} commitment.`)}</p>` : ''}
    <div class="foot">${ed && can('limit.remove') ? '<button class="btn danger" id="del" style="margin-right:auto">Delete</button>' : ''}<button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="sv">${ed ? 'Save' : f.kind === 'block' ? 'Block' : 'Add limit'}</button></div>`);
    const sh = $('#sheet');
    $$('.seg', sh).forEach(sg => { lens(sg, $('[aria-pressed=true]', sg)); $$('button', sg).forEach(b => b.onclick = () => { f.kind = b.dataset.v; paint(); }); });
    const bindS = () => $$('[data-s]', sh).forEach(b => b.onclick = () => { f.sites.push(b.dataset.s); paint(); });
    bindS();
    $$('[data-rm]', sh).forEach(b => b.onclick = () => { const removed = f.sites.splice(+b.dataset.rm, 1)[0]; delete f.sublimits[removed]; paint(); });
    $$('[data-p]', sh).forEach(b => b.onclick = () => { f.mins = +b.dataset.p; paint(); });
    $$('[data-sub]', sh).forEach(sel => sel.onchange = () => { const d = sel.dataset.sub; if (sel.value) f.sublimits[d] = +sel.value; else delete f.sublimits[d]; });
    $$('[data-pace]', sh).forEach(b => b.onclick = () => { f.pacing = { ...PACING_PRESETS[b.dataset.pace] }; paint(); });
    const pg = $('#pgrace', sh); if (pg) pg.onchange = () => { f.pacing.graceMinutes = +pg.value; paint(); };
    const pr = $('#pramp', sh); if (pr) pr.onchange = () => { f.pacing.rampMinutes = +pr.value; paint(); };
    const pm = $('#pmult', sh); if (pm) pm.onchange = () => { f.pacing.maxMultiplier = +pm.value; paint(); };
    const pc = $('#pcool', sh); if (pc) pc.onchange = () => { f.pacing.cooldownMinutes = +pc.value; paint(); };
    const pb = $('#pbrk', sh); if (pb) pb.onchange = () => { f.pacing.breakMinutes = +pb.value; paint(); };
    $$('[data-d]', sh).forEach(b => b.onclick = () => { const d = +b.dataset.d; f.days = f.days.includes(d) ? f.days.filter(x => x !== d) : [...f.days, d]; b.setAttribute('aria-pressed', f.days.includes(d)); });
    const r = $('#mins'); if (r) r.oninput = () => { f.mins = +r.value; $('#mv').textContent = hm(f.mins); r.style.setProperty('--p', (f.mins - 5) / 235 * 100 + '%'); $$('[data-p]', sh).forEach(b => b.setAttribute('aria-pressed', +b.dataset.p === f.mins)); };
    const ln = $('#lname'); if (ln) ln.oninput = () => { f.name = ln.value; };
    const si = $('#site');
    const addTyped = () => { if (!si) return false; const d = normalizeDomain(si.value); if (d && !f.sites.includes(d)) { f.sites.push(d); paint(); return true; } if (si.value.trim()) shake($('#sbox')); return false; };
    if (si) {
      si.onkeydown = e => { if (e.key === 'Enter' || e.key === ',') { e.preventDefault(); addTyped(); } else if (e.key === 'Backspace' && !si.value && f.sites.length) { f.sites.pop(); paint(); } };
      si.oninput = () => { $('#sug').innerHTML = sugg(si.value.trim().toLowerCase()).map(d => `<button type="button" class="lg" data-s="${d}">${fav(d)}${esc(name(d))}</button>`).join(''); bindS(); };
    }
    $('#cx').onclick = () => closeSheet();
    const dl = $('#del'); if (dl) dl.onclick = () => { closeSheet(true); act({ type: 'limit.remove', id: l.id }, { ok: `${l.name} deleted` }); };
    $('#sv').onclick = async () => {
      if (si?.value.trim()) addTyped();
      if (!f.sites.length) { si?.focus(); return toast('Add at least one site'); }
      if (f.kind === 'time' && !f.days.length) return toast('Pick at least one day');
      closeSheet(true);
      if (f.kind === 'block') {
        for (const d of f.sites) if (!cfg().blocked.some(b => b.domain === d)) await api.command({ type: 'block.add', domain: d });
        toast(`${f.sites.length === 1 ? f.sites[0] : f.sites.length + ' sites'} blocked`); await refresh(); return go('blocked');
      }
      const cleanSub = {};
      for (const d of f.sites) if (f.sublimits[d] != null) cleanSub[d] = Math.min(f.mins, f.sublimits[d]);
      const nm = f.name.trim();
      if (!ed) return act({ type: 'limit.add', sites: f.sites, minutes: f.mins, days: f.days, name: nm || undefined, sublimits: cleanSub, pacing: f.pacing }, { ok: `${nm || name(f.sites[0])}: ${hm(f.mins)} a day` });
      const cmd = { type: 'limit.update', id: l.id };
      if (nm && nm !== l.name) cmd.name = nm;
      if (f.mins !== l.minutes) cmd.minutes = f.mins;
      if (f.sites.join() !== l.sites.join()) cmd.sites = f.sites;
      if ([...f.days].sort().join() !== [...l.days].sort().join()) cmd.days = f.days;
      if (JSON.stringify(cleanSub) !== JSON.stringify(l.sublimits || {})) cmd.sublimits = cleanSub;
      if (JSON.stringify(f.pacing) !== JSON.stringify(l.pacing || PACING_PRESETS.off)) cmd.pacing = f.pacing;
      if (Object.keys(cmd).length === 2) return;
      act(cmd, { ok: 'Saved' });
    };
  };
  paint();
}

function openBlock(b) {
  const w = b.window || { days: [1, 2, 3, 4, 5], from: '09:00', to: '17:00' };
  let sched = !!b.window;
  const paint = () => {
    openSheet(`<div style="display:flex;align-items:center;gap:12px">${fav(b.domain)}<h2>${esc(b.domain)}</h2></div>
    <div class="fld"><div class="lb">When</div>${seg('when', [['always', 'Always'], ['sched', 'On a schedule']], sched ? 'sched' : 'always', 'When')}</div>
    ${sched ? `<div class="fld"><div class="lb">Days</div><div class="days">${[1, 2, 3, 4, 5, 6, 0].map(d => `<button type="button" data-d="${d}" aria-pressed="${w.days.includes(d)}" aria-label="${DAYS[d]}">${DAYS[d][0]}</button>`).join('')}</div></div>
    <div class="fld"><div class="lb">Hours</div><div style="display:flex;gap:10px;align-items:center"><input type="time" class="plain" id="wf" value="${w.from}"> to <input type="time" class="plain" id="wt" value="${w.to}"></div></div>` : ''}
    <div class="foot"><button class="btn danger" id="del" style="margin-right:auto">Remove</button><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="sv">Save</button></div>`);
    const sh = $('#sheet');
    $$('.seg', sh).forEach(sg => { lens(sg, $('[aria-pressed=true]', sg)); $$('button', sg).forEach(x => x.onclick = () => { sched = x.dataset.v === 'sched'; paint(); }); });
    $$('[data-d]', sh).forEach(x => x.onclick = () => { const d = +x.dataset.d; w.days = w.days.includes(d) ? w.days.filter(y => y !== d) : [...w.days, d]; x.setAttribute('aria-pressed', w.days.includes(d)); });
    const wf = $('#wf'), wt = $('#wt'); if (wf) { wf.onchange = () => { w.from = wf.value; }; wt.onchange = () => { w.to = wt.value; }; }
    $('#cx').onclick = () => closeSheet();
    $('#del').onclick = () => { closeSheet(true); act({ type: 'block.remove', id: b.id }, { ok: `${b.domain} removed` }); };
    $('#sv').onclick = () => {
      if (sched && !w.days.length) return toast('Pick at least one day');
      closeSheet(true);
      act({ type: 'block.update', id: b.id, window: sched ? { days: w.days, from: w.from, to: w.to } : null }, { ok: 'Saved' });
    };
  };
  paint();
}

function openQuiet() {
  const q = { ...cfg().quiet };
  openSheet(`<h2>Quiet hours</h2><p class="lead">Every limited site is blocked between these times, every day.</p>
  <div class="fld"><div class="lb">From</div><input type="time" class="plain" id="qf" value="${q.from}" style="width:140px"></div>
  <div class="fld"><div class="lb">To</div><input type="time" class="plain" id="qt" value="${q.to}" style="width:140px"></div>
  <div class="foot"><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="sv">Save</button></div>`);
  $('#cx').onclick = () => closeSheet();
  $('#sv').onclick = () => { closeSheet(true); act({ type: 'quiet.set', on: true, from: $('#qf').value, to: $('#qt').value }, { ok: 'Quiet hours saved' }); };
}

const pwFields = (id, label, hint = '') => `<div class="fld"><label for="${id}">${label}</label><div class="input"><input id="${id}" type="password" autocomplete="new-password" spellcheck="false"></div><div class="input"><input id="${id}2" type="password" autocomplete="new-password" placeholder="Type it again" spellcheck="false"></div>${hint ? `<span class="k">${hint}</span>` : ''}<div class="err" id="${id}e"></div></div>`;
function readPw(id) {
  const a = $('#' + id)?.value || '', b = $('#' + id + '2')?.value || '', e = $('#' + id + 'e');
  if (a.length < 4) { e.textContent = 'At least 4 characters.'; shake($('#' + id).parentNode); return null; }
  if (a !== b) { e.textContent = 'The two don’t match.'; shake($('#' + id + '2').parentNode); return null; }
  e.textContent = ''; return a;
}
const levelOpts = cur => `<div class="opts">${Object.entries(LEVEL).map(([k, L]) => `<button type="button" class="opt lg" data-lv="${k}" aria-pressed="${cur === k}"><div><b>${L.t}</b><span>${L.d}</span></div><span class="lvl">${[1, 2, 3].map(n => `<i class="${n <= L.n ? 'f' : ''}"></i>`).join('')}</span></button>`).join('')}</div>`;

function openCommit() {
  const cm = cfg().commitment;
  let lv = level(), change = false;
  const paint = () => {
    const needPw = lv === 'firm' && (!cm.hasPassword || change), needG = lv === 'locked' && (!cm.hasGuardian || change);
    openSheet(`<h2>Commitment</h2><p class="lead">How hard it is to loosen a rule later. Tightening a rule is always immediate.</p><div style="margin-top:16px">${levelOpts(lv)}</div>
    ${needPw ? pwFields('np', 'Choose a password', 'You will need it to loosen a rule.') : ''}
    ${needG ? pwFields('ng', 'Guardian password', 'Hand the computer to someone you trust. They type it; you never see it.') : ''}
    ${lv !== 'off' && !change && ((lv === 'firm' && cm.hasPassword) || (lv === 'locked' && cm.hasGuardian)) ? `<button type="button" class="k" id="chg" style="margin-top:14px;color:var(--ac)">Change the ${lv === 'locked' ? 'guardian ' : ''}password</button>` : ''}
    <div class="foot"><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="sv">Save</button></div>`);
    $$('[data-lv]', $('#sheet')).forEach(b => b.onclick = () => { lv = b.dataset.lv; change = false; paint(); });
    const c = $('#chg'); if (c) c.onclick = () => { change = true; paint(); };
    $('#cx').onclick = () => closeSheet();
    $('#sv').onclick = async () => {
      const cmd = { type: 'commit.set', level: lv };
      if (needPw) { const p = readPw('np'); if (!p) return; cmd.newPassword = p; }
      if (needG) { const p = readPw('ng'); if (!p) return; cmd.newGuardian = p; }
      if (lv === level() && !cmd.newPassword && !cmd.newGuardian) return closeSheet(true);
      closeSheet(true);
      act(cmd, { quiet: true });
    };
  };
  paint();
}

function openRelay() {
  openSheet(`<h2>Connect through GitHub</h2><p class="lead">So your phone reaches this computer from anywhere. Free; takes two minutes.</p>
  <ol style="margin:14px 0 0;padding-left:20px;line-height:1.75;color:var(--ink2)">
   <li><a href="https://github.com/new" target="_blank" rel="noopener">Create a private repository</a>, for example <b>shomer-sync</b>.</li>
   <li><a href="https://github.com/settings/personal-access-tokens/new" target="_blank" rel="noopener">Create a fine-grained token</a> for only that repository, with <b>Contents: Read and write</b>.</li>
   <li>Paste both here.</li></ol>
  <div class="fld"><label for="ghr">Repository</label><div class="input"><input id="ghr" placeholder="your-name/shomer-sync" autocomplete="off" spellcheck="false" autocapitalize="off"></div></div>
  <div class="fld"><label for="ght">Token</label><div class="input"><input id="ght" type="password" placeholder="github_pat_…" autocomplete="off" spellcheck="false"></div><span class="k">Stored on this computer and on your paired phone. GitHub sees only encrypted notes.</span><div class="err" id="ghe"></div></div>
  <div class="foot"><button class="btn sec" id="cx">Cancel</button><button class="btn pri" id="sv">Connect</button></div>`);
  $('#cx').onclick = () => closeSheet();
  $('#sv').onclick = async () => {
    $('#sv').disabled = true; $('#sv').textContent = 'Checking…';
    const r = await api.command({ type: 'sync.set', github: { repo: $('#ghr').value.trim().replace(/^https:\/\/github\.com\//, '').replace(/\.git$/, ''), token: $('#ght').value.trim() } });
    $('#sv').disabled = false; $('#sv').textContent = 'Connect';
    if (r.status !== 'applied') { $('#ghe').textContent = r.error || 'That did not work.'; return shake($('#sheet')); }
    closeSheet(true); toast('Connected to GitHub'); refresh();
  };
}

async function openPair() {
  const p = await api.pair();
  if (!p || !p.link) return toast(p?.error || 'Could not make a pairing code.');
  openSheet(`<h2>Pair a phone</h2>
  <div style="display:flex;gap:20px;align-items:center;flex-wrap:wrap;margin-top:14px"><div class="qr">${toSVG(p.link)}</div>
  <ol style="flex:1;min-width:200px;margin:0;padding-left:18px;line-height:1.8;color:var(--ink2)"><li>Point the phone's camera at the code and open the link.</li><li>Add Shomer to the home screen: Share › Add to Home Screen on iPhone, ⋮ › Install app on Android.</li><li>It shows up here under Phone.</li></ol></div>
  <p class="k" style="margin:16px 0 6px">${p.demo ? 'Demo: this opens the phone demo.' : 'The code holds this computer’s pairing key. Only show it to your own phone.'} ${p.relay ? 'Works anywhere through GitHub.' : p.lan ? 'Works while the phone is on the same Wi-Fi.' : ''}</p>
  <div class="code" id="plink">${esc(p.link)}</div>
  <div class="foot"><button class="btn sec" id="cp">${ico('copy', 16)} Copy link</button><button class="btn pri" id="cx">Done</button></div>`);
  $('#cx').onclick = () => closeSheet();
  $('#cp').onclick = async () => { try { await navigator.clipboard.writeText(p.link); toast('Link copied'); } catch { toast('Select the link and copy it'); } };
}

// ---------- first-time setup
function onboard() {
  onboard.live = () => { if (o.step === 4 && document.body.contains(wrap)) { const n = $('#oname', wrap)?.value; paint(); if (n != null) $('#oname', wrap).value = n; } };
  const o = { step: 0, picks: {}, mins: 30, adult: false, quiet: false, level: 'off', name: cfg().deviceName === 'This computer' ? '' : cfg().deviceName, pw: null, gpw: null };
  const N = 5;
  const wrap = document.createElement('div'); wrap.className = 'welcome'; document.body.appendChild(wrap);
  const paint = () => {
    const st = o.step; let b = '';
    if (st === 0) b = `<div style="text-align:center;padding:14px 0 4px">${mark(84, { cls: 'ac', open: true, animated: true })}<h2 style="font-size:28px;margin:10px 0 8px">Welcome to Shomer</h2><p class="lead" style="max-width:380px;margin:0 auto">Daily time limits for websites, in every browser. Block what you never want to see.</p></div>`;
    if (st === 1) {
      const picks = Object.entries(o.picks);
      b = `<h2>Pick sites</h2><p class="lead">Nothing is chosen for you. Tap once to limit, twice to block.</p>
      <div class="sug" style="margin-top:14px">${[...new Set([...POPULAR, ...Object.keys(o.picks)])].map(d => { const p = o.picks[d]; return `<button type="button" class="lg" data-pk="${d}" aria-pressed="${!!p}">${fav(d)}${esc(name(d))}${p ? ` · ${p === 'block' ? 'Block' : 'Limit'}` : ''}</button>`; }).join('')}</div>
      <div class="input" style="margin-top:12px"><input id="own" placeholder="Another site, like example.com" autocomplete="off" spellcheck="false" autocapitalize="off"></div>
      ${picks.some(([, p]) => p === 'limit') ? `<div class="fld"><div class="lb">Time per day for each limited site</div>${seg('omins', [[15, '15m'], [30, '30m'], [45, '45m'], [60, '1h'], [90, '1h 30m']], o.mins, 'Minutes')}</div>` : ''}
      <p class="k" style="margin:12px 0 0">${picks.filter(([, p]) => p === 'limit').length} limited · ${picks.filter(([, p]) => p === 'block').length} blocked. You can change all of this later.</p>`;
    }
    if (st === 2) b = `<h2>Extras</h2><p class="lead">Both optional.</p><div class="rows glass" style="margin-top:14px">
      <div class="row"><div class="t"><b>Adult filter</b><span>Adult sites don't load and SafeSearch stays on</span></div>${toggle('oadult', o.adult, 'Adult filter')}</div>
      <div class="row"><div class="t"><b>Quiet hours</b><span>Limited sites are blocked from 11 PM to 7 AM</span></div>${toggle('oquiet', o.quiet, 'Quiet hours')}</div></div>`;
    if (st === 3) b = `<h2>How firm should it be?</h2><p class="lead">This decides how hard it is to loosen a rule later. Tightening is always free.</p><div style="margin-top:14px">${levelOpts(o.level)}</div>
      ${o.level === 'firm' ? pwFields('np', 'Choose a password', 'You will need it to loosen a rule.') : ''}
      ${o.level === 'locked' ? pwFields('ng', 'Guardian password', 'Hand the computer to someone you trust. They type it; you never see it.') : ''}`;
    if (st === 4) b = `<h2>Last check</h2><p class="lead">Shomer runs in the background, even when this window is closed.</p>
      <div style="margin-top:12px"><div class="check"><span class="ok">${ico('check', 20)}</span><div><b>Blocking service</b><div class="k">${api.demo ? 'Demo: nothing is blocked on this computer' : 'Running'}</div></div></div>
      <div class="check"><span class="${D.agent.connected ? 'ok' : 'no'}">${ico(D.agent.connected ? 'check' : 'clock', 20)}</span><div><b>Time counting</b><div class="k">${D.agent.connected ? 'Connected' : D.platform === 'win' ? 'Starting… it connects within a few seconds of signing in.' : 'Starting… If macOS asks whether Shomer may control your browser, choose Allow.'}</div></div></div></div>
      <div class="fld"><label for="oname">Name this computer</label><div class="input"><input id="oname" value="${esc(o.name)}" placeholder="${D.platform === 'win' ? 'My PC' : 'My Mac'}" maxlength="40"></div></div><div class="err" id="oerr"></div>`;
    wrap.innerHTML = `<div class="sheet" role="dialog" aria-modal="true" aria-label="Set up Shomer">${b}<div class="foot">${st > 0 ? '<button class="btn sec" id="bk">Back</button>' : ''}<button class="btn pri" id="nx">${st === 0 ? 'Get started' : st === N - 1 ? 'Turn on Shomer' : 'Continue'}</button></div><div class="steps">${[...Array(N)].map((_, i) => `<i class="${i === st ? 'on' : ''}"></i>`).join('')}</div></div>`;
    $$('[data-pk]', wrap).forEach(x => x.onclick = () => { const d = x.dataset.pk, p = o.picks[d]; if (!p) o.picks[d] = 'limit'; else if (p === 'limit') o.picks[d] = 'block'; else delete o.picks[d]; paint(); });
    const own = $('#own', wrap); if (own) own.onkeydown = e => { if (e.key === 'Enter') { const d = normalizeDomain(own.value); if (d) { o.picks[d] = 'limit'; paint(); $('#own', wrap).focus(); } else shake(own.parentNode); } };
    $$('.seg', wrap).forEach(sg => { lens(sg, $('[aria-pressed=true]', sg)); $$('button', sg).forEach(x => x.onclick = () => { o.mins = +x.dataset.v; $$('button', sg).forEach(y => y.setAttribute('aria-pressed', y === x)); lens(sg, x); }); });
    $$('.tg', wrap).forEach(t => t.onclick = () => { const on = t.getAttribute('aria-checked') !== 'true'; t.setAttribute('aria-checked', on); if (t.id === 'oadult') o.adult = on; else o.quiet = on; });
    $$('[data-lv]', wrap).forEach(x => x.onclick = () => { o.level = x.dataset.lv; paint(); });
    const bk = $('#bk', wrap); if (bk) bk.onclick = () => { o.step--; paint(); };
    $('#nx', wrap).onclick = async () => {
      if (st === 1 && own?.value.trim()) { const d = normalizeDomain(own.value); if (d) o.picks[d] = 'limit'; }
      if (st === 3) {
        o.pw = o.gpw = null;
        if (o.level === 'firm') { o.pw = readPw('np'); if (!o.pw) return; }
        if (o.level === 'locked') { o.gpw = readPw('ng'); if (!o.gpw) return; }
      }
      if (st < N - 1) { o.step++; return paint(); }
      const picks = Object.entries(o.picks);
      const cmd = {
        type: 'setup.finish', deviceName: $('#oname', wrap).value.trim() || (D.platform === 'win' ? 'My PC' : 'My Mac'),
        limits: picks.filter(([, p]) => p === 'limit').map(([d]) => ({ sites: [d], minutes: o.mins })),
        blocked: picks.filter(([, p]) => p === 'block').map(([d]) => d), adult: o.adult, level: o.level,
      };
      if (o.pw) cmd.newPassword = o.pw;
      if (o.gpw) cmd.newGuardian = o.gpw;
      $('#nx', wrap).disabled = true; $('#nx', wrap).textContent = 'Turning on…';
      const r = await api.command(cmd);
      if (r.status !== 'applied') { $('#nx', wrap).disabled = false; $('#nx', wrap).textContent = 'Turn on Shomer'; $('#oerr', wrap).textContent = r.error || 'That did not work.'; return; }
      if (o.quiet) await api.command({ type: 'quiet.set', on: true, from: '23:00', to: '07:00' });
      await refresh(true);
      wrap.style.transition = 'opacity .35s'; wrap.style.opacity = '0';
      setTimeout(() => wrap.remove(), 360);
      const nl = cmd.limits.length, nb = cmd.blocked.length;
      const sub = [nl && `${nl} limit${nl > 1 ? 's' : ''}`, nb && `${nb} blocked`, o.adult && 'adult filter', o.level !== 'off' && `${LEVEL[o.level].t} commitment`].filter(Boolean).join(' · ') || 'Add limits any time';
      await lockMoment(true, 'Shomer is on', sub, { size: 132, hold: 800 });
      start();
    };
  };
  paint();
}

// ---------- live updates
async function refresh(force = false) {
  let d;
  try { d = await api.state(); } catch (e) { if (e.auth) return gate(e.message); return; }
  if (!d || !d.config) return;
  const was = prev;
  D = d; setIconSource(api.icon);
  prev = { level: d.config.commitment.level, focus: !!d.state.focus, setup: d.config.setupDone };
  if (!started) { if (was && was.agent !== d.agent.connected) onboard.live?.(); prev.agent = d.agent.connected; return; }
  render(force);
  // lock and unlock moments, wherever the change came from (this window, the phone, a waiting change)
  if (was && was.setup && prev.setup) {
    const rank = { off: 0, firm: 1, locked: 2 };
    if (rank[prev.level] > rank[was.level]) lockMoment(true, `${LEVEL[prev.level].t} commitment`, LEVEL[prev.level].s);
    else if (rank[prev.level] < rank[was.level]) lockMoment(false, prev.level === 'off' ? 'Commitment off' : `${LEVEL[prev.level].t} commitment`, prev.level === 'off' ? 'Changes apply right away' : LEVEL[prev.level].s);
    else if (prev.focus && !was.focus) lockMoment(true, 'Focus', `Until ${timeOf(d.state.focus.end)}${d.state.focus.from !== 'This computer' ? ' · from ' + d.state.focus.from : ''}`);
    else if (!prev.focus && was.focus) lockMoment(false, 'Focus is over', '');
  }
}
let started = false;
function start() {
  started = true;
  const app = $('#app'); app.hidden = false;
  renderShell(); render(true);
  requestAnimationFrame(() => requestAnimationFrame(() => app.classList.remove('pre')));
}
setInterval(() => { if (document.visibilityState === 'visible') refresh(); }, 2000);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') refresh(); });
setInterval(() => {
  if (!D?.state.focus) return;
  const left = D.state.focus.end - Date.now();
  $$('.fleft').forEach(e => { e.textContent = clock(left); });
}, 1000);

function gate(msg) {
  document.body.innerHTML = `<div class="gate"><div>${mark(64, { cls: 'ac' })}<h2 style="margin:14px 0 0">Open Shomer from its app</h2><p class="k">${esc(msg || 'This page needs the key the Shomer app passes to it. Open Shomer from Applications or the Start menu, or run “shomer open” in a terminal.')}</p></div></div>`;
}

// ---------- boot
(async () => {
  glassLight();
  api = await connect().catch(() => null);
  if (!api) return gate();
  if (api.demo) document.title = 'Shomer demo';
  await refresh();
  if (!D) return gate('Shomer’s service is not answering. Run “shomer doctor” in a terminal.');
  const h = location.hash.slice(1);
  if (NAV.some(n => n[0] === h)) S.view = h;
  if (!D.config.setupDone) onboard(); else start();
})();
