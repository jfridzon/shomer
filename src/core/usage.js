// Time spent: per Shomer day, per limit, per site and per hour. Kept for 60 days.

import { dayKey, lastDays } from './clock.js';

export function emptyUsage() { return { days: {} }; }

function day(usage, key) {
  return (usage.days[key] ||= { limits: {}, sites: {}, hours: new Array(24).fill(0) });
}

/** Count `seconds` of time on `site` toward each limit in limitIds. */
export function addUsage(usage, { now, resetHour, site, limitIds = [], seconds, countHour = true }) {
  if (!(seconds > 0)) return usage;
  const d = day(usage, dayKey(now, resetHour));
  for (const id of limitIds) d.limits[id] = (d.limits[id] || 0) + seconds;
  if (site) d.sites[site] = (d.sites[site] || 0) + seconds;
  if (countHour) d.hours[new Date(now).getHours()] += seconds;
  return usage;
}

export function prune(usage, now, resetHour, keep = 60) {
  const ok = new Set(lastDays(now, keep, resetHour));
  for (const k of Object.keys(usage.days)) if (!ok.has(k)) delete usage.days[k];
  return usage;
}

/** Minutes per day for one limit over the last n days, oldest first. */
export function history(usage, limitId, now, resetHour, n = 28) {
  return lastDays(now, n, resetHour).map(k => Math.round(((usage.days[k]?.limits?.[limitId]) || 0) / 60));
}

/** Minutes per day for each of these sites over the last n days, oldest first. */
export function siteHistory(usage, sites, now, resetHour, n = 28) {
  const days = lastDays(now, n, resetHour);
  return Object.fromEntries([...new Set(sites)].map(s => [s, days.map(k => Math.round(((usage.days[k]?.sites?.[s]) || 0) / 60))]));
}

/** 7 x 24 grid of minutes: weekday by hour, over the last n days. */
export function heat(usage, now, resetHour, n = 28) {
  const grid = [...Array(7)].map(() => new Array(24).fill(0));
  for (const k of lastDays(now, n, resetHour)) {
    const d = usage.days[k]; if (!d) continue;
    const wd = new Date(k + 'T12:00:00').getDay();
    d.hours.forEach((s, h) => { grid[wd][h] += s / 60; });
  }
  return grid.map(r => r.map(Math.round));
}

/** Top sites by minutes over the last n days. */
export function topSites(usage, now, resetHour, n = 7, max = 8) {
  const sum = {};
  for (const k of lastDays(now, n, resetHour)) for (const [s, v] of Object.entries(usage.days[k]?.sites || {})) sum[s] = (sum[s] || 0) + v;
  return Object.entries(sum).sort((a, b) => b[1] - a[1]).slice(0, max).map(([site, sec]) => ({ site, minutes: Math.round(sec / 60) }));
}
