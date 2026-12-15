// The brain, shared by the service and the web demo: counts time from the agent's samples, applies commands under the commitment rules,
// runs waiting changes when they are due, and keeps the hosts file and browser policies in step.

import { normalizeConfig, publicConfig, defaultConfig, newId } from './model.js';
import { validate, classify, gate, describe, apply } from './commands.js';
import { computeState, blockFor, limitsFor, blockedList, pacingStats } from './rules.js';
import { emptyUsage, addUsage, prune, history, siteHistory, heat, topSites } from './usage.js';
import { newSecret, checkPassword } from './crypto.js';
import { checkProof } from './remote.js';
import { hostOf, matches, isShortsURL } from './domains.js';
import { lastDays } from './clock.js';

const VERSION = '1.0.0';
const SAMPLE_FRESH_MS = 15000;
const IDLE_LIMIT_S = 120;
const LOCKOUT = { tries: 5, windowMs: 10 * 6e4, forMs: 10 * 6e4 };

/** The limit the live timer shows for the site in front: the tighter of its limit and its sub-limit. */
function liveSession(st, s, counting, sessions = new Map(), now = Date.now()) {
  if (!s || !s.host) return null;
  const lim = st.limits.find(l => l.applies && l.sites.some(d => matches(s.host, d)));
  if (!lim || ['off', 'quiet', 'focus', 'cooldown'].includes(lim.status)) return null;
  const site = lim.sites.find(d => matches(s.host, d));
  const sl = (lim.sublimits || []).find(x => x.domain === site);
  const t = sl && sl.leftSec < lim.leftSec ? sl : lim;
  return { id: lim.id, name: t === sl ? sl.domain : lim.name, group: lim.name, kind: 'site', site, sub: t === sl ? sl.domain : null,
    usedSec: t.usedSec, allowedSec: t.allowedSec, leftSec: t.leftSec, status: t.status, counting, sittingStart: (sessions.get(lim.id)?.sessionSec || 0) > 0 ? now - sessions.get(lim.id).sessionSec * 1000 : null, multiplier: lim.pacing?.enabled ? lim.pacing.multiplier : 1 };
}

export class Engine {
  // store: {read(name, fallback), write(name, value)} for 'config', 'usage' and 'events'. Files on the
  // computer, memory in the web demo. enforcer: {apply(rules)}, or nothing in the demo.
  constructor({ store, enforcer = { apply: async () => ({}) }, now = () => Date.now(), log = () => {}, platform = 'mac' }) {
    Object.assign(this, { store, enforcer, now, log, platform });
    this.sample = null;          // last report from the agent
    this.notes = [];             // notifications waiting for the agent to show
    this.seen = new Map();       // envelope ids from phones, to refuse replays
    this.fails = [];             // wrong password times
    this.prevStatus = new Map();
    this.sessions = new Map();   // limitId -> { sessionSec, cooldownUntil }
    this.lastEnforced = null; this.lastEnforceAt = 0; this.lastTick = 0;
    this.usageDirty = false; this.lastUsageSave = 0;
    this.listeners = new Set();
    this.extMedia = false;      // Windows: the service checks for video playback itself
  }

  runtime() {
    return { sessions: Object.fromEntries(this.sessions) };
  }

  load() {
    this.config = normalizeConfig(this.store.read('config', defaultConfig));
    this.usage = this.store.read('usage', emptyUsage);
    if (!this.usage.days) this.usage = emptyUsage();
    this.events = this.store.read('events', () => []);
    const st = computeState(this.config, this.usage, this.now(), this.runtime());
    for (const l of st.limits) this.prevStatus.set(l.id, l.status);
    return this;
  }

  saveConfig() { this.store.write('config', this.config); this.changed(); }
  saveUsage(force = false) {
    const now = this.now();
    if (!this.usageDirty || (!force && now - this.lastUsageSave < 30000)) return;
    prune(this.usage, now, this.config.resetHour);
    this.store.write('usage', this.usage);
    this.usageDirty = false; this.lastUsageSave = now;
  }
  saveEvents() { this.store.write('events', this.events.slice(0, 300)); }
  changed() { for (const f of this.listeners) try { f(); } catch {} }
  onChange(f) { this.listeners.add(f); return () => this.listeners.delete(f); }

