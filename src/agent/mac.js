// What is in front on a Mac: the app (lsappinfo), the tab (AppleScript), idle time (IOKit) and
// whether a browser is playing video (power assertions). Runs as the logged-in user.

import { execFile } from 'node:child_process';

function run(cmd, args, timeout = 6000) {
  return new Promise(resolve => execFile(cmd, args, { timeout }, (err, out, errOut) => resolve(err ? { ok: false, out: '', err: String(errOut || err.message) } : { ok: true, out: String(out) })));
}
const osa = script => run('/usr/bin/osascript', ['-e', script]);
const q = s => String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"');

// Chromium browsers share one dictionary; Safari has its own.
const CHROMIUM = {
  'com.google.Chrome': 'Google Chrome', 'com.google.Chrome.beta': 'Google Chrome Beta', 'com.google.Chrome.canary': 'Google Chrome Canary',
  'org.chromium.Chromium': 'Chromium', 'com.brave.Browser': 'Brave Browser', 'com.microsoft.edgemac': 'Microsoft Edge', 'com.microsoft.Edge': 'Microsoft Edge',
  'com.vivaldi.Vivaldi': 'Vivaldi', 'com.operasoftware.Opera': 'Opera', 'company.thebrowser.Browser': 'Arc', 'company.thebrowser.dia': 'Dia',
};
const SAFARI = { 'com.apple.Safari': 'Safari', 'com.apple.SafariTechnologyPreview': 'Safari Technology Preview' };

export const isBrowser = id => !!(CHROMIUM[id] || SAFARI[id]);

async function front() {
  const asn = (await run('/usr/bin/lsappinfo', ['front'])).out.trim();
  if (!asn) return {};
  const info = (await run('/usr/bin/lsappinfo', ['info', asn])).out;
  // the format changed in macOS 27, so match loosely
  return { id: /bundleID"?\s*=\s*"([^"]+)"/i.exec(info)?.[1] || null, name: /^"([^"]+)"/m.exec(info)?.[1] || null };
}

async function tabURL(id) {
  const script = CHROMIUM[id] ? `tell application id "${id}" to return URL of active tab of front window`
    : SAFARI[id] ? `tell application id "${id}" to return URL of front document` : null;
  if (!script) return null;
  const r = await osa(script);
  return r.ok ? r.out.trim() || null : null;
}

async function idleSeconds() {
  const out = (await run('/usr/sbin/ioreg', ['-c', 'IOHIDSystem', '-d', '4', '-r', '-k', 'HIDIdleTime'])).out;
  const ns = /"HIDIdleTime"\s*=\s*(\d+)/.exec(out)?.[1];
  return ns ? Number(ns) / 1e9 : 0;
}

/** Who keeps the display awake: a browser playing video (media) and every app doing so by name (playing, e.g. Stremio). */
async function videoPlaying() {
  const out = (await run('/usr/bin/pmset', ['-g', 'assertions'])).out;
  const lines = out.split('\n').filter(l => /^\s*pid \d+\(/.test(l) && /PreventUserIdleDisplaySleep/.test(l));
  const media = lines.some(l => /(Chrome|Safari|WebKit|Firefox|Arc|Edge|Brave|Dia|Opera|Vivaldi|Chromium|Video|Media)/i.test(l));
  const playing = [...new Set(lines.map(l => /^\s*pid \d+\(([^)]+)\)/.exec(l)?.[1]).filter(Boolean))];
  return { media, playing };
}

export async function sample() {
  const f = await front();
  const [url, idle, v] = await Promise.all([f.id && isBrowser(f.id) ? tabURL(f.id) : null, idleSeconds(), videoPlaying()]);
  return { app: f.name, bundle: f.id, browser: isBrowser(f.id), url, idle, media: v.media, playing: v.playing };
}

/** Close an app whose limit ran out: ask it to quit, and end it if it is still running a few seconds later. */
export async function quitApp({ bundle, proc }) {
  if (bundle) await run('/usr/bin/osascript', ['-e', `tell application id "${q(bundle)}" to quit`], 4000);
  await new Promise(r => setTimeout(r, 2500));
  if (proc && (await run('/usr/bin/pgrep', ['-x', proc])).ok) await run('/usr/bin/pkill', ['-TERM', '-x', proc]);
}

/** Send the front tab of this browser to the "blocked" page (skipping if already there so it never double-loads). */
export async function redirect(s, to) {
  const id = s.bundle;
  const script = CHROMIUM[id]
    ? `tell application id "${id}"
         set cur to URL of active tab of front window
         if cur does not start with "http://127.0.0.1:" and cur does not start with "http://localhost:" and cur does not contain "/blocked" then
           set URL of active tab of front window to "${q(to)}"
         end if
       end tell`
    : SAFARI[id]
      ? `tell application id "${id}"
           set cur to URL of front document
           if cur does not start with "http://127.0.0.1:" and cur does not start with "http://localhost:" and cur does not contain "/blocked" then
             set URL of front document to "${q(to)}"
           end if
         end tell`
      : null;
  if (script) await osa(script);
}

export async function notify(text) {
  // Native macOS notifications are delivered by Shomer.app (UNUserNotificationCenter) unless opted out.
  if (process.env.SHOMER_NATIVE_NOTIFY !== '0') return;
  await osa(`display notification "${q(text)}" with title "Shomer"`);
}
