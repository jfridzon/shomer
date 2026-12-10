// The whole service against a temporary folder: no admin rights, no real hosts file.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';

const ROOT = fs.mkdtempSync(path.join(os.tmpdir(), 'shomer-test-'));
process.env.SHOMER_ROOT = ROOT;
process.env.SHOMER_QUIET = '1';

let M; // modules, imported after the sandbox is set
before(async () => {
  M = {
    paths: await import('../src/service/paths.js'),
    engine: await import('../src/service/engine.js'),
    enforce: await import('../src/service/enforce/index.js'),
    hosts: await import('../src/service/enforce/hosts.js'),
    pol: await import('../src/service/enforce/policies.js'),
    api: await import('../src/service/api.js'),
    inbox: await import('../src/service/inbox.js'),
    sync: await import('../src/service/sync.js'),
    remote: await import('../src/core/remote.js'),
    relay: await import('../src/core/relay.js'),
    crypto: await import('../src/core/crypto.js'),
  };
});

function makeEngine(start = new Date(2026, 11, 7, 12, 0).getTime()) {
  const dir = fs.mkdtempSync(path.join(ROOT, 'e-'));
  const files = { config: path.join(dir, 'config.json'), usage: path.join(dir, 'usage.json'), events: path.join(dir, 'events.json') };
  const clock = { t: start };
  const applied = [];
  const enforcer = { apply: async r => { applied.push(r); return { hosts: true, policies: true }; } };
  const engine = new M.engine.Engine({ files, enforcer, now: () => clock.t, platform: 'mac' }).load();
  return { engine, clock, applied, files };
}

const setupFirm = { type: 'setup.finish', deviceName: 'Test Mac', limits: [{ name: 'Twitch', sites: ['twitch.tv'], minutes: 2 }], blocked: ['draftkings.com'], adult: false, level: 'firm', newPassword: '2468' };

test('setup, then loosening needs the password and waits 15 minutes', async () => {
  const { engine, clock } = makeEngine();
  assert.equal((await engine.submit(setupFirm)).status, 'applied');
  assert.ok(engine.config.setupDone);
  assert.equal(engine.config.commitment.password.key.length, 43);
  const id = engine.config.limits[0].id;
  assert.equal((await engine.submit({ type: 'limit.update', id, minutes: 1 })).status, 'applied'); // tighter: no password
  assert.equal((await engine.submit({ type: 'limit.extend', id, minutes: 10 })).status, 'needs_auth');
  assert.equal((await engine.submit({ type: 'limit.extend', id, minutes: 10 }, { password: '0000' })).status, 'wrong_password');
  const r = await engine.submit({ type: 'limit.extend', id, minutes: 10 }, { password: '2468' });
  assert.equal(r.status, 'pending');
  assert.equal(r.applyAt, clock.t + 15 * 6e4);
  assert.equal(engine.config.bonus.length, 0);
  clock.t += 15 * 6e4; await engine.tick();
  assert.equal(engine.config.bonus.length, 1);
  assert.equal(engine.config.pending.length, 0);
  assert.ok(engine.events.some(e => e.kind === 'applied'));
});

test('cancelling a waiting change counts as tightening', async () => {
  const { engine } = makeEngine();
  await engine.submit(setupFirm);
  const r = await engine.submit({ type: 'adult.set', on: true });
  assert.equal(r.status, 'applied');
  const p = await engine.submit({ type: 'adult.set', on: false }, { password: '2468' });
  assert.equal(p.status, 'pending');
  assert.equal((await engine.submit({ type: 'pending.cancel', id: p.id })).status, 'applied');
  assert.equal(engine.config.pending.length, 0);
  assert.equal(engine.config.adult.on, true);
});

test('five wrong passwords lock password entry for ten minutes', async () => {
  const { engine, clock } = makeEngine();
  await engine.submit(setupFirm);
  const id = engine.config.limits[0].id;
  for (let i = 0; i < 5; i++) await engine.submit({ type: 'limit.remove', id }, { password: 'nope' });
  assert.equal((await engine.submit({ type: 'limit.remove', id }, { password: '2468' })).status, 'locked_out');
  clock.t += 11 * 6e4;
  assert.equal((await engine.submit({ type: 'limit.remove', id }, { password: '2468' })).status, 'pending');
});

