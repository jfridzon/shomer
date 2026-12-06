// Shomer service. Runs as root (Mac LaunchDaemon) or SYSTEM (Windows scheduled task).
// With SHOMER_ROOT set it runs as a normal user against a sandbox folder instead.

import fs from 'node:fs';
import path from 'node:path';
import { DATA, files, PLATFORM, PORT, LAN_PORT, SRC, SANDBOX } from './paths.js';
import { makeLog } from './store.js';
import { Engine } from './engine.js';
import { Enforcer } from './enforce/index.js';
import { Icons } from './favicons.js';
import { createServers, ensureToken } from './api.js';
import { Relay } from './sync.js';
import { GitHub } from '../core/relay.js';

fs.mkdirSync(DATA, { recursive: true, mode: 0o755 });
const log = makeLog(files.log);
const token = ensureToken(files.token);
const enforcer = new Enforcer({ log });
const engine = new Engine({ files, enforcer, log, platform: PLATFORM }).load();
const icons = new Icons(files.icons, path.join(SRC, 'shared', 'icons'));
const relay = new Relay({ engine, log });
const servers = createServers({
  engine, icons, token, src: SRC, port: PORT, lanPort: LAN_PORT, log,
  onSync: () => relay.kick(),
  checkGithub: g => new GitHub({ repo: g.repo, token: g.token }).check().catch(e => ({ ok: false, error: `Could not reach GitHub (${e.message}).` })),
});
// a phone change through either path also refreshes what the relay publishes
engine.onChange(() => { if (engine.config.sync.github) relay.lastPush = 0; });

let ticking = false;
const tick = async () => {
  if (ticking) return; ticking = true;
  try { await engine.tick(); } catch (e) { log('tick', e); } finally { ticking = false; }
};

async function main() {
  await servers.start();
  log(`Shomer service on 127.0.0.1:${PORT} (${PLATFORM}${SANDBOX ? ', sandbox ' + DATA : ''})`);
  await engine.enforce(null, true);
  setInterval(tick, 1000);
  relay.start();
  if (PLATFORM === 'win' && !SANDBOX) setInterval(async () => { engine.extMedia = await enforcer.mediaPlaying(); }, 10000);
}

const stop = sig => { log('stopping on', sig); try { engine.saveUsage(true); engine.saveEvents(); } catch {} process.exit(0); };
process.on('SIGTERM', () => stop('SIGTERM'));
process.on('SIGINT', () => stop('SIGINT'));
process.on('uncaughtException', e => log('uncaught', e));
process.on('unhandledRejection', e => log('unhandled', e));

main().catch(e => { log('could not start:', e); process.exit(1); });