  event(kind, text, extra = {}) {
    this.events.unshift({ t: this.now(), kind, text, ...extra });
    if (this.events.length > 300) this.events.length = 300;
    this.saveEvents();
  }
  note(text) { this.notes.push(text); if (this.notes.length > 10) this.notes.shift(); }

  // ---------- the agent reports what is in front every few seconds
  report(s) {
    const now = this.now();
    const host = hostOf(s.url || '');
    this.sample = { url: s.url || null, host, app: String(s.app || '').slice(0, 60), idle: Number(s.idle) || 0, media: !!s.media, at: now };
    const st = computeState(this.config, this.usage, now, this.runtime());
    const why = this.config.setupDone ? blockFor(st, host) : null;
    if (why) {
      const last = this.events.find(e => e.kind === 'blocked' && e.host === why.domain);
      if (!last || now - last.t > 60000) this.event('blocked', why.domain, { host: why.domain, reason: why.reason });
    }
    const notes = this.notes; this.notes = [];
    if (!why && host && this.config.blockShorts !== false && isShortsURL(s.url || '')) {
      return { block: null, redirect: 'https://www.youtube.com/', notes };
    }
    return { block: why, notes };
  }

  /** Read-only check for /blocked to know whether the active block has lifted (without logging visits). */
  statusFor(domain) {
    if (!this.config.setupDone) return { blocked: false };
    const st = computeState(this.config, this.usage, this.now(), this.runtime());
    const why = blockFor(st, hostOf(domain || ''));
    return why ? { blocked: true, reason: why.reason, until: why.until || 0 } : { blocked: false };
  }