test('time counts only while a limited site is in front and you are active, then it blocks', async () => {
  const { engine, clock, applied } = makeEngine();
  await engine.submit({ ...setupFirm, level: 'off', newPassword: undefined });
  await engine.tick();
  const step = async (n, sample) => { for (let i = 0; i < n; i++) { clock.t += 1000; engine.report(sample); await engine.tick(); } };
  await step(30, { url: 'https://www.twitch.tv/somebody', app: 'Google Chrome', idle: 3 });
  await step(30, { url: 'https://www.twitch.tv/somebody', app: 'Google Chrome', idle: 600 }); // walked away
  await step(30, { url: 'https://example.com', app: 'Google Chrome', idle: 1 });              // other site
  let l = engine.snapshot().state.limits[0];
  assert.ok(Math.abs(l.usedSec - 30) <= 1, `used ${l.usedSec}`);
  await step(30, { url: 'https://www.twitch.tv/x', app: 'Safari', idle: 900, media: true });   // watching video
  await step(65, { url: 'https://www.twitch.tv/x', app: 'Safari', idle: 0 });
  l = engine.snapshot().state.limits[0];
  assert.equal(l.status, 'off');
  const r = engine.report({ url: 'https://clips.twitch.tv/abc', app: 'Safari', idle: 0 });
  assert.equal(r.block.reason, 'limit');
  assert.equal(r.block.domain, 'twitch.tv');
  assert.ok(applied.at(-1).blocked.includes('twitch.tv'));
  assert.ok(applied.at(-1).blocked.includes('draftkings.com'));
  assert.ok(engine.events.some(e => e.kind === 'limit'));
  assert.ok(engine.events.some(e => e.kind === 'blocked'));
  // nothing is blocked before setup is finished
  const fresh = makeEngine();
  assert.equal(fresh.engine.report({ url: 'https://draftkings.com' }).block, null);
});

test('state survives a restart', async () => {
  const { engine, files, clock } = makeEngine();
  await engine.submit({ ...setupFirm, level: 'off', newPassword: undefined });
  engine.report({ url: 'https://twitch.tv', idle: 0 }); await engine.tick(); clock.t += 5000; engine.report({ url: 'https://twitch.tv', idle: 0 }); await engine.tick();
  engine.saveUsage(true);
  const again = new M.engine.Engine({ files, enforcer: { apply: async () => ({}) }, now: () => clock.t }).load();
  assert.equal(again.config.limits[0].name, 'Twitch');
  assert.ok(again.snapshot().state.limits[0].usedSec >= 5);
});

test('hosts file: your own lines stay exactly as they were', () => {
  const mine = '127.0.0.1\tlocalhost\r\n# my comment\r\n10.0.0.2 nas.local\r\n';
  const a = M.hosts.render(mine, ['twitch.tv']);
  assert.ok(a.startsWith(mine.trimEnd()));
  assert.ok(a.includes('0.0.0.0 www.twitch.tv\r\n'));
  assert.equal(M.hosts.render(a, ['twitch.tv']), a);
  assert.equal(M.hosts.render(a, []), mine);
});

