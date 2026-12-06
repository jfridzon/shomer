// The hosts file: blocked domains point nowhere. Shomer only ever touches the lines between its markers.

import fs from 'node:fs';
import { writeText } from '../store.js';

export const BEGIN = '# >>> shomer: managed block, changes here are overwritten';
export const END = '# <<< shomer';

export function hostLines(domains) {
  const out = [];
  for (const d of domains) for (const h of [d, 'www.' + d, 'm.' + d]) out.push(`0.0.0.0 ${h}`, `:: ${h}`);
  return out;
}

/** The new hosts file: the user's own lines kept exactly, Shomer's block replaced (or removed when empty). */
export function render(existing, domains) {
  const eol = existing.includes('\r\n') ? '\r\n' : '\n';
  const lines = existing.split(/\r?\n/);
  const kept = [];
  let inside = false;
  for (const l of lines) {
    if (l === BEGIN) { inside = true; continue; }
    if (l === END) { inside = false; continue; }
    if (!inside) kept.push(l);
  }
  while (kept.length && kept[kept.length - 1] === '') kept.pop();
  if (domains.length) kept.push('', BEGIN, ...hostLines(domains), END);
  return kept.join(eol) + eol;
}

/** Write the hosts file if it differs. Returns true when it changed. */
export function applyHosts(file, domains) {
  let existing = '';
  try { existing = fs.readFileSync(file, 'utf8'); } catch (e) { if (e.code !== 'ENOENT') throw e; }
  const next = render(existing, domains);
  if (next === existing) return false;
  let mode = 0o644;
  try { mode = fs.statSync(file).mode & 0o777; } catch {}
  writeText(file, next, mode);
  return true;
}
