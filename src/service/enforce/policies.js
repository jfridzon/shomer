// Browser policies: the same switches companies use to manage Chrome, Edge, Brave, Arc, Dia and Firefox.
// They block a site the moment it is opened, keep private windows closed, and turn on the adult filter.

import fs from 'node:fs';
import path from 'node:path';
import { writeText } from '../store.js';

export const FAMILY_DOH = 'https://family.cloudflare-dns.com/dns-query';

/** Chromium policy values for the current rules. `guard` is true when a commitment level is set. */
export function chromiumPolicy({ blocked, adult, privateWindows, guard }) {
  const p = {
    URLBlocklist: blocked.slice(0, 1000),
    IncognitoModeAvailability: privateWindows ? 1 : 0,
    BrowserGuestModeEnabled: !privateWindows,
    DnsOverHttpsMode: adult ? 'secure' : 'off',
  };
  if (adult) Object.assign(p, { DnsOverHttpsTemplates: FAMILY_DOH, ForceGoogleSafeSearch: true, ForceYouTubeRestrict: 1, ForceBingSafeSearch: 2 });
  // with a commitment, extensions may not take over the proxy (that is how most VPN extensions get around blocks)
  if (guard) p.ExtensionSettings = { '*': { blocked_permissions: ['proxy'] } };
  return p;
}

export function firefoxPolicy({ blocked, adult, privateWindows }) {
  const p = {
    WebsiteFilter: { Block: blocked.flatMap(d => [`*://${d}/*`, `*://*.${d}/*`]) },
    DisablePrivateBrowsing: !!privateWindows,
  };
  if (adult) p.DNSOverHTTPS = { Enabled: true, ProviderURL: FAMILY_DOH, Locked: true };
  return p;
}

/** Is there anything to enforce in browsers at all? Without rules, Shomer leaves browsers untouched. */
export function needed({ blocked, adult, privateWindows, ruleCount }) {
  return blocked.length > 0 || adult || (privateWindows && ruleCount > 0);
}

// ---------- macOS: plists in /Library/Managed Preferences
export const MAC_CHROMIUM = ['com.google.Chrome', 'com.google.Chrome.beta', 'org.chromium.Chromium', 'com.microsoft.Edge', 'com.brave.Browser',
  'company.thebrowser.Browser', 'company.thebrowser.dia', 'com.vivaldi.Vivaldi', 'com.operasoftware.Opera'];
export const MARK = 'ShomerManaged';

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
function plistValue(v, ind) {
  const pad = '\t'.repeat(ind);
  if (v === true || v === false) return `${pad}<${v}/>`;
  if (typeof v === 'number') return `${pad}<integer>${Math.round(v)}</integer>`;
  if (typeof v === 'string') return `${pad}<string>${esc(v)}</string>`;
  if (Array.isArray(v)) return v.length ? `${pad}<array>\n${v.map(x => plistValue(x, ind + 1)).join('\n')}\n${pad}</array>` : `${pad}<array/>`;
  const keys = Object.keys(v);
  return keys.length ? `${pad}<dict>\n${keys.map(k => `${pad}\t<key>${esc(k)}</key>\n${plistValue(v[k], ind + 1)}`).join('\n')}\n${pad}</dict>` : `${pad}<dict/>`;
}
export function plist(obj) {
  return `<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n${plistValue(obj, 0)}\n</plist>\n`;
}

/** Write or remove Shomer's plists. Files someone else manages (no marker) are left alone. Returns changed files. */
export function applyMac(dir, rules) {
  const changed = [];
  const on = needed(rules);
  const targets = [...MAC_CHROMIUM.map(id => [id, chromiumPolicy(rules)]), ['org.mozilla.firefox', { EnterprisePoliciesEnabled: true, ...firefoxPolicy(rules) }]];
  for (const [id, pol] of targets) {
    const file = path.join(dir, id + '.plist');
    let cur = null;
    try { cur = fs.readFileSync(file, 'utf8'); } catch {}
    if (cur && !cur.includes(`<key>${MARK}</key>`)) continue; // not ours
    if (!on) {
      if (cur) { fs.rmSync(file, { force: true }); changed.push(file); }
      continue;
    }
    const next = plist({ ...pol, [MARK]: true });
    if (next !== cur) { writeText(file, next, 0o644); changed.push(file); }
  }
  return changed;
}