test('enforcer in the sandbox writes hosts and Mac policies, and clears them', async () => {
  fs.writeFileSync(M.paths.HOSTS, '127.0.0.1 localhost\n');
  const e = new M.enforce.Enforcer({ platform: 'mac', sandbox: true });
  // a policy file someone else manages is never touched
  fs.mkdirSync(M.paths.MANAGED_PREFS, { recursive: true });
  fs.writeFileSync(path.join(M.paths.MANAGED_PREFS, 'com.microsoft.Edge.plist'), '<plist><dict><key>CompanyPolicy</key><true/></dict></plist>');
  await e.apply({ blocked: ['twitch.tv'], adult: true, privateWindows: true, guard: true, ruleCount: 1 });
  assert.match(fs.readFileSync(M.paths.HOSTS, 'utf8'), /0\.0\.0\.0 twitch\.tv/);
  const chrome = fs.readFileSync(path.join(M.paths.MANAGED_PREFS, 'com.google.Chrome.plist'), 'utf8');
  assert.match(chrome, /<key>URLBlocklist<\/key>\s*<array>\s*<string>twitch\.tv<\/string>/);
  assert.match(chrome, /family\.cloudflare-dns\.com/);
  assert.match(chrome, /<key>IncognitoModeAvailability<\/key>\s*<integer>1<\/integer>/);
  assert.match(fs.readFileSync(path.join(M.paths.MANAGED_PREFS, 'org.mozilla.firefox.plist'), 'utf8'), /\*:\/\/\*\.twitch\.tv\/\*/);
  assert.match(fs.readFileSync(path.join(M.paths.MANAGED_PREFS, 'com.microsoft.Edge.plist'), 'utf8'), /CompanyPolicy/);
  await e.clear();
  assert.equal(fs.readFileSync(M.paths.HOSTS, 'utf8'), '127.0.0.1 localhost\n');
  assert.ok(!fs.existsSync(path.join(M.paths.MANAGED_PREFS, 'com.google.Chrome.plist')));
  assert.ok(fs.existsSync(path.join(M.paths.MANAGED_PREFS, 'com.microsoft.Edge.plist')));
});

test('Windows policies: one .reg file that sets and later removes exactly our values', () => {
  const on = M.pol.regFile({ blocked: ['twitch.tv', 'espn.com'], adult: true, privateWindows: true, guard: true, ruleCount: 2 });
  assert.match(on, /\[HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\Google\\Chrome\\URLBlocklist\]\r\n"1"="twitch\.tv"\r\n"2"="espn\.com"/);
  assert.match(on, /\[HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\Microsoft\\Edge\][^[]*"InPrivateModeAvailability"=dword:00000001/);
  assert.match(on, /"ExtensionSettings"="\{\\"\*\\":\{\\"blocked_permissions\\":\[\\"proxy\\"\]\}\}"/);
  assert.match(on, /Mozilla\\Firefox\\DNSOverHTTPS\]\r\n"Enabled"=dword:00000001/);
  const off = M.pol.regFile({ blocked: [], adult: false, privateWindows: false, guard: false, ruleCount: 0 });
  assert.match(off, /\[-HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\Google\\Chrome\\URLBlocklist\]/);
  assert.match(off, /"DnsOverHttpsMode"=-/);
  assert.ok(!/"1"=/.test(off));
  const bytes = M.pol.regBytes(on);
  assert.deepEqual([...bytes.subarray(0, 2)], [0xff, 0xfe]);
});

test('phone envelopes: tighten freely, loosen only with the password', async () => {
  const { engine, clock } = makeEngine();
  await engine.submit(setupFirm);
  engine.config.sync.pairKey = M.crypto.randomB64(32);
  const now = clock.t; const realNow = Date.now; Date.now = () => now; // envelopes carry the phone's clock
  try {
    const sec = { salt: engine.config.commitment.password.salt, iter: engine.config.commitment.password.iter };
    const hello = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'hello' }, from: 'Pixel 9' });
    assert.equal((await M.inbox.handleEnvelope(engine, hello)).status, 'applied');
    assert.equal(engine.config.phones[0].name, 'Pixel 9');
    const focus = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'focus.start', minutes: 25 }, from: 'Pixel 9' });
    assert.equal((await M.inbox.handleEnvelope(engine, focus)).status, 'applied');
    assert.equal(engine.config.focus.from, 'Pixel 9');
    const end = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'focus.end' }, from: 'Pixel 9' });
    assert.equal((await M.inbox.handleEnvelope(engine, end)).status, 'needs_auth');
    const end2 = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'focus.end' }, from: 'Pixel 9', password: '2468', secret: sec });
    assert.equal((await M.inbox.handleEnvelope(engine, end2)).status, 'pending');
    const setPw = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'commit.set', level: 'firm', newPassword: '1111' }, from: 'Pixel 9' });
    assert.equal((await M.inbox.handleEnvelope(engine, setPw)).error, 'Passwords can only be set on the computer.');
    const forged = await M.remote.seal(M.crypto.randomB64(32), { cmd: { type: 'focus.start', minutes: 30 }, from: 'Pixel 9' });
    assert.equal((await M.inbox.handleEnvelope(engine, forged)).status, 'error');
  } finally { Date.now = realNow; }
});

