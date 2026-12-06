// Phone requests, whichever way they arrive (Wi-Fi or the GitHub relay), go through here.

import { open } from '../core/remote.js';
import { newId } from '../core/model.js';

export async function handleEnvelope(engine, env) {
  const r = await open(engine.config.sync.pairKey, env, { now: engine.now(), seen: engine.seen });
  if (!r.ok) return { status: 'error', error: r.error };
  const { body, proof } = r;
  const name = body.from;
  // remember the phone so the computer can show and unpair it
  const phones = engine.config.phones;
  const p = phones.find(x => x.name === name);
  if (p) p.lastSeen = engine.now();
  else phones.push({ id: newId('ph'), name, pairedAt: engine.now(), lastSeen: engine.now() });
  if (body.cmd?.type === 'hello') { engine.saveConfig(); return { status: 'applied', summary: 'Paired' }; }
  return engine.submit(body.cmd, { from: name, remote: { body, proof } });
}

/** What a phone sees: the same snapshot, trimmed. */
export function phoneSnapshot(engine) {
  const s = engine.snapshot({ events: 40 });
  return { ...s, heat: undefined, history: Object.fromEntries(Object.entries(s.history).map(([k, v]) => [k, v.slice(-7)])), siteHistory: s.siteHistory && Object.fromEntries(Object.entries(s.siteHistory).map(([k, v]) => [k, v.slice(-7)])), days: s.days.slice(-7) };
}
