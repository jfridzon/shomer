// What is blocked right now, and why. One function, used by the service to enforce
// and by every screen to explain.

import { dayKey, weekday, nextReset, inWindow, windowEnd } from './clock.js';
import { matches } from './domains.js';

/** Seconds used today per limit id. */
export function usedToday(usage, config, now) {
  const day = usage?.days?.[dayKey(now, config.resetHour)];
  return day?.limits || {};
}

export function computeState(config, usage, now = Date.now()) {
  const reset = config.resetHour;
  const today = dayKey(now, reset), wd = weekday(now, reset);
  const used = usedToday(usage, config, now);
  const focus = config.focus && config.focus.end > now ? config.focus : null;
  const quiet = config.quiet.on && inWindow(now, { from: config.quiet.from, to: config.quiet.to }) ? { until: windowEnd(now, config.quiet) } : null;
  const blocked = new Map(); // domain -> {reason, until, label}
  const put = (d, reason, until, label) => { if (!blocked.has(d)) blocked.set(d, { reason, until, label }); };

  const limits = config.limits.map(l => {
    const bonus = config.bonus.filter(b => b.limitId === l.id && b.day === today).reduce((a, b) => a + b.minutes, 0);
    const allowed = (l.minutes + bonus) * 60;
    const usedSec = used[l.id] || 0;
    const applies = l.days.includes(wd);
    let status = !applies ? 'free' : usedSec >= allowed ? 'off' : allowed - usedSec <= 300 ? 'low' : 'ok';
    if (focus) status = 'focus';
    else if (quiet) status = 'quiet';
    return { id: l.id, name: l.name, sites: l.sites, minutes: l.minutes, days: l.days, bonus, allowedSec: allowed, usedSec, leftSec: Math.max(0, allowed - usedSec), applies, status };
  });

  for (const l of limits) {
    if (l.status === 'off') l.sites.forEach(s => put(s, 'limit', nextReset(now, reset), l.name));
    if (l.status === 'focus') l.sites.forEach(s => put(s, 'focus', focus.end, l.name));
    if (l.status === 'quiet') l.sites.forEach(s => put(s, 'quiet', quiet.until, l.name));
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
