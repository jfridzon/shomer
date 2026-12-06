// The away-from-home path: computer and phone leave each other encrypted notes in a private GitHub
// repository. GitHub stores only ciphertext; the key is derived from the pairing key, which never leaves
// the two devices. Used by the service (Node) and the phone (https page), both of which have WebCrypto.

import { b64, unb64, unb64url } from './crypto.js';

const te = new TextEncoder(), td = new TextDecoder();
const subtle = () => globalThis.crypto.subtle;

export async function relayKey(pairKey) {
  const raw = new Uint8Array([...te.encode('shomer-relay-v1:'), ...unb64url(pairKey)]);
  const digest = await subtle().digest('SHA-256', raw);
  return subtle().importKey('raw', digest, 'AES-GCM', false, ['encrypt', 'decrypt']);
}

export async function sealJSON(key, obj) {
  const iv = globalThis.crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await subtle().encrypt({ name: 'AES-GCM', iv }, key, te.encode(JSON.stringify(obj))));
  const out = new Uint8Array(12 + ct.length); out.set(iv); out.set(ct, 12);
  return 'shomer1:' + b64(out);
}

export async function openJSON(key, text) {
  if (typeof text !== 'string' || !text.startsWith('shomer1:')) throw new Error('not a Shomer note');
  const all = unb64(text.slice(8).trim());
  const pt = await subtle().decrypt({ name: 'AES-GCM', iv: all.slice(0, 12) }, key, all.slice(12));
  return JSON.parse(td.decode(pt));
}

const enc64 = s => b64(te.encode(s));
const dec64 = s => td.decode(unb64(s.replace(/\s/g, '')));

/** The few GitHub "contents" calls the relay needs. */
export class GitHub {
  constructor({ repo, token, fetchImpl = globalThis.fetch.bind(globalThis), api = 'https://api.github.com' }) {
    Object.assign(this, { repo, token, f: fetchImpl, api });
  }
  async call(method, path, body, extra = {}) {
    const r = await this.f(`${this.api}/repos/${this.repo}/contents/${path}`, {
      method, cache: 'no-store',
      headers: { Authorization: `Bearer ${this.token}`, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', ...(body ? { 'Content-Type': 'application/json' } : {}), ...extra },
      body: body ? JSON.stringify(body) : undefined,
    });
    return r;
  }
  async read(path, etag) {
    const r = await this.call('GET', path, null, etag ? { 'If-None-Match': etag } : {});
    if (r.status === 304) return { unchanged: true, etag };
    if (r.status === 404) return null;
    if (!r.ok) throw new Error(`GitHub ${r.status}`);
    const j = await r.json();
    return { text: dec64(j.content || ''), sha: j.sha, etag: r.headers.get('etag') };
  }
  async write(path, text, sha, message = 'shomer') {
    const r = await this.call('PUT', path, { message, content: enc64(text), ...(sha ? { sha } : {}) });
    if (r.status === 409 || r.status === 422) { const cur = await this.read(path); return this.write(path, text, cur?.sha, message); }
    if (!r.ok) throw new Error(`GitHub ${r.status}`);
    return (await r.json()).content.sha;
  }
  async list(dir) {
    const r = await this.call('GET', dir);
    if (r.status === 404) return [];
    if (!r.ok) throw new Error(`GitHub ${r.status}`);
    const j = await r.json();
    return Array.isArray(j) ? j.filter(x => x.type === 'file').map(x => ({ name: x.name, path: x.path, sha: x.sha })) : [];
  }
  async remove(path, sha) {
    const r = await this.call('DELETE', path, { message: 'shomer', sha });
    if (!r.ok && r.status !== 404) throw new Error(`GitHub ${r.status}`);
  }
  /** Check the token can reach the repository and that it is private. */
  async check() {
    const r = await this.f(`${this.api}/repos/${this.repo}`, { headers: { Authorization: `Bearer ${this.token}`, Accept: 'application/vnd.github+json' } });
    if (r.status === 404 || r.status === 401) return { ok: false, error: 'The token cannot see that repository.' };
    if (!r.ok) return { ok: false, error: `GitHub answered ${r.status}.` };
    const j = await r.json();
    if (!j.private) return { ok: false, error: 'Use a private repository.' };
    if (j.permissions && !j.permissions.push) return { ok: false, error: 'The token needs write access to Contents.' };
    return { ok: true };
  }
}
