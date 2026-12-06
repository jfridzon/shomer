// Every change to the rules is a command. Commands are checked, sorted into "tightens" or "loosens",
// and applied by a pure function, so the computer, the phone and the tests all agree on what a change does.

import { ALL_DAYS, LEVELS, LEVEL_ORDER, newId } from './model.js';
import { normalizeDomain, siteName } from './domains.js';
import { dayKey, parseHM, fmtHM } from './clock.js';

export class CommandError extends Error {}
const fail = msg => { throw new CommandError(msg); };

const clone = v => JSON.parse(JSON.stringify(v));
const byId = (list, id) => list.find(x => x.id === id);
const hm = m => { m = Math.round(m); const h = Math.floor(m / 60), r = m % 60; return h ? (r ? `${h}h ${r}m` : `${h}h`) : `${r}m`; };

function minutes(v, lo = 1, hi = 1440) {
  const n = Math.round(Number(v));
  if (!Number.isFinite(n) || n < lo || n > hi) fail(`Minutes must be between ${lo} and ${hi}.`);
  return n;
}
function days(v) {
  if (v == null) return ALL_DAYS.slice();
  if (!Array.isArray(v) || !v.length || !v.every(d => Number.isInteger(d) && d >= 0 && d <= 6)) fail('Pick at least one day.');
  return [...new Set(v)].sort();
}
function sites(v) {
  if (!Array.isArray(v) || !v.length) fail('Add at least one site.');
  const out = [];
  for (const s of v) {
    const d = normalizeDomain(s);
    if (!d) fail(`"${String(s).slice(0, 60)}" is not a website.`);
    if (!out.includes(d)) out.push(d);
  }
  if (out.length > 50) fail('Up to 50 sites per limit.');
  return out;
}
function windowOf(w) {
  if (w == null) return null;
  if (parseHM(w.from) == null || parseHM(w.to) == null) fail('Times look like 9:00 or 17:30.');
  return { days: days(w.days), from: w.from, to: w.to };
}
function name(v, fallback) {
  const s = String(v ?? '').trim().slice(0, 40);
  return s || fallback;
}

