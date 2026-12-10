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

async function videoPlaying() {
  const out = (await run('/usr/bin/pmset', ['-g', 'assertions'])).out;
  return out.split('\n').some(l => /^\s*pid \d+\(/.test(l) && /PreventUserIdleDisplaySleep/.test(l) && /(Chrome|Safari|WebKit|Firefox|Arc|Edge|Brave|Dia|Opera|Vivaldi|Chromium|Video|Media)/i.test(l));
}

export async function sample() {
  const f = await front();
  const [url, idle, media] = await Promise.all([f.id && isBrowser(f.id) ? tabURL(f.id) : null, idleSeconds(), videoPlaying()]);
  return { app: f.name, bundle: f.id, browser: isBrowser(f.id), url, idle, media };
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