async function json(url, opts = {}) {
  const r = await fetch(url, opts);
  return { status: r.status, body: await r.json().catch(() => null) };
}

test('HTTP: token, host check, commands, signed phone reads', async () => {
  const { engine } = makeEngine(Date.now());
  const token = M.crypto.randomB64(32);
  const icons = { get: async () => null };
  const srv = M.api.createServers({ engine, icons, token, src: M.paths.SRC, port: 0, lanPort: 0, log: () => {} });
  await new Promise(r => srv.local.listen(0, '127.0.0.1', r));
  await new Promise(r => srv.lan.listen(0, '127.0.0.1', r));
  const port = srv.local.address().port, lanPort = srv.lan.address().port;
  // the host check compares against the configured port, so rebuild with the real one
  srv.stop();
  const s2 = M.api.createServers({ engine, icons, token, src: M.paths.SRC, port, lanPort, log: () => {} });
  await new Promise(r => s2.local.listen(port, '127.0.0.1', r));
  await new Promise(r => s2.lan.listen(lanPort, '127.0.0.1', r));
  try {
    const base = `http://127.0.0.1:${port}`, auth = { Authorization: `Bearer ${token}` };
    assert.equal((await json(`${base}/api/state`)).status, 401);
    const rebind = await new Promise(r => http.get({ host: '127.0.0.1', port, path: '/api/state', headers: { ...auth, Host: 'evil.example' } }, res => { res.resume(); r(res.statusCode); }));
    assert.equal(rebind, 421);
    const st = await json(`${base}/api/state`, { headers: auth });
    assert.equal(st.status, 200);
    assert.equal(st.body.config.setupDone, false);
    const bad = await json(`${base}/api/command`, { method: 'POST', headers: auth, body: JSON.stringify({ cmd: { type: 'limit.add', sites: ['x'], minutes: 5 } }) });
    assert.equal(bad.status, 400); assert.match(bad.body.error, /not a website/);
    const ok = await json(`${base}/api/command`, { method: 'POST', headers: auth, body: JSON.stringify({ cmd: { ...setupFirm, level: 'off', newPassword: undefined } }) });
    assert.equal(ok.body.status, 'applied');
    assert.ok(!JSON.stringify((await json(`${base}/api/state`, { headers: auth })).body).includes('"key"'));
    const html = await fetch(`${base}/app/`); assert.equal(html.status, 200);
    assert.equal((await fetch(`${base}/app/../service/main.js`)).status, 404);
    for (const p of ['/core/%2e%2e/service/main.js', '/core/..%2fservice/main.js', '/shared/%2e%2e%2fservice%2fmain.js']) assert.ok([403, 404].includes((await fetch(base + p)).status), p);
    // icons: the token, or a signature for that one site; nothing for a page probing what is cached
    assert.equal((await fetch(`${base}/api/icon?d=twitch.tv`)).status, 401);
    assert.equal((await fetch(`${base}/api/icon?d=twitch.tv&k=${token}`)).status, 404); // allowed (the stub has no icon)
    assert.equal((await fetch(`${base}/api/icon?d=twitch.tv&s=${M.api.iconSig(token, 'twitch.tv')}`)).status, 404);
    assert.equal((await fetch(`${base}/api/icon?d=youtube.com&s=${M.api.iconSig(token, 'twitch.tv')}`)).status, 401);
    // Wi-Fi port: closed until turned on, then only signed reads
    const lan = `http://127.0.0.1:${lanPort}`;
    assert.equal((await json(`${lan}/api/remote/state`)).status, 403);
    await engine.submit({ type: 'sync.set', lan: true });
    const pair = await json(`${base}/api/pair`, { method: 'POST', headers: auth });
    assert.match(pair.body.link, /#p=/);
    assert.equal((await json(`${lan}/api/remote/state?ts=1&sig=x`)).status, 401);
    const { ts, sig } = await M.remote.signRead(engine.config.sync.pairKey, '/api/remote/state');
    const ps = await json(`${lan}/api/remote/state?ts=${ts}&sig=${encodeURIComponent(sig)}`);
    assert.equal(ps.status, 200);
    assert.equal(ps.body.config.deviceName, 'Test Mac');
    assert.equal(ps.body.days.length, 7);
    const isig = ps.body.iconSigs['twitch.tv'];
    assert.equal((await fetch(`${lan}/api/icon?d=twitch.tv`)).status, 401);
    assert.equal((await fetch(`${lan}/api/icon?d=twitch.tv&s=${isig}`)).status, 404); // allowed (the stub has no icon)
    assert.equal((await fetch(`${lan}/api/icon?d=draftkings.com&s=${isig}`)).status, 401);
    const env = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'focus.start', minutes: 30 }, from: 'iPhone' });
    assert.equal((await json(`${lan}/api/remote/command`, { method: 'POST', body: JSON.stringify(env) })).body.status, 'applied');
    assert.equal((await fetch(`${lan}/app/`)).status, 404); // the desktop app is not served to the network
  } finally { s2.stop(); }
});