/** Check a command and return a cleaned copy. Throws CommandError with a message a person can read. */
export function validate(config, cmd) {
  if (!cmd || typeof cmd.type !== 'string') fail('Unknown change.');
  const c = { type: cmd.type };
  switch (cmd.type) {
    case 'limit.add': {
      c.sites = sites(cmd.sites); c.minutes = minutes(cmd.minutes); c.days = days(cmd.days);
      c.name = name(cmd.name, siteName(c.sites[0]));
      if (config.limits.length >= 100) fail('Up to 100 limits.');
      break;
    }
    case 'limit.update': {
      const l = byId(config.limits, cmd.id) || fail('That limit no longer exists.');
      c.id = l.id;
      if (cmd.name !== undefined) c.name = name(cmd.name, l.name);
      if (cmd.sites !== undefined) c.sites = sites(cmd.sites);
      if (cmd.minutes !== undefined) c.minutes = minutes(cmd.minutes);
      if (cmd.days !== undefined) c.days = days(cmd.days);
      break;
    }
    case 'limit.remove': c.id = (byId(config.limits, cmd.id) || fail('That limit no longer exists.')).id; break;
    case 'limit.extend': c.id = (byId(config.limits, cmd.id) || fail('That limit no longer exists.')).id; c.minutes = minutes(cmd.minutes, 1, 240); break;
    case 'block.add': {
      c.domain = normalizeDomain(cmd.domain) || fail(`"${String(cmd.domain ?? '').slice(0, 60)}" is not a website.`);
      if (config.blocked.some(b => b.domain === c.domain)) fail(`${c.domain} is already on the list.`);
      c.window = windowOf(cmd.window);
      break;
    }
    case 'block.update': {
      const b = byId(config.blocked, cmd.id) || fail('That site is no longer on the list.');
      c.id = b.id;
      if (cmd.on !== undefined) c.on = !!cmd.on;
      if (cmd.window !== undefined) c.window = windowOf(cmd.window);
      break;
    }
    case 'block.remove': c.id = (byId(config.blocked, cmd.id) || fail('That site is no longer on the list.')).id; break;
    case 'quiet.set': {
      c.on = !!cmd.on;
      c.from = cmd.from ?? config.quiet.from; c.to = cmd.to ?? config.quiet.to;
      if (parseHM(c.from) == null || parseHM(c.to) == null) fail('Times look like 23:00 or 7:00.');
      break;
    }
    case 'adult.set': c.on = !!cmd.on; break;
    case 'private.set': c.on = !!cmd.on; break;
    case 'focus.start': c.minutes = minutes(cmd.minutes, 5, 12 * 60); break;
    case 'focus.end': if (!config.focus) fail('Focus is not on.'); break;
    case 'commit.set': {
      if (!LEVELS[cmd.level]) fail('Unknown commitment level.');
      c.level = cmd.level;
      // secrets arrive already derived by the service (see engine.js); plain passwords never get stored
      if (cmd.level === 'firm' && !config.commitment.password && !cmd.newPassword) fail('Choose a password first.');
      if (cmd.level === 'locked' && !config.commitment.guardian && !cmd.newGuardian) fail('Your guardian needs to choose a password first.');
      if (cmd.newPassword) c.newPassword = true;
      if (cmd.newGuardian) c.newGuardian = true;
      break;
    }
    case 'pending.cancel': c.id = (byId(config.pending, cmd.id) || fail('That change already happened or was cancelled.')).id; break;
    case 'settings.set': {
      if (cmd.deviceName !== undefined) c.deviceName = name(cmd.deviceName, config.deviceName);
      if (cmd.resetHour !== undefined) {
        const h = Number(cmd.resetHour);
        if (!Number.isInteger(h) || h < 0 || h > 12) fail('Reset hour must be between midnight and noon.');
        c.resetHour = h;
      }
      break;
    }
    case 'setup.finish': {
      if (config.setupDone) fail('Setup is already done.');
      c.deviceName = name(cmd.deviceName, config.deviceName);
      c.limits = (cmd.limits || []).map(l => ({ name: name(l.name, siteName(sites(l.sites)[0])), sites: sites(l.sites), minutes: minutes(l.minutes), days: days(l.days) }));
      c.blocked = [...new Set((cmd.blocked || []).map(d => normalizeDomain(d) || fail(`"${d}" is not a website.`)))];
      c.adult = !!cmd.adult;
      c.level = LEVELS[cmd.level] ? cmd.level : 'off';
      if (c.level === 'firm' && !cmd.newPassword) fail('Choose a password first.');
      if (c.level === 'locked' && !cmd.newGuardian) fail('Your guardian needs to choose a password first.');
      break;
    }
    case 'uninstall.request': break;
    case 'sync.set': {
      if (cmd.lan !== undefined) c.lan = !!cmd.lan;
      if (cmd.github !== undefined) {
        if (cmd.github === null) c.github = null;
        else {
          const repo = String(cmd.github.repo || '').trim();
          if (!/^[A-Za-z0-9-]+\/[A-Za-z0-9._-]+$/.test(repo)) fail('Repository looks like your-name/shomer-sync.');
          const token = String(cmd.github.token || '').trim();
          if (!/^(github_pat_|ghp_)[A-Za-z0-9_]{20,}$/.test(token)) fail('That does not look like a GitHub token.');
          c.github = { repo, token };
        }
      }
      break;
    }
    case 'phone.remove': c.id = (byId(config.phones, cmd.id) || fail('That phone is not paired.')).id; break;
    default: fail('Unknown change.');
  }
  return c;
}