  // ---------- once a second or so
  async tick() {
    const now = this.now();
    const dt = this.lastTick ? Math.min(10000, Math.max(0, now - this.lastTick)) / 1000 : 0;
    this.lastTick = now;
    const c = this.config;
    let st = computeState(c, this.usage, now, this.runtime());

    const s = this.sample;
    const active = c.setupDone && dt > 0 && s && s.host && now - s.at < SAMPLE_FRESH_MS && (s.idle < IDLE_LIMIT_S || s.media || this.extMedia) && !blockFor(st, s.host);
    const activeIds = active ? new Set(limitsFor(c, s.host)) : new Set();

    if (c.setupDone && dt > 0) {
      for (const l of c.limits) {
        const p = l.pacing;
        if (!p?.enabled) { this.sessions.delete(l.id); continue; }
        let sess = this.sessions.get(l.id);
        if (!sess) { sess = { sessionSec: 0, cooldownUntil: null }; this.sessions.set(l.id, sess); }
        if (sess.cooldownUntil && sess.cooldownUntil <= now) sess.cooldownUntil = null;
        if (activeIds.has(l.id)) {
          const stat = pacingStats(p, sess.sessionSec, sess.cooldownUntil, now);
          const mult = stat.multiplier;
          sess.sessionSec += dt;
          if (p.breakMinutes > 0 && sess.sessionSec >= (p.graceMinutes + p.rampMinutes) * 60 && !sess.cooldownUntil) {
            sess.cooldownUntil = now + p.breakMinutes * 6e4;
            sess.sessionSec = 0;
            this.event('cooldown', `${l.name}: ${p.breakMinutes}m break started`, { limitId: l.id });
            this.note(`${l.name}: ${p.breakMinutes}m break after a long session`);
          }
          const site = l.sites.find(d => matches(s.host, d));
          addUsage(this.usage, { now, resetHour: c.resetHour, site: null, limitIds: [l.id], seconds: dt * mult, countHour: false });
          if (site) addUsage(this.usage, { now, resetHour: c.resetHour, site, limitIds: [], seconds: dt, countHour: true });
          this.usageDirty = true;
        } else {
          const rate = (p.graceMinutes + p.rampMinutes) / Math.max(1, p.cooldownMinutes);
          sess.sessionSec = Math.max(0, sess.sessionSec - dt * rate);
        }
      }
      // Limits without pacing count normal 1x usage
      if (activeIds.size) {
        const plainIds = [...activeIds].filter(id => !c.limits.find(x => x.id === id)?.pacing?.enabled);
        if (plainIds.length) {
          const site = c.limits.filter(x => plainIds.includes(x.id)).flatMap(l => l.sites).find(d => matches(s.host, d));
          addUsage(this.usage, { now, resetHour: c.resetHour, site, limitIds: plainIds, seconds: dt });
          this.usageDirty = true;
        }
        st = computeState(c, this.usage, now, this.runtime());
      }
    }

    // changes that were waiting out their delay
    const due = c.pending.filter(p => p.applyAt <= now);
    if (due.length) {
      for (const p of due) {
        try {
          const cmd = validate(this.config, { ...p.cmd, newPassword: p.cmd.newPassword ? 'x'.repeat(4) : undefined, newGuardian: p.cmd.newGuardian ? 'x'.repeat(4) : undefined });
          this.config = apply(this.config, cmd, { now, from: p.from, secrets: p.secrets || {} });
          this.event('applied', p.summary, { from: p.from });
          this.note(`Done: ${p.summary}`);
        } catch (e) { this.event('change', `Skipped: ${p.summary} (${e.message})`); }
        this.config.pending = this.config.pending.filter(x => x.id !== p.id);
      }
      this.saveConfig();
      st = computeState(this.config, this.usage, now, this.runtime());
    }
    if (this.config.focus && this.config.focus.end <= now) {
      this.config.focus = null; this.saveConfig(); this.event('change', 'Focus finished'); this.note('Focus is done');
    }

    // limits that just ran low or ran out
    for (const l of st.limits) {
      const prev = this.prevStatus.get(l.id);
      if (prev !== l.status) {
        if (l.status === 'low' && prev === 'ok') this.note(`${l.name}: ${Math.ceil(l.leftSec / 60)} minutes left today`);
        if (l.status === 'off' && (prev === 'ok' || prev === 'low')) { this.event('limit', `${l.name} reached its limit`, { limitId: l.id }); this.note(`${l.name} is done for today`); }
        this.prevStatus.set(l.id, l.status);
      }
    }

    await this.enforce(st);
    this.saveUsage();
    for (const [id, ts] of this.seen) if (now - ts > 20 * 6e4) this.seen.delete(id);
    return st;
  }

  rules(st) {
    const c = this.config;
    if (!c.setupDone) return { blocked: [], adult: false, privateWindows: false, guard: false, ruleCount: 0 };
    return { blocked: blockedList(st), adult: c.adult.on, privateWindows: c.privateWindows, guard: c.commitment.level !== 'off', ruleCount: c.limits.length + c.blocked.length };
  }

  async enforce(st, force = false) {
    const r = this.rules(st || computeState(this.config, this.usage, this.now(), this.runtime()));
    const key = JSON.stringify(r), now = this.now();
    if (!force && key === this.lastEnforced && now - this.lastEnforceAt < 60000) return false;
    this.lastEnforced = key; this.lastEnforceAt = now;
    const res = await this.enforcer.apply(r);
    if (res.hosts || res.policies) this.log('enforced', r.blocked.length, 'blocked', res);
    return res.hosts || res.policies;
  }

  lockedOut() {
    const now = this.now();
    this.fails = this.fails.filter(t => now - t < LOCKOUT.windowMs);
    return this.fails.length >= LOCKOUT.tries ? this.fails[this.fails.length - 1] + LOCKOUT.forMs : 0;
  }

