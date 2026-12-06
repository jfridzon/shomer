// Commands that travel from a phone: signed with the pairing key, and, when they loosen a rule,
// also signed with a key only the right password can produce. The service checks both.

import { canonical, sign, verify, deriveKey, randomB64 } from './crypto.js';

export const MAX_AGE_MS = 15 * 6e4; // the GitHub relay can take a minute or two; anything older is refused

/** Build an envelope on the phone. `password` is only needed for changes that loosen a rule. */
export async function seal(pairKey, { cmd, from, password, secret }) {
  const body = { v: 1, id: randomB64(12), ts: Date.now(), from: String(from || 'Phone').slice(0, 40), cmd };
  const env = { ...body, sig: await sign(pairKey, canonical(body)) };
  if (password && secret) env.proof = await sign(await deriveKey(password, secret.salt, secret.iter), canonical({ id: body.id, ts: body.ts, cmd }));
  return env;
}

/** Check an envelope on the service. Returns {ok, error, body}. `seen` is a Map of envelope ids already used. */
export async function open(pairKey, env, { now = Date.now(), seen } = {}) {
  if (!pairKey) return { ok: false, error: 'No phone is paired.' };
  if (!env || env.v !== 1 || typeof env.id !== 'string' || typeof env.sig !== 'string') return { ok: false, error: 'Malformed request.' };
  const { sig, proof, ...body } = env;
  if (!(await verify(pairKey, canonical(body), sig))) return { ok: false, error: 'Not signed by a paired phone.' };
  if (Math.abs(now - env.ts) > MAX_AGE_MS) return { ok: false, error: 'Request expired.' };
  if (seen?.has(env.id)) return { ok: false, error: 'Request already used.' };
  seen?.set(env.id, env.ts);
  return { ok: true, body, proof };
}

/** Does the proof match this secret (the stored password or guardian key)? */
export function checkProof(secret, body, proof) {
  if (!secret || !proof) return Promise.resolve(false);
  return verify(secret.key, canonical({ id: body.id, ts: body.ts, cmd: body.cmd }), proof);
}

/** Sign a read request (Wi-Fi mode) so nobody else on the network can read your usage. */
export async function signRead(pairKey, path) {
  const ts = Date.now();
  return { ts, sig: await sign(pairKey, `GET ${path} ${ts}`) };
}
export async function checkRead(pairKey, path, ts, sig, now = Date.now()) {
  if (!pairKey || Math.abs(now - Number(ts)) > 2 * 6e4) return false;
  return verify(pairKey, `GET ${path} ${ts}`, sig);
}
