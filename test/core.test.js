import { test } from 'node:test';
import assert from 'node:assert/strict';
import { normalizeDomain, hostOf, matches } from '../src/core/domains.js';
import { dayKey, inWindow, nextReset, lastDays } from '../src/core/clock.js';
import { defaultConfig, publicConfig } from '../src/core/model.js';
import { validate, classify, apply, describe, CommandError } from '../src/core/commands.js';
import { computeState, blockFor, limitsFor } from '../src/core/rules.js';
import { emptyUsage, addUsage, history, heat, topSites } from '../src/core/usage.js';
import { sha256, hmacSha256, pbkdf2Sha256, deriveKey, newSecret, checkPassword, sign, canonical, unb64url, b64url } from '../src/core/crypto.js';
import { seal, open, checkProof } from '../src/core/remote.js';

const hex = b => Buffer.from(b).toString('hex');
const te = new TextEncoder();
const at = (y, mo, d, h = 12, mi = 0) => new Date(y, mo - 1, d, h, mi).getTime();

test('domains: what people type becomes a bare domain', () => {
  assert.equal(normalizeDomain('https://www.Netflix.com/browse?x=1'), 'netflix.com');
  assert.equal(normalizeDomain('m.youtube.com'), 'youtube.com');
  assert.equal(normalizeDomain('news.ycombinator.com'), 'news.ycombinator.com');
  assert.equal(normalizeDomain('localhost'), null);
  assert.equal(normalizeDomain('192.168.1.4'), null);
  assert.equal(normalizeDomain('not a site'), null);
  assert.equal(normalizeDomain('chrome://settings'), null);
  assert.equal(hostOf('youtube.com/watch?v=1'), 'youtube.com');
  assert.ok(matches('music.youtube.com', 'youtube.com'));
  assert.ok(!matches('notyoutube.com', 'youtube.com'));
});

test('clock: the day starts at the reset hour', () => {
  assert.equal(dayKey(at(2026, 12, 6, 3, 59)), '2026-12-05');
  assert.equal(dayKey(at(2026, 12, 6, 4, 0)), '2026-12-06');
  assert.equal(nextReset(at(2026, 12, 6, 3, 0)), at(2026, 12, 6, 4, 0));
  assert.equal(nextReset(at(2026, 12, 6, 5, 0)), at(2026, 12, 7, 4, 0));
  assert.deepEqual(lastDays(at(2026, 12, 6, 12), 3), ['2026-12-04', '2026-12-05', '2026-12-06']);
});

test('clock: windows, including overnight ones', () => {
  const work = { days: [1, 2, 3, 4, 5], from: '09:00', to: '17:00' };
  assert.ok(inWindow(at(2026, 12, 7, 10), work));          // Monday 10 AM
  assert.ok(!inWindow(at(2026, 12, 6, 10), work));         // Sunday
  assert.ok(!inWindow(at(2026, 12, 7, 17, 0), work));
  const night = { days: [5], from: '23:00', to: '07:00' }; // Friday night only
  assert.ok(inWindow(at(2026, 12, 11, 23, 30), night));    // Friday 11:30 PM
  assert.ok(inWindow(at(2026, 12, 12, 6, 0), night));      // Saturday 6 AM, still Friday's window
  assert.ok(!inWindow(at(2026, 12, 13, 6, 0), night));     // Sunday 6 AM
});

function setup(cmds, now = at(2026, 12, 7, 12)) {
  let c = defaultConfig();
  for (const cmd of cmds) c = apply(c, validate(c, cmd), { now });
  return c;
}

test('commands: validation explains what is wrong', () => {
  const c = defaultConfig();
  assert.throws(() => validate(c, { type: 'limit.add', sites: ['nope'], minutes: 30 }), /not a website/);
  assert.throws(() => validate(c, { type: 'limit.add', sites: ['hulu.com'], minutes: 0 }), /between 1 and 1440/);
  assert.throws(() => validate(c, { type: 'commit.set', level: 'firm' }), /password/);
  assert.throws(() => validate(c, { type: 'bogus' }), CommandError);
  const v = validate(c, { type: 'limit.add', sites: ['https://www.hulu.com/watch', 'hulu.com', 'netflix.com'], minutes: '90' });
  assert.deepEqual(v.sites, ['hulu.com', 'netflix.com']);
  assert.equal(v.name, 'Hulu');
  assert.equal(v.minutes, 90);
});

