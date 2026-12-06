// Passwords and signatures that work the same in Node, in a desktop webview and in a phone browser.
// WebCrypto is used when it is there; plain HTTP pages on a phone (Wi-Fi mode) do not get it,
// so a small SHA-256 / HMAC / PBKDF2 implementation is the fallback. Both give identical bytes.

const te = new TextEncoder();

// ---------- base64
export function b64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s);
}
export function unb64(str) {
  const s = atob(str);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}
export const b64url = bytes => b64(bytes).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
export const unb64url = s => unb64(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4));

export function randomB64(n = 32) {
  const a = new Uint8Array(n);
  globalThis.crypto.getRandomValues(a);
  return b64url(a);
}

/** JSON with sorted keys, so both ends sign the same bytes. */
export function canonical(v) {
  if (v === null || typeof v !== 'object') return JSON.stringify(v);
  if (Array.isArray(v)) return '[' + v.map(canonical).join(',') + ']';
  return '{' + Object.keys(v).filter(k => v[k] !== undefined).sort().map(k => JSON.stringify(k) + ':' + canonical(v[k])).join(',') + '}';
}

export function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

// ---------- SHA-256, HMAC, PBKDF2 in plain JS
const K = new Uint32Array([
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01,
  0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
  0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08,
  0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]);
const IV = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
const W = new Uint32Array(64);

function compress(H, block, off) {
  for (let i = 0; i < 16; i++) W[i] = (block[off + 4 * i] << 24) | (block[off + 4 * i + 1] << 16) | (block[off + 4 * i + 2] << 8) | block[off + 4 * i + 3];
  for (let i = 16; i < 64; i++) {
    const a = W[i - 15], b = W[i - 2];
    const s0 = ((a >>> 7) | (a << 25)) ^ ((a >>> 18) | (a << 14)) ^ (a >>> 3);
    const s1 = ((b >>> 17) | (b << 15)) ^ ((b >>> 19) | (b << 13)) ^ (b >>> 10);
    W[i] = (W[i - 16] + s0 + W[i - 7] + s1) | 0;
  }
  let [a, b, c, d, e, f, g, h] = H;
  for (let i = 0; i < 64; i++) {
    const S1 = ((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7));
    const t1 = (h + S1 + ((e & f) ^ (~e & g)) + K[i] + W[i]) | 0;
    const S0 = ((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10));
    const t2 = (S0 + ((a & b) ^ (a & c) ^ (b & c))) | 0;
    h = g; g = f; f = e; e = (d + t1) | 0; d = c; c = b; b = a; a = (t1 + t2) | 0;
  }
  H[0] = (H[0] + a) | 0; H[1] = (H[1] + b) | 0; H[2] = (H[2] + c) | 0; H[3] = (H[3] + d) | 0;
  H[4] = (H[4] + e) | 0; H[5] = (H[5] + f) | 0; H[6] = (H[6] + g) | 0; H[7] = (H[7] + h) | 0;
}

/** Hash msg starting from state H (already holding `prefixBlocks` 64-byte blocks). */
function finish(H, msg, prefixBlocks = 0) {
  const len = msg.length, total = len + 9 + ((64 - ((len + 9) % 64)) % 64);
  const buf = new Uint8Array(total);
  buf.set(msg); buf[len] = 0x80;
  const bits = (len + prefixBlocks * 64) * 8;
  const dv = new DataView(buf.buffer);
  dv.setUint32(total - 8, Math.floor(bits / 2 ** 32)); dv.setUint32(total - 4, bits >>> 0);
  for (let o = 0; o < total; o += 64) compress(H, buf, o);
  const out = new Uint8Array(32), ov = new DataView(out.buffer);
  for (let i = 0; i < 8; i++) ov.setUint32(4 * i, H[i]);
  return out;
}

export function sha256(msg) { return finish(IV.slice(), msg); }

function hmacState(key) {
  if (key.length > 64) key = sha256(key);
  const ip = new Uint8Array(64).fill(0x36), op = new Uint8Array(64).fill(0x5c);
  for (let i = 0; i < key.length; i++) { ip[i] ^= key[i]; op[i] ^= key[i]; }
  const hi = IV.slice(), ho = IV.slice();
  compress(hi, ip, 0); compress(ho, op, 0);
  return msg => finish(ho.slice(), finish(hi.slice(), msg, 1), 1);
}

export function hmacSha256(key, msg) { return hmacState(key)(msg); }

export function pbkdf2Sha256(password, salt, iter, len = 32) {
  const mac = hmacState(password), out = new Uint8Array(len);
  for (let block = 1, pos = 0; pos < len; block++) {
    const s = new Uint8Array(salt.length + 4); s.set(salt);
    new DataView(s.buffer).setUint32(salt.length, block);
    let u = mac(s); const t = u.slice();
    for (let i = 1; i < iter; i++) { u = mac(u); for (let j = 0; j < 32; j++) t[j] ^= u[j]; }
    out.set(t.subarray(0, Math.min(32, len - pos)), pos); pos += 32;
  }
  return out;
}

// ---------- the API the rest of Shomer uses
const subtle = globalThis.crypto && globalThis.crypto.subtle;
export const PBKDF2_ITER = 210000;

/** The secret derived from a password. The service stores it; a phone recomputes it from the typed password. */
export async function deriveKey(password, salt, iter = PBKDF2_ITER) {
  const pw = te.encode(String(password).normalize('NFKC')), s = unb64url(salt);
  if (subtle) {
    const base = await subtle.importKey('raw', pw, 'PBKDF2', false, ['deriveBits']);
    return b64url(new Uint8Array(await subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt: s, iterations: iter }, base, 256)));
  }
  return b64url(pbkdf2Sha256(pw, s, iter));
}

export async function newSecret(password) {
  const salt = randomB64(16);
  return { salt, iter: PBKDF2_ITER, key: await deriveKey(password, salt) };
}

export async function checkPassword(secret, password) {
  if (!secret || typeof password !== 'string' || !password) return false;
  return safeEqual(await deriveKey(password, secret.salt, secret.iter), secret.key);
}

/** HMAC-SHA256 of a string with a base64url key, as base64url. */
export async function sign(keyB64, text) {
  const key = unb64url(keyB64), msg = te.encode(text);
  if (subtle) {
    const k = await subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    return b64url(new Uint8Array(await subtle.sign('HMAC', k, msg)));
  }
  return b64url(hmacSha256(key, msg));
}

export async function verify(keyB64, text, sig) {
  if (!keyB64 || typeof sig !== 'string') return false;
  return safeEqual(await sign(keyB64, text), sig);
}