/** 'tighten' needs nothing; 'loosen' goes through the commitment rules; 'neutral' neither. */
export function classify(config, c) {
  switch (c.type) {
    case 'limit.add': case 'block.add': case 'pending.cancel': return 'tighten';
    case 'limit.remove': case 'limit.extend': case 'uninstall.request': case 'focus.end': return 'loosen';
    case 'limit.update': {
      const l = byId(config.limits, c.id);
      const more = c.minutes !== undefined && c.minutes > l.minutes;
      const lostSite = c.sites !== undefined && l.sites.some(s => !c.sites.includes(s));
      const lostDay = c.days !== undefined && l.days.some(d => !c.days.includes(d));
      if (more || lostSite || lostDay) return 'loosen';
      const less = c.minutes !== undefined && c.minutes < l.minutes;
      const gained = (c.sites && c.sites.some(s => !l.sites.includes(s))) || (c.days && c.days.some(d => !l.days.includes(d)));
      return less || gained ? 'tighten' : 'neutral';
    }
    case 'block.update': {
      const b = byId(config.blocked, c.id);
      const on = c.on ?? b.on;
      if (b.on && !on) return 'loosen';
      if (!b.on) return on ? 'tighten' : 'neutral';
      if (c.window !== undefined && JSON.stringify(c.window) !== JSON.stringify(b.window)) return c.window === null ? 'tighten' : 'loosen';
      return 'neutral';
    }
    case 'block.remove': return byId(config.blocked, c.id).on ? 'loosen' : 'neutral';
    case 'quiet.set': {
      const q = config.quiet;
      if (!q.on) return c.on ? 'tighten' : 'neutral';
      if (!c.on) return 'loosen';
      return c.from !== q.from || c.to !== q.to ? 'loosen' : 'neutral';
    }
    case 'adult.set': return c.on === config.adult.on ? 'neutral' : c.on ? 'tighten' : 'loosen';
    case 'private.set': return c.on === config.privateWindows ? 'neutral' : c.on ? 'tighten' : 'loosen';
    case 'focus.start': return 'tighten';
    case 'commit.set': {
      const a = LEVEL_ORDER.indexOf(config.commitment.level), b = LEVEL_ORDER.indexOf(c.level);
      if (b > a) return 'tighten';
      if (b < a) return 'loosen';
      return c.newPassword || c.newGuardian ? 'loosen' : 'neutral';
    }
    case 'settings.set': return c.resetHour !== undefined && c.resetHour !== config.resetHour ? 'loosen' : 'neutral';
    default: return 'neutral';
  }
}

/** What loosening costs at the current commitment level. */
export function gate(config) {
  const L = LEVELS[config.commitment.level];
  return { auth: L.auth, delayMs: L.delayMin * 6e4 };
}

/** One line for logs, pending changes and the phone. */
export function describe(config, c) {
  const l = c.id && byId(config.limits, c.id), b = c.id && byId(config.blocked, c.id);
  switch (c.type) {
    case 'limit.add': return `Limit ${c.name} to ${hm(c.minutes)} a day`;
    case 'limit.update': return c.minutes !== undefined && l && c.minutes !== l.minutes ? `${l.name}: ${hm(l.minutes)} → ${hm(c.minutes)} a day` : `Edit ${l ? l.name : 'a limit'}`;
    case 'limit.remove': return `Remove the ${l ? l.name : ''} limit`;
    case 'limit.extend': return `Give ${l ? l.name : 'a limit'} ${hm(c.minutes)} more today`;
    case 'block.add': return `Block ${c.domain}${c.window ? ' on a schedule' : ''}`;
    case 'block.update': return c.on === false ? `Unblock ${b ? b.domain : 'a site'}` : c.on === true ? `Block ${b ? b.domain : 'a site'} again` : `Change when ${b ? b.domain : 'a site'} is blocked`;
    case 'block.remove': return `Remove ${b ? b.domain : 'a site'} from the blocked list`;
    case 'quiet.set': return c.on ? `Quiet hours ${fmtHM(parseHM(c.from))} to ${fmtHM(parseHM(c.to))}` : 'Turn off quiet hours';
    case 'adult.set': return c.on ? 'Turn on the adult filter' : 'Turn off the adult filter';
    case 'private.set': return c.on ? 'Block private windows' : 'Allow private windows';
    case 'focus.start': return `Focus for ${hm(c.minutes)}`;
    case 'focus.end': return 'End Focus early';
    case 'commit.set': return `Commitment: ${LEVELS[c.level].title}`;
    case 'pending.cancel': return 'Cancel a waiting change';
    case 'settings.set': return c.resetHour !== undefined ? `Day resets at ${fmtHM(c.resetHour * 60)}` : 'Rename this computer';
    case 'setup.finish': return 'Finish setup';
    case 'uninstall.request': return 'Allow uninstalling Shomer';
    case 'sync.set': return 'Change phone connection';
    case 'phone.remove': return 'Unpair a phone';
    default: return c.type;
  }
}