test('commands: tightening vs loosening', () => {
  const c = setup([{ type: 'limit.add', name: 'Streaming', sites: ['netflix.com'], minutes: 60 }, { type: 'block.add', domain: 'espn.com' }]);
  const l = c.limits[0], b = c.blocked[0];
  const k = cmd => classify(c, validate(c, cmd));
  assert.equal(k({ type: 'limit.update', id: l.id, minutes: 30 }), 'tighten');
  assert.equal(k({ type: 'limit.update', id: l.id, minutes: 90 }), 'loosen');
  assert.equal(k({ type: 'limit.update', id: l.id, sites: ['netflix.com', 'hulu.com'] }), 'tighten');
  assert.equal(k({ type: 'limit.update', id: l.id, sites: ['hulu.com'] }), 'loosen');
  assert.equal(k({ type: 'limit.update', id: l.id, days: [1, 2] }), 'loosen');
  assert.equal(k({ type: 'limit.update', id: l.id, name: 'TV' }), 'neutral');
  assert.equal(k({ type: 'limit.extend', id: l.id, minutes: 15 }), 'loosen');
  assert.equal(k({ type: 'limit.remove', id: l.id }), 'loosen');
  assert.equal(k({ type: 'block.update', id: b.id, on: false }), 'loosen');
  assert.equal(k({ type: 'block.update', id: b.id, window: { from: '09:00', to: '17:00' } }), 'loosen');
  assert.equal(k({ type: 'focus.start', minutes: 25 }), 'tighten');
  assert.equal(k({ type: 'quiet.set', on: true }), 'tighten');
  assert.equal(k({ type: 'adult.set', on: true }), 'tighten');
  assert.equal(k({ type: 'commit.set', level: 'firm', newPassword: 'x' }), 'tighten');
  assert.equal(k({ type: 'settings.set', resetHour: 6 }), 'loosen');
  assert.equal(k({ type: 'settings.set', deviceName: 'Work laptop' }), 'neutral');
});

test('commands: describe reads like a person wrote it', () => {
  const c = setup([{ type: 'limit.add', name: 'Streaming', sites: ['netflix.com'], minutes: 90 }]);
  assert.equal(describe(c, validate(c, { type: 'limit.extend', id: c.limits[0].id, minutes: 15 })), 'Give Streaming 15m more today');
  assert.equal(describe(c, validate(c, { type: 'limit.update', id: c.limits[0].id, minutes: 60 })), 'Streaming: 1h 30m → 1h a day');
});

test('rules: a limit blocks its sites once the time is used', () => {
  const now = at(2026, 12, 7, 12);
  const c = setup([{ type: 'limit.add', name: 'Streaming', sites: ['netflix.com', 'hulu.com'], minutes: 30 }], now);
  const u = emptyUsage();
  const ids = limitsFor(c, 'www.netflix.com');
  assert.equal(ids.length, 1);
  addUsage(u, { now, resetHour: 4, site: 'netflix.com', limitIds: ids, seconds: 29 * 60 });
  let s = computeState(c, u, now);
  assert.equal(s.limits[0].status, 'low');
  assert.equal(blockFor(s, 'www.netflix.com'), null);
  addUsage(u, { now, resetHour: 4, site: 'netflix.com', limitIds: ids, seconds: 60 });
  s = computeState(c, u, now);
  assert.equal(s.limits[0].status, 'off');
  assert.equal(blockFor(s, 'www.hulu.com').reason, 'limit');
  assert.equal(blockFor(s, 'www.hulu.com').until, at(2026, 12, 8, 4));
  // fifteen more minutes today unblocks; tomorrow it starts over
  const c2 = apply(c, validate(c, { type: 'limit.extend', id: c.limits[0].id, minutes: 15 }), { now });
  assert.equal(computeState(c2, u, now).limits[0].status, 'ok');
  assert.equal(computeState(c, u, at(2026, 12, 8, 5)).limits[0].status, 'ok');
});

test('rules: focus, quiet hours and schedules', () => {
  const now = at(2026, 12, 7, 10); // Monday
  let c = setup([
    { type: 'limit.add', name: 'Twitch', sites: ['twitch.tv'], minutes: 60 },
    { type: 'block.add', domain: 'espn.com', window: { days: [1, 2, 3, 4, 5], from: '09:00', to: '17:00' } },
    { type: 'block.add', domain: 'draftkings.com' },
  ], now);
  let s = computeState(c, emptyUsage(), now);
  assert.equal(blockFor(s, 'espn.com').reason, 'schedule');
  assert.equal(blockFor(s, 'draftkings.com').reason, 'always');
  assert.equal(blockFor(s, 'twitch.tv'), null);
  c = apply(c, validate(c, { type: 'focus.start', minutes: 60 }), { now });
  s = computeState(c, emptyUsage(), now + 6e4);
  assert.equal(blockFor(s, 'twitch.tv').reason, 'focus');
  assert.equal(computeState(c, emptyUsage(), now + 61 * 6e4).focus, null);
  c = apply(c, validate(c, { type: 'quiet.set', on: true, from: '23:00', to: '07:00' }), { now });
  assert.equal(blockFor(computeState(c, emptyUsage(), at(2026, 12, 7, 23, 30)), 'twitch.tv').reason, 'quiet');
  assert.equal(blockFor(computeState(c, emptyUsage(), at(2026, 12, 8, 8)), 'twitch.tv'), null);
});

