// The website demo: the real engine and rules from ../core, running in this tab with sample data.
// Nothing is blocked on your computer and nothing leaves the page.

import { Engine } from '../core/engine.js';
import { defaultConfig, newId } from '../core/model.js';
import { emptyUsage, addUsage } from '../core/usage.js';
import { PHONE_APP_URL } from './site.js';

const D = 864e5;

export function sample(now) {
  const c = defaultConfig();
  c.setupDone = true;
  c.deviceName = /Win/.test(navigator.platform) ? 'Surface Laptop' : 'MacBook Pro';
  const L = (name, sites, minutes, days = [0, 1, 2, 3, 4, 5, 6], extra = {}) => ({ id: newId('l'), name, sites, minutes, days, ...extra });
  c.limits = [
    L('Streaming', ['netflix.com', 'disneyplus.com'], 90, [0, 1, 2, 3, 4, 5, 6], { sublimits: { 'disneyplus.com': 30 } }),
    L('Twitch', ['twitch.tv'], 45),
    L('YouTube', ['youtube.com'], 60, [0, 1, 2, 3, 4, 5, 6], {
      pacing: { enabled: true, graceMinutes: 15, rampMinutes: 20, maxMultiplier: 2.5, cooldownMinutes: 10, breakMinutes: 0 },
    }),
    L('Social', ['instagram.com', 'threads.net'], 45, [0, 1, 2, 3, 4, 5, 6], {
      sublimits: { 'instagram.com': 20 },
      pacing: { enabled: true, graceMinutes: 12, rampMinutes: 18, maxMultiplier: 2.0, cooldownMinutes: 10, breakMinutes: 0 },
    }),
    L('Reddit', ['reddit.com'], 30, [1, 2, 3, 4, 5]),
  ];
  c.blocked = [{ id: newId('b'), domain: 'tiktok.com', on: true, window: null }, { id: newId('b'), domain: 'espn.com', on: true, window: { days: [1, 2, 3, 4, 5], from: '09:00', to: '17:00' } }];
  c.quiet = { on: true, from: '23:00', to: '07:00' };
  c.phones = [{ id: newId('ph'), name: 'Pixel 9', pairedAt: now - 9 * D, lastSeen: now - 12e3 }];
  c.sync = { pairKey: 'demo', lan: true, github: null };

  const u = emptyUsage();
  let seed = 11; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let back = 27; back >= 1; back--) {
    const dayStart = new Date(now - back * D); dayStart.setHours(9, 0, 0, 0);
    for (const l of c.limits) {
      let mins = Math.round(l.minutes * (0.35 + rnd() * 0.72));
      while (mins > 0) {
        const chunk = Math.min(mins, 5 + Math.floor(rnd() * 20));
        const hour = [13, 20, 21, 22, 12, 19, 17][Math.floor(rnd() * 7)];
        const t = new Date(dayStart); t.setHours(hour, Math.floor(rnd() * 59));
        addUsage(u, { now: t.getTime(), resetHour: 4, site: l.sites[Math.floor(rnd() * l.sites.length)], limitIds: [l.id], seconds: chunk * 60 });
        mins -= chunk;
      }
    }
  }
  // today, so far
  const today = [[0, 64], [1, 44.2], [2, 12], [3, 16], [4, 8]];
  for (const [i, m] of today) addUsage(u, { now: now - 3600e3, resetHour: 4, site: c.limits[i].sites[0], limitIds: [c.limits[i].id], seconds: m * 60 });
  const ev = [
    { t: now - 40 * 6e4, kind: 'blocked', text: 'instagram.com', host: 'instagram.com', reason: 'limit' },
    { t: now - 2.5 * 3600e3, kind: 'blocked', text: 'tiktok.com', host: 'tiktok.com', reason: 'always' },
    { t: now - 3 * 3600e3, kind: 'remote', text: 'Focus for 25m', from: 'Pixel 9' },
    { t: now - 26 * 3600e3, kind: 'remote', text: 'YouTube: 1h 30m → 1h a day', from: 'Pixel 9' },
    { t: now - 27 * 3600e3, kind: 'blocked', text: 'espn.com', host: 'espn.com', reason: 'schedule' },
  ];
  return { c, u, ev };
}

export function demoApi() {
  const now = Date.now();
  const { c, u, ev } = sample(now);
  const mem = { config: c, usage: u, events: ev };
  const engine = new Engine({ store: { read: (k, f) => mem[k] ?? (typeof f === 'function' ? f() : f), write: (k, v) => { mem[k] = v; } }, platform: /Win/.test(navigator.platform) ? 'win' : 'mac' }).load();
  // a pretend browser: Twitch is in front, so its last minute runs out while you watch
  setInterval(() => {
    engine.report({ url: 'https://www.twitch.tv/directory', app: 'Arc', idle: 2 });
    engine.tick();
  }, 1000);
  if (location.hash === '#setup') { engine.config = { ...defaultConfig() }; }
  return {
    demo: true,
    state: async () => engine.snapshot(),
    command: async (cmd, password) => engine.submit(cmd, { password }),
    pair: async () => ({ link: PHONE_APP_URL + '?demo', lan: null, relay: false, demo: true }),
    icon: null,
    engine,
  };
}
