import { encode } from '../src/shared/qr.js';
import zlib from 'node:zlib'; import fs from 'node:fs';
const crcT = [...Array(256)].map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
const crc = b => { let c = ~0; for (const x of b) c = crcT[(c ^ x) & 255] ^ (c >>> 8); return (~c) >>> 0; };
const chunk = (t, d) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
const [text, out, prefer] = process.argv.slice(2);
const q = encode(text, prefer || 'M'); const S = 8, B = 4, n = (q.size + B * 2) * S;
const raw = Buffer.alloc((n + 1) * n);
for (let y = 0; y < n; y++) { raw[y * (n + 1)] = 0; for (let x = 0; x < n; x++) raw[y * (n + 1) + 1 + x] = q.get(Math.floor(x / S) - B, Math.floor(y / S) - B) ? 0 : 255; }
const ih = Buffer.alloc(13); ih.writeUInt32BE(n, 0); ih.writeUInt32BE(n, 4); ih[8] = 8; ih[9] = 0;
fs.writeFileSync(out, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ih), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
console.log('v' + q.version, q.ecl);
