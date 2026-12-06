// JSON files written atomically: a crash or power cut leaves the old file or the new one, never half of one.

import fs from 'node:fs';
import path from 'node:path';

export function readJSON(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) {
    if (e.code !== 'ENOENT') {
      // keep the unreadable file for inspection instead of silently losing it
      try { fs.renameSync(file, file + '.broken-' + Date.now()); } catch {}
    }
    return typeof fallback === 'function' ? fallback() : fallback;
  }
}

export function writeJSON(file, value, mode = 0o600) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(value, null, 1), { mode });
  fs.renameSync(tmp, file);
  try { fs.chmodSync(file, mode); } catch {}
}

export function writeText(file, text, mode = 0o644) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, text, { mode });
  fs.renameSync(tmp, file);
}

export function makeLog(file) {
  return (...a) => {
    const line = `${new Date().toISOString()} ${a.map(x => x instanceof Error ? x.stack || x.message : typeof x === 'string' ? x : JSON.stringify(x)).join(' ')}\n`;
    if (process.env.SHOMER_QUIET !== '1') process.stdout.write(line);
    try {
      const st = fs.statSync(file, { throwIfNoEntry: false });
      if (st && st.size > 2e6) fs.renameSync(file, file + '.1');
      fs.appendFileSync(file, line);
    } catch {}
  };
}