/**
 * Apply a validated command. Pure: returns a new config.
 * ctx: {now, from, secrets: {password, guardian}} where secrets are already-derived {salt, iter, key}.
 */
export function apply(config, c, ctx = {}) {
  const now = ctx.now ?? Date.now();
  const n = clone(config);
  const L = c.id && byId(n.limits, c.id), B = c.id && byId(n.blocked, c.id);
  switch (c.type) {
    case 'limit.add': n.limits.push({ id: newId('l'), name: c.name, sites: c.sites, minutes: c.minutes, days: c.days }); break;
    case 'limit.update': for (const k of ['name', 'sites', 'minutes', 'days']) if (c[k] !== undefined) L[k] = c[k]; break;
    case 'limit.remove': n.limits = n.limits.filter(x => x.id !== c.id); n.bonus = n.bonus.filter(x => x.limitId !== c.id); break;
    case 'limit.extend': n.bonus.push({ day: dayKey(now, n.resetHour), limitId: c.id, minutes: c.minutes }); break;
    case 'block.add': n.blocked.push({ id: newId('b'), domain: c.domain, on: true, window: c.window }); break;
    case 'block.update': if (c.on !== undefined) B.on = c.on; if (c.window !== undefined) B.window = c.window; break;
    case 'block.remove': n.blocked = n.blocked.filter(x => x.id !== c.id); break;
    case 'quiet.set': n.quiet = { on: c.on, from: c.from, to: c.to }; break;
    case 'adult.set': n.adult.on = c.on; break;
    case 'private.set': n.privateWindows = c.on; break;
    case 'focus.start': {
      const end = now + c.minutes * 6e4;
      if (!n.focus || n.focus.end < end) n.focus = { start: now, end, minutes: c.minutes, from: ctx.from || 'This computer' };
      break;
    }
    case 'focus.end': n.focus = null; break;
    case 'commit.set':
      n.commitment.level = c.level;
      if (c.newPassword) n.commitment.password = ctx.secrets.password;
      if (c.newGuardian) n.commitment.guardian = ctx.secrets.guardian;
      break;
    case 'pending.cancel': n.pending = n.pending.filter(p => p.id !== c.id); break;
    case 'settings.set': if (c.deviceName !== undefined) n.deviceName = c.deviceName; if (c.resetHour !== undefined) n.resetHour = c.resetHour; break;
    case 'setup.finish':
      n.deviceName = c.deviceName;
      n.limits = c.limits.map(l => ({ id: newId('l'), ...l }));
      n.blocked = c.blocked.map(d => ({ id: newId('b'), domain: d, on: true, window: null }));
      n.adult.on = c.adult;
      n.commitment.level = c.level;
      if (ctx.secrets?.password) n.commitment.password = ctx.secrets.password;
      if (ctx.secrets?.guardian) n.commitment.guardian = ctx.secrets.guardian;
      n.setupDone = true;
      break;
    case 'uninstall.request': n.uninstallUntil = now + 60 * 6e4; break;
    case 'sync.set': if (c.lan !== undefined) n.sync.lan = c.lan; if (c.github !== undefined) n.sync.github = c.github; break;
    case 'phone.remove': n.phones = n.phones.filter(p => p.id !== c.id); if (!n.phones.length) n.sync.pairKey = null; break;
  }
  const today = dayKey(now, n.resetHour);
  n.bonus = n.bonus.filter(x => x.day === today);
  return n;
}