// ---------- Windows: registry under HKLM\SOFTWARE\Policies, written as one .reg file and imported
const HK = 'HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies';
export const WIN_CHROMIUM = [
  { key: `${HK}\\Google\\Chrome`, incognito: 'IncognitoModeAvailability' },
  { key: `${HK}\\Microsoft\\Edge`, incognito: 'InPrivateModeAvailability' },
  { key: `${HK}\\BraveSoftware\\Brave`, incognito: 'IncognitoModeAvailability' },
];
const CHROMIUM_VALUES = ['IncognitoModeAvailability', 'InPrivateModeAvailability', 'BrowserGuestModeEnabled', 'DnsOverHttpsMode', 'DnsOverHttpsTemplates',
  'ForceGoogleSafeSearch', 'ForceYouTubeRestrict', 'ForceBingSafeSearch', 'ExtensionSettings'];

const regStr = s => '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
const dword = n => 'dword:' + (n >>> 0).toString(16).padStart(8, '0');

/** A .reg file that sets exactly Shomer's values and deletes any it no longer needs. */
export function regFile(rules) {
  const on = needed(rules);
  const out = ['Windows Registry Editor Version 5.00', ''];
  for (const b of WIN_CHROMIUM) {
    const p = chromiumPolicy(rules);
    out.push(`[-${b.key}\\URLBlocklist]`);
    if (on && p.URLBlocklist.length) out.push(`[${b.key}\\URLBlocklist]`, ...p.URLBlocklist.map((d, i) => `"${i + 1}"=${regStr(d)}`));
    out.push(`[${b.key}]`);
    for (const v of CHROMIUM_VALUES) {
      const name = v === 'IncognitoModeAvailability' || v === 'InPrivateModeAvailability' ? (v === b.incognito ? v : null) : v;
      if (!name) continue;
      const val = v === b.incognito ? p.IncognitoModeAvailability : p[v];
      if (!on || val === undefined) { out.push(`"${name}"=-`); continue; }
      out.push(`"${name}"=` + (typeof val === 'boolean' ? dword(val ? 1 : 0) : typeof val === 'number' ? dword(val) : regStr(typeof val === 'object' ? JSON.stringify(val) : val)));
    }
    out.push('');
  }
  const fx = `${HK}\\Mozilla\\Firefox`, f = firefoxPolicy(rules);
  out.push(`[-${fx}\\WebsiteFilter]`, `[-${fx}\\DNSOverHTTPS]`);
  if (on) {
    if (f.WebsiteFilter.Block.length) out.push(`[${fx}\\WebsiteFilter\\Block]`, ...f.WebsiteFilter.Block.map((d, i) => `"${i + 1}"=${regStr(d)}`));
    out.push(`[${fx}]`, `"DisablePrivateBrowsing"=${dword(f.DisablePrivateBrowsing ? 1 : 0)}`);
    if (f.DNSOverHTTPS) out.push(`[${fx}\\DNSOverHTTPS]`, `"Enabled"=${dword(1)}`, `"ProviderURL"=${regStr(f.DNSOverHTTPS.ProviderURL)}`, `"Locked"=${dword(1)}`);
  } else out.push(`[${fx}]`, '"DisablePrivateBrowsing"=-');
  return out.join('\r\n') + '\r\n';
}

/** .reg files are safest as UTF-16LE with a byte-order mark. */
export function regBytes(text) {
  const b = Buffer.from(text, 'utf16le');
  return Buffer.concat([Buffer.from([0xff, 0xfe]), b]);
}
