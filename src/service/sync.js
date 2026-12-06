// The computer's side of the GitHub relay: read the phone's notes, act on them, publish an update.

import { relayKey, sealJSON, openJSON, GitHub } from '../core/relay.js';
import { handleEnvelope, phoneSnapshot } from './inbox.js';

export class Relay {
  constructor({ engine, log = () => {}, fetchImpl, icons = null, everyMs = 20000 }) {
    Object.assign(this, { engine, log, fetchImpl, icons, everyMs });
    this.results = [];      // outcomes the phone is waiting to see
    this.lastPush = 0; this.lastSig = null; this.timer = null; this.busy = false;
    this.status = { ok: null, error: null, at: 0 };
  }

  client() {
    const g = this.engine.config.sync.github;
    return g && this.engine.config.sync.pairKey ? new GitHub({ repo: g.repo, token: g.token, fetchImpl: this.fetchImpl }) : null;
  }

  async step() {
    if (this.busy) return; this.busy = true;
    try {
      const gh = this.client();
      if (!gh) return;
      const key = await relayKey(this.engine.config.sync.pairKey);
      let fresh = false;
      for (const f of (await gh.list('inbox')).sort((a, b) => a.name.localeCompare(b.name))) {
        let result;
        try {
          const note = await gh.read(f.path);
          const env = await openJSON(key, note.text);
          result = { id: env.id, ...(await handleEnvelope(this.engine, env)) };
        } catch (e) { result = { id: f.name.replace(/\.json$/, ''), status: 'error', error: 'Could not read the request.' }; this.log('relay note', e.message); }
        await gh.remove(f.path, f.sha);
        this.results.unshift({ ...result, at: this.engine.now() }); fresh = true;
      }
      this.results = this.results.slice(0, 20);
      const now = this.engine.now();
      const snap = { ...phoneSnapshot(this.engine), results: this.results };
      const sig = signature(snap);
      // publish what changed, at most once a minute, and a heartbeat every 10 minutes
      if (fresh || now - this.lastPush > 600000 || (sig !== this.lastSig && now - this.lastPush > 60000)) {
        snap.icons = this.iconsFor(this.engine.config);
        await gh.publish('state', 'state.json', await sealJSON(key, snap), 'shomer: update');
        this.lastPush = now; this.lastSig = sig;
      }
      this.status = { ok: true, error: null, at: now };
    } catch (e) {
      this.status = { ok: false, error: e.message, at: this.engine.now() };
      this.log('relay', e.message);
    } finally { this.busy = false; }
  }

  /** The phone can't fetch some sites' icons itself (they refuse other origins), so send the cached ones. */
  iconsFor(c) {
    const out = {};
    if (!this.icons) return out;
    let room = 300000;
    for (const d of new Set([...c.limits.flatMap(l => l.sites), ...c.blocked.map(b => b.domain)])) {
      const u = this.icons.dataURI(d);
      if (u && u.length < room) { out[d] = u; room -= u.length; }
    }
    return out;
  }

  start() { this.stop(); const loop = async () => { await this.step(); this.timer = setTimeout(loop, this.everyMs); }; loop(); }
  stop() { clearTimeout(this.timer); }
  kick() { this.lastPush = 0; setTimeout(() => this.step(), 50); }
}

// What the phone would notice: ignores the clock and counts usage in whole minutes.
function signature(s) {
  return JSON.stringify({ ...s, now: 0, agent: 0, live: s.live && [s.live.host, s.live.counting],
    state: { ...s.state, limits: s.state.limits.map(l => ({ ...l, usedSec: Math.floor(l.usedSec / 60), leftSec: 0 })) } });
}