test('usage: history, heat map and top sites', () => {
  const now = at(2026, 12, 7, 12), u = emptyUsage();
  addUsage(u, { now, resetHour: 4, site: 'twitch.tv', limitIds: ['a'], seconds: 600 });
  addUsage(u, { now: now - 864e5, resetHour: 4, site: 'twitch.tv', limitIds: ['a'], seconds: 1200 });
  assert.deepEqual(history(u, 'a', now, 4, 3), [0, 20, 10]);
  assert.equal(heat(u, now, 4)[1][12], 10);
  assert.deepEqual(topSites(u, now, 4), [{ site: 'twitch.tv', minutes: 30 }]);
});

test('crypto: SHA-256, HMAC and PBKDF2 match the published test vectors', async () => {
  assert.equal(hex(sha256(te.encode('abc'))), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  assert.equal(hex(sha256(te.encode('a'.repeat(200)))), require256('a'.repeat(200)));
  assert.equal(hex(hmacSha256(te.encode('Jefe'), te.encode('what do ya want for nothing?'))), '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843');
  assert.equal(hex(pbkdf2Sha256(te.encode('password'), te.encode('salt'), 1)), '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
  assert.equal(hex(pbkdf2Sha256(te.encode('password'), te.encode('salt'), 4096)), 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
});

function require256(s) { return createHash('sha256').update(s).digest('hex'); }
import { createHash, createHmac } from 'node:crypto';

test('crypto: the plain-JS path and WebCrypto agree', async () => {
  const salt = b64url(te.encode('pepper-salt-1234'));
  const viaSubtle = await deriveKey('correct horse', salt, 1000);
  assert.equal(b64url(pbkdf2Sha256(te.encode('correct horse'), unb64url(salt), 1000)), viaSubtle);
  const key = b64url(te.encode('k'.repeat(32)));
  assert.equal(await sign(key, 'hello'), b64url(createHmac('sha256', Buffer.from('k'.repeat(32))).update('hello').digest()));
  const sec = await newSecret('1234');
  assert.ok(await checkPassword(sec, '1234'));
  assert.ok(!(await checkPassword(sec, '1235')));
  assert.equal(canonical({ b: 1, a: [2, { d: 1, c: 2 }] }), '{"a":[2,{"c":2,"d":1}],"b":1}');
});

test('remote: phone commands are signed, fresh, single-use and prove the password', async () => {
  const pairKey = b64url(new Uint8Array(32).fill(7));
  const secret = { salt: b64url(te.encode('s1')), iter: 1000 };
  secret.key = await deriveKey('9876', secret.salt, secret.iter);
  const cmd = { type: 'limit.extend', id: 'l1', minutes: 15 };
  const env = await seal(pairKey, { cmd, from: 'Pixel 9', password: '9876', secret });
  const seen = new Map();
  const r = await open(pairKey, env, { seen });
  assert.ok(r.ok);
  assert.ok(await checkProof(secret, r.body, r.proof));
  assert.equal((await open(pairKey, env, { seen })).error, 'Request already used.');
  const wrongPw = await seal(pairKey, { cmd, from: 'x', password: '0000', secret });
  const r2 = await open(pairKey, wrongPw, {});
  assert.ok(!(await checkProof(secret, r2.body, r2.proof)));
  const tampered = { ...env, id: 'other', cmd: { ...cmd, minutes: 240 } };
  assert.equal((await open(pairKey, tampered, {})).error, 'Not signed by a paired phone.');
  assert.equal((await open(pairKey, env, { now: env.ts + 16 * 6e4 })).error, 'Request expired.');
});

test('public config never carries secrets', async () => {
  const c = defaultConfig();
  c.commitment.password = await newSecret('1234');
  c.sync.pairKey = 'secret'; c.sync.github = { repo: 'a/b', token: 'github_pat_xxx' };
  const p = JSON.stringify(publicConfig(c));
  assert.ok(!p.includes(c.commitment.password.key));
  assert.ok(!p.includes('github_pat_xxx'));
  assert.ok(!p.includes('"secret"'));
});
