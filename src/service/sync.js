// The computer's side of the GitHub relay: read the phone's notes, act on them, publish an update.

import { relayKey, sealJSON, openJSON, GitHub } from '../core/relay.js';
import { handleEnvelope, phoneSnapshot } from './inbox.js';

export class Relay {
  constructor({ engine, log = () => {}, fetchImpl, everyMs = 20000 }) {
    Object.assign(this, { engine, log, fetchImpl, everyMs });
    this.results = [];      // outcomes the phone is waiting to see
    this.stateSha = null; this.lastPush = 0; this.lastKey = null; this.timer = null; this.busy = false;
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
      if (fresh || now - this.lastPush > 60000) {
        const snap = { ...phoneSnapshot(this.engine), results: this.results };
        this.stateSha = await gh.write('state.json', await sealJSON(key, snap), this.stateSha, 'shomer: update');
        this.lastPush = now;
      }
      this.status = { ok: true, error: null, at: now };
    } catch (e) {
      this.status = { ok: false, error: e.message, at: this.engine.now() };
      this.log('relay', e.message);
    } finally { this.busy = false; }
  }

  start() { this.stop(); const loop = async () => { await this.step(); this.timer = setTimeout(loop, this.everyMs); }; loop(); }
  stop() { clearTimeout(this.timer); }
  kick() { this.lastPush = 0; this.stateSha = null; setTimeout(() => this.step(), 50); }
}
