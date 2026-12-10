// The configuration every part of Shomer agrees on. The service owns it; everyone else sends commands.

export const ALL_DAYS = [0, 1, 2, 3, 4, 5, 6];

export const LEVELS = {
  off: { title: 'Off', auth: null, delayMin: 0, summary: 'Changes apply right away.' },
  firm: { title: 'Firm', auth: 'password', delayMin: 15, summary: 'Loosening a rule needs your password and waits 15 minutes.' },
  locked: { title: 'Locked', auth: 'guardian', delayMin: 24 * 60, summary: "Loosening needs your guardian's password and waits 24 hours." },
};
export const LEVEL_ORDER = ['off', 'firm', 'locked'];

export const PACING_PRESETS = {
  off:      { label: 'Off',      enabled: false, graceMinutes: 15, rampMinutes: 20, maxMultiplier: 2.5,  cooldownMinutes: 10, breakMinutes: 0 },
  gentle:   { label: 'Gentle',   enabled: true,  graceMinutes: 20, rampMinutes: 25, maxMultiplier: 1.75, cooldownMinutes: 10, breakMinutes: 0 },
  balanced: { label: 'Balanced', enabled: true,  graceMinutes: 15, rampMinutes: 20, maxMultiplier: 2.5,  cooldownMinutes: 10, breakMinutes: 0 },
  strict:   { label: 'Strict',   enabled: true,  graceMinutes: 10, rampMinutes: 15, maxMultiplier: 3.0,  cooldownMinutes: 15, breakMinutes: 10 },
};

export function defaultPacing() {
  return { ...PACING_PRESETS.off };
}

const clamp = (n, lo, hi, fallback) => {
  const x = Number(n);
  return Number.isFinite(x) ? Math.min(hi, Math.max(lo, x)) : fallback;
};

export function normalizePacing(p) {
  const d = defaultPacing();
  if (!p || typeof p !== 'object') return d;
  return {
    enabled: !!p.enabled,
    graceMinutes: Math.round(clamp(p.graceMinutes, 1, 120, d.graceMinutes)),
    rampMinutes: Math.round(clamp(p.rampMinutes, 1, 120, d.rampMinutes)),
    maxMultiplier: Math.round(clamp(p.maxMultiplier, 1, 5, d.maxMultiplier) * 20) / 20,
    cooldownMinutes: Math.round(clamp(p.cooldownMinutes, 1, 60, d.cooldownMinutes)),
    breakMinutes: Math.round(clamp(p.breakMinutes, 0, 60, d.breakMinutes)),
  };
}

export function normalizeSublimits(sub, sites, maxMinutes) {
  if (!sub || typeof sub !== 'object') return {};
  const set = new Set(sites || []);
  const out = {};
  for (const [k, v] of Object.entries(sub)) {
    const d = String(k).trim().toLowerCase().replace(/^www\./, '');
    if (!set.has(d)) continue;
    const m = Math.round(Number(v));
    if (Number.isFinite(m) && m >= 1) out[d] = Math.min(maxMinutes, m);
  }
  return out;
}

export function defaultConfig() {
  return {
    version: 1,
    setupDone: false,
    deviceName: 'This computer',
    resetHour: 4,
    limits: [],          // {id, name, sites[], minutes, days[], sublimits{}, pacing{}}
    blocked: [],         // {id, domain, on, window: null | {days, from, to}}
    quiet: { on: false, from: '23:00', to: '07:00' },
    adult: { on: false },
    privateWindows: true, // block incognito / private windows while any rule exists
    commitment: { level: 'off', password: null, guardian: null }, // secrets: {salt, iter, key}
    focus: null,         // {start, end, minutes, from}
    bonus: [],           // {day, limitId, minutes}: time added for one day only
    pending: [],         // {id, cmd, applyAt, createdAt, from, summary}
    sync: { pairKey: null, lan: false, github: null }, // github: {repo, token}
    phones: [],          // {id, name, pairedAt, lastSeen}
  };
}

/** Fill gaps from older or hand-edited files without dropping anything the user set. */
export function normalizeConfig(c) {
  const d = defaultConfig();
  const out = { ...d, ...(c || {}) };
  out.quiet = { ...d.quiet, ...(out.quiet || {}) };
  out.adult = { ...d.adult, ...(out.adult || {}) };
  out.commitment = { ...d.commitment, ...(out.commitment || {}) };
  if (!LEVELS[out.commitment.level]) out.commitment.level = 'off';
  out.sync = { ...d.sync, ...(out.sync || {}) };
  for (const k of ['limits', 'blocked', 'bonus', 'pending', 'phones']) if (!Array.isArray(out[k])) out[k] = [];
  out.limits = out.limits.map(l => {
    const cleanSites = [...new Set(l.sites || [])];
    const mins = Math.max(1, Math.round(Number(l.minutes) || 30));
    return {
      days: ALL_DAYS,
      ...l,
      sites: cleanSites,
      minutes: mins,
      sublimits: normalizeSublimits(l.sublimits, cleanSites, mins),
      pacing: normalizePacing(l.pacing),
    };
  });
  return out;
}

/** The config with secrets removed: what the UI, the phone and the sync repository may see. */
export function publicConfig(c) {
  const { commitment, sync, ...rest } = c;
  return {
    ...rest,
    // waiting changes can carry a new password's derived key: never let that out
    pending: (rest.pending || []).map(({ secrets, ...p }) => p),
    commitment: {
      level: commitment.level,
      hasPassword: !!commitment.password,
      hasGuardian: !!commitment.guardian,
      salts: { password: commitment.password?.salt || null, guardian: commitment.guardian?.salt || null },
      iter: { password: commitment.password?.iter || null, guardian: commitment.guardian?.iter || null },
    },
    sync: { lan: sync.lan, github: sync.github ? { repo: sync.github.repo } : null, paired: !!sync.pairKey },
  };
}

let n = 0;
export function newId(prefix = 'x') {
  n = (n + 1) % 1e6;
  return prefix + Date.now().toString(36) + n.toString(36) + Math.floor(Math.random() * 1e6).toString(36);
}