test('GitHub relay: encrypted notes in, encrypted state out', async () => {
  const { engine } = makeEngine(Date.now());
  await engine.submit({ ...setupFirm, level: 'off', newPassword: undefined });
  engine.config.sync.pairKey = M.crypto.randomB64(32);
  engine.config.sync.github = { repo: 'me/shomer-sync', token: 'github_pat_' + 'x'.repeat(30) };
  // a tiny in-memory GitHub
  const repo = new Map(), git = new Map(), branches = new Map(); let n = 0;
  const fake = async (url, opt = {}) => {
    const u = new URL(url), rest = decodeURIComponent(u.pathname.replace(/^\/repos\/me\/shomer-sync\//, ''));
    const res = (status, body) => ({ status, ok: status < 300, headers: { get: () => null }, json: async () => body });
    const body = opt.body ? JSON.parse(opt.body) : null;
    if (rest.startsWith('git/')) {
      const sha = 'g' + (++n);
      if (rest === 'git/refs') { branches.set(body.ref.replace('refs/heads/', ''), body.sha); return res(201, {}); }
      if (rest.startsWith('git/refs/heads/')) { const b = rest.slice(15); if (!branches.has(b)) return res(422, {}); branches.set(b, body.sha); return res(200, {}); }
      git.set(sha, body); return res(201, { sha });
    }
    const p = rest.replace(/^contents\//, ''), ref = u.searchParams.get('ref');
    if (ref) {
      if (!branches.has(ref)) return res(404, {});
      const commit = git.get(branches.get(ref));
      assert.deepEqual(commit.parents, []); // every update replaces the last; no history piles up
      const entry = git.get(commit.tree).tree.find(t => t.path === p);
      return entry ? res(200, { content: git.get(entry.sha).content, sha: entry.sha }) : res(404, {});
    }
    if (opt.method === 'PUT') { const sha = 'sha' + (++n); repo.set(p, { content: JSON.parse(opt.body).content, sha }); return res(201, { content: { sha } }); }
    if (opt.method === 'DELETE') { repo.delete(p); return res(200, {}); }
    if (repo.has(p)) return res(200, { content: repo.get(p).content, sha: repo.get(p).sha });
    const kids = [...repo.keys()].filter(k => k.startsWith(p + '/'));
    return kids.length ? res(200, kids.map(k => ({ type: 'file', name: k.split('/').pop(), path: k, sha: repo.get(k).sha }))) : res(404, {});
  };
  const phone = new M.relay.GitHub({ repo: 'me/shomer-sync', token: 't', fetchImpl: fake });
  const key = await M.relay.relayKey(engine.config.sync.pairKey);
  const env = await M.remote.seal(engine.config.sync.pairKey, { cmd: { type: 'focus.start', minutes: 45 }, from: 'Pixel 9' });
  await phone.write(`inbox/${Date.now()}-${env.id}.json`, await M.relay.sealJSON(key, env));
  assert.ok(!JSON.stringify([...repo.values()]).includes('focus.start')); // GitHub sees ciphertext only
  const icons = { dataURI: d => d === 'youtube.com' ? 'data:image/png;base64,AAAA' : null };
  engine.config.limits = [{ id: 'l1', name: 'YouTube', sites: ['youtube.com'], minutes: 30, days: [0, 1, 2, 3, 4, 5, 6] }];
  const relay = new M.sync.Relay({ engine, fetchImpl: fake, icons });
  await relay.step();
  assert.equal(engine.config.focus.minutes, 45);
  assert.equal([...repo.keys()].filter(k => k.startsWith('inbox/')).length, 0);
  const state = await M.relay.openJSON(key, (await phone.read('state.json', null, 'state')).text);
  assert.deepEqual(state.icons, { 'youtube.com': 'data:image/png;base64,AAAA' });
  assert.equal(state.results[0].id, env.id);
  assert.equal(state.results[0].status, 'applied');
  assert.equal(state.config.deviceName, 'Test Mac');
});

test('HTTP: blocked landing page serves new interactive page and agent receives sublimit/limit block', async () => {
  const { engine, clock } = makeEngine(Date.now());
  await engine.submit({
    type: 'setup.finish', deviceName: 'Test Mac',
    limits: [{ name: 'Social', sites: ['instagram.com', 'tiktok.com'], minutes: 60, sublimits: { 'instagram.com': 1 } }],
    blocked: [], adult: false, level: 'off',
  });
  const token = M.crypto.randomB64(32);
  const srv = M.api.createServers({ engine, icons: { get: async () => null }, token, src: M.paths.SRC, port: 0, lanPort: 0, log: () => {} });
  await new Promise(r => srv.local.listen(0, '127.0.0.1', r));
  const port = srv.local.address().port;
  srv.stop();
  const s2 = M.api.createServers({ engine, icons: { get: async () => null }, token, src: M.paths.SRC, port, lanPort: 0, log: () => {} });
  await new Promise(r => s2.local.listen(port, '127.0.0.1', r));
  try {
    const base = `http://127.0.0.1:${port}`, auth = { Authorization: `Bearer ${token}` };
    const page = await fetch(`${base}/blocked?d=instagram.com&r=sublimit`);
    assert.equal(page.status, 200);
    const body = await page.text();
    assert.match(body, /particles/);
    assert.match(body, /Customize lock/);

    for (let i = 0; i < 65; i++) {
      clock.t += 1000;
      engine.report({ url: 'https://www.instagram.com/reel/1', idle: 0 });
      await engine.tick();
    }
    const rIg = await json(`${base}/api/agent`, { method: 'POST', headers: auth, body: JSON.stringify({ url: 'https://instagram.com', app: 'Safari', idle: 0 }) });
    assert.equal(rIg.body.block?.reason, 'sublimit');
    const rTt = await json(`${base}/api/agent`, { method: 'POST', headers: auth, body: JSON.stringify({ url: 'https://tiktok.com', app: 'Safari', idle: 0 }) });
    assert.equal(rTt.body.block, null);

    // /api/blocked-status requires a valid HMAC signature and flips blocked: false once lifted
    const sigTt = M.api.iconSig(token, 'tiktok.com');
    const sigIg = M.api.iconSig(token, 'instagram.com');
    const badStatus = await fetch(`${base}/api/blocked-status?d=instagram.com&s=bad`);
    assert.equal(badStatus.status, 401);
    const stIg = await json(`${base}/api/blocked-status?d=instagram.com&s=${encodeURIComponent(sigIg)}`);
    assert.equal(stIg.body.blocked, true);
    const stTt = await json(`${base}/api/blocked-status?d=tiktok.com&s=${encodeURIComponent(sigTt)}`);
    assert.equal(stTt.body.blocked, false);
    await engine.submit({ type: 'focus.start', minutes: 10 });
    const stTtFocus = await json(`${base}/api/blocked-status?d=tiktok.com&s=${encodeURIComponent(sigTt)}`);
    assert.equal(stTtFocus.body.blocked, true);
    await engine.submit({ type: 'focus.end' });
    const stTtAfter = await json(`${base}/api/blocked-status?d=tiktok.com&s=${encodeURIComponent(sigTt)}`);
    assert.equal(stTtAfter.body.blocked, false);
  } finally { s2.stop(); }
});