  /**
   * Apply a change. opts: {from, password, remote: {body, proof}}.
   * Returns {status: applied | pending | needs_auth | wrong_password | locked_out | error, ...}
   */
  async submit(raw, opts = {}) {
    const now = this.now();
    const from = opts.from || 'This computer';
    let c;
    try { c = validate(this.config, raw, { now }); } catch (e) { return { status: 'error', error: e.message }; }
    if (opts.remote && (raw.newPassword || raw.newGuardian)) return { status: 'error', error: 'Passwords can only be set on the computer.' };
    const secrets = {};
    for (const [k, name] of [['newPassword', 'password'], ['newGuardian', 'guardian']]) {
      if (raw[k] === undefined) continue;
      if (typeof raw[k] !== 'string' || raw[k].length < 4) return { status: 'error', error: 'Passwords need at least 4 characters.' };
      secrets[name] = await newSecret(raw[k]);
    }
    const summary = describe(this.config, c);
    const kind = c.type === 'setup.finish' ? 'neutral' : classify(this.config, c);

    if (kind === 'loosen') {
      const g = gate(this.config);
      if (g.auth) {
        const until = this.lockedOut();
        if (until) return { status: 'locked_out', until, summary };
        const secret = this.config.commitment[g.auth];
        const tried = opts.remote ? !!opts.remote.proof : !!opts.password;
        const ok = opts.remote ? await checkProof(secret, opts.remote.body, opts.remote.proof) : await checkPassword(secret, opts.password);
        if (!ok) {
          if (tried) this.fails.push(now);
          return { status: tried ? 'wrong_password' : 'needs_auth', auth: g.auth, delayMs: g.delayMs, summary };
        }
        this.fails = [];
      }
      if (g.delayMs > 0) {
        const p = { id: newId('p'), cmd: c, secrets, applyAt: now + g.delayMs, createdAt: now, from, summary };
        this.config.pending.push(p);
        this.saveConfig();
        this.event('pending', summary, { from, applyAt: p.applyAt });
        return { status: 'pending', id: p.id, applyAt: p.applyAt, summary };
      }
    }
    this.config = apply(this.config, c, { now, from, secrets });
    this.saveConfig();
    this.event(opts.remote ? 'remote' : 'change', summary, { from });
    await this.enforce(null, true);
    return { status: 'applied', summary };
  }

  uninstallAllowed() {
    return this.config.commitment.level === 'off' || (this.config.uninstallUntil || 0) > this.now();
  }

  /** Everything a screen needs, without secrets. */
  snapshot({ events = 100 } = {}) {
    const now = this.now(), c = this.config, reset = c.resetHour;
    const st = computeState(c, this.usage, now, this.runtime());
    const s = this.sample;
    const counting = !!s && !!s.host && (s.idle < IDLE_LIMIT_S || s.media || this.extMedia);
    const live = s && now - s.at < SAMPLE_FRESH_MS ? { host: s.host, app: s.app, limitIds: limitsFor(c, s.host), counting, session: liveSession(st, s, counting, this.sessions, now) } : null;
    const today = this.usage.days[st.day]?.sites || {};
    const limitedSites = new Set(c.limits.flatMap(l => l.sites));
    return {
      version: VERSION, now, platform: this.platform,
      config: publicConfig(c),
      state: { day: st.day, nextReset: st.nextReset, focus: st.focus, quiet: st.quiet, limits: st.limits, blocked: [...st.blocked].map(([domain, w]) => ({ domain, ...w })) },
      days: lastDays(now, 28, reset),
      history: Object.fromEntries(c.limits.map(l => [l.id, history(this.usage, l.id, now, reset, 28)])),
      siteHistory: siteHistory(this.usage, c.limits.flatMap(l => l.sites), now, reset, 28),
      heat: heat(this.usage, now, reset), top: topSites(this.usage, now, reset, 7),
      events: this.events.slice(0, events), pending: c.pending.map(({ secrets, cmd, ...p }) => ({ ...p, type: cmd.type })),
      live, agent: { connected: !!s && now - s.at < 30000 },
      entertainment: { usedSec: Math.round(Object.entries(today).filter(([d]) => limitedSites.has(d)).reduce((a, [, v]) => a + v, 0)), counting: !!live?.session?.counting,
        history: lastDays(now, 28, reset).map(k => Math.round(Object.entries(this.usage.days[k]?.sites || {}).filter(([d]) => limitedSites.has(d)).reduce((a, [, v]) => a + v, 0) / 60)) },
      uninstallAllowed: this.uninstallAllowed(),
    };
  }
}
