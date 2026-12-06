// Time: the day starts at the reset hour (4 AM by default), so a late night counts toward the day it began.

export const MIN = 6e4;
export const HOUR = 36e5;
export const DAY = 864e5;

const pad = n => String(n).padStart(2, '0');

/** "2026-12-06" for the Shomer day that contains t. */
export function dayKey(t, resetHour = 4) {
  const d = new Date(t - resetHour * HOUR);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

/** Weekday (0 = Sunday) of the Shomer day that contains t. */
export function weekday(t, resetHour = 4) {
  return new Date(t - resetHour * HOUR).getDay();
}

/** Timestamp of the next reset after t. */
export function nextReset(t, resetHour = 4) {
  const d = new Date(t);
  d.setHours(resetHour, 0, 0, 0);
  if (d.getTime() <= t) d.setDate(d.getDate() + 1);
  return d.getTime();
}

/** Day keys for the last n Shomer days, oldest first, ending today. */
export function lastDays(t, n, resetHour = 4) {
  const out = [];
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(t - resetHour * HOUR);
    d.setDate(d.getDate() - i);
    out.push(`${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`);
  }
  return out;
}

export function parseHM(s) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(s || '').trim());
  if (!m) return null;
  const h = +m[1], mi = +m[2];
  if (h > 23 || mi > 59) return null;
  return h * 60 + mi;
}

export function fmtHM(mins) {
  const h = Math.floor(mins / 60) % 24, m = mins % 60;
  const ap = h < 12 ? 'AM' : 'PM', h12 = h % 12 || 12;
  return m ? `${h12}:${pad(m)} ${ap}` : `${h12} ${ap}`;
}

/**
 * Is t inside a weekly window? {days: [0..6], from: "HH:MM", to: "HH:MM"}.
 * A window that ends at or before it starts runs overnight; its days are the days it starts on.
 */
export function inWindow(t, w) {
  if (!w) return false;
  const from = parseHM(w.from), to = parseHM(w.to);
  if (from == null || to == null) return false;
  const days = Array.isArray(w.days) && w.days.length ? w.days : [0, 1, 2, 3, 4, 5, 6];
  const d = new Date(t), now = d.getHours() * 60 + d.getMinutes(), today = d.getDay();
  if (from === to) return days.includes(today);
  if (from < to) return days.includes(today) && now >= from && now < to;
  if (now >= from) return days.includes(today);
  return now < to && days.includes((today + 6) % 7);
}

/** When the window that contains t ends (only meaningful when inWindow is true). */
export function windowEnd(t, w) {
  const to = parseHM(w.to), d = new Date(t);
  const end = new Date(d); end.setHours(Math.floor(to / 60), to % 60, 0, 0);
  if (end.getTime() <= t) end.setDate(end.getDate() + 1);
  return end.getTime();
}
