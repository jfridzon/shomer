// What is blocked right now, and why. One function, used by the service to enforce
// and by every screen to explain.

import { dayKey, weekday, nextReset, inWindow, windowEnd } from './clock.js';
import { matches, siteName } from './domains.js';
import { defaultPacing } from './model.js';

/** Seconds used today per limit id. */
export function usedToday(usage, config, now) {
  const day = usage?.days?.[dayKey(now, config.resetHour)];
  return day?.limits || {};
}

/** Seconds used today per site domain. */
export function usedSitesToday(usage, config, now) {
  const day = usage?.days?.[dayKey(now, config.resetHour)];
  return day?.sites || {};
}

/**
 * Continuous session burn-rate multiplier for a limit.
 * Green (1.0x) inside graceMinutes, smoothly ramps through amber, hits maxMultiplier (red) after grace + ramp.
 */
export function pacingStats(pacing, sessionSec = 0, cooldownUntil = null, now = Date.now()) {
  const p = pacing || defaultPacing();
  if (!p.enabled) {
    return { ...p, sessionSec: 0, multiplier: 1, zone: 'green', cooldownUntil: null };
  }
  if (cooldownUntil && cooldownUntil > now) {
    return { ...p, sessionSec: Math.round(sessionSec), multiplier: p.maxMultiplier, zone: 'red', cooldownUntil };
  }
  const graceSec = p.graceMinutes * 60;
  const rampSec = p.rampMinutes * 60;
  let multiplier = 1;
  let zone = 'green';
  if (sessionSec > graceSec) {
    const progress = rampSec > 0 ? Math.min(1, (sessionSec - graceSec) / rampSec) : 1;
    multiplier = 1 + (p.maxMultiplier - 1) * progress;
    zone = progress >= 1 ? 'red' : 'amber';
  }
  return {
    ...p,
    sessionSec: Math.round(sessionSec),
    multiplier: Math.round(multiplier * 100) / 100,
    zone,
    cooldownUntil: null,
  };
}

export function computeState(config, usage, now = Date.now(), runtime = {}) {
  const reset = config.resetHour;
  const today = dayKey(now, reset), wd = weekday(now, reset);
  const used = usedToday(usage, config, now);
  const siteUsed = usedSitesToday(usage, config, now);
  const sessions = runtime.sessions || {};
  const focus = config.focus && config.focus.end > now ? config.focus : null;
  const quiet = config.quiet.on && inWindow(now, { from: config.quiet.from, to: config.quiet.to }) ? { until: windowEnd(now, config.quiet) } : null;
  const blocked = new Map(); // domain -> {reason, until, label, ...extra}
  const put = (d, reason, until, label, extra = {}) => { if (!blocked.has(d)) blocked.set(d, { reason, until, label, ...extra }); };

  const limits = config.limits.map(l => {
    const bonus = config.bonus.filter(b => b.limitId === l.id && b.day === today).reduce((a, b) => a + b.minutes, 0);
    const allowed = (l.minutes + bonus) * 60;
    const usedSec = used[l.id] || 0;
    const applies = l.days.includes(wd);
    const sess = sessions[l.id] || {};
    const pacing = pacingStats(l.pacing, sess.sessionSec || 0, sess.cooldownUntil || null, now);
    const cooling = !!(pacing.cooldownUntil && pacing.cooldownUntil > now);

    let status = !applies ? 'free' : usedSec >= allowed ? 'off' : cooling ? 'cooldown' : allowed - usedSec <= 300 ? 'low' : 'ok';
    if (focus) status = 'focus';
    else if (quiet) status = 'quiet';

    const subs = l.sublimits || {};
    const sublimits = l.sites.filter(d => subs[d] != null).map(d => {
      const m = subs[d];
      const subAllowed = m * 60;
      const subUsed = siteUsed[d] || 0;
      const subStatus = !applies ? 'free' : focus ? 'focus' : quiet ? 'quiet' : subUsed >= subAllowed ? 'off' : cooling ? 'cooldown' : subAllowed - subUsed <= 180 ? 'low' : 'ok';
      return { domain: d, minutes: m, allowedSec: subAllowed, usedSec: subUsed, leftSec: Math.max(0, subAllowed - subUsed), status: subStatus };
    });

    return { id: l.id, name: l.name, sites: l.sites, minutes: l.minutes, days: l.days, bonus, allowedSec: allowed, usedSec, leftSec: Math.max(0, allowed - usedSec), applies, status, sublimits, pacing };
  });

  for (const l of limits) {
    const extra = {
      usedMin: Math.round(l.usedSec / 60),
      allowMin: Math.round(l.allowedSec / 60),
      mult: l.pacing?.enabled ? l.pacing.multiplier : undefined,
      sessMin: l.pacing?.enabled ? Math.round(l.pacing.sessionSec / 60) : undefined,
    };
    if (l.status === 'off') l.sites.forEach(s => put(s, 'limit', nextReset(now, reset), l.name, extra));
    else if (l.status === 'focus') l.sites.forEach(s => put(s, 'focus', focus.end, l.name, extra));
    else if (l.status === 'quiet') l.sites.forEach(s => put(s, 'quiet', quiet.until, l.name, extra));
    else if (l.status === 'cooldown') l.sites.forEach(s => put(s, 'cooldown', l.pacing.cooldownUntil, l.name, extra));
    for (const sub of l.sublimits) {
      if (sub.status === 'off') {
        put(sub.domain, 'sublimit', nextReset(now, reset), `${l.name} · ${siteName(sub.domain)}`, {
          usedMin: Math.round(sub.usedSec / 60),
          allowMin: Math.round(sub.allowedSec / 60),
          mult: extra.mult,
          sessMin: extra.sessMin,
        });
      }
    }
  }
  for (const b of config.blocked) {
    if (!b.on) continue;
    if (!b.window) put(b.domain, 'always', null, b.domain);
    else if (inWindow(now, b.window)) put(b.domain, 'schedule', windowEnd(now, b.window), b.domain);
    else if (focus) put(b.domain, 'focus', focus.end, b.domain);
  }
  return { now, day: today, weekday: wd, nextReset: nextReset(now, reset), focus, quiet, limits, blocked };
}

/** The reason a host is blocked, or null. Subdomains follow their domain. */
export function blockFor(state, host) {
  if (!host) return null;
  for (const [d, why] of state.blocked) if (matches(host, d)) return { domain: d, ...why };
  return null;
}

/** Limits that count time for this host. A site can sit in more than one limit. */
export function limitsFor(config, host) {
  if (!host) return [];
  return config.limits.filter(l => l.sites.some(s => matches(host, s))).map(l => l.id);
}

/** Domains for the hosts file and browser policies, sorted so unchanged sets compare equal. */
export function blockedList(state) {
  return [...state.blocked.keys()].sort();
}
