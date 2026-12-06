// Turns "these domains are blocked" into hosts file lines and browser policies, on Mac or Windows.

import fs from 'node:fs';
import { execFile } from 'node:child_process';
import { HOSTS, MANAGED_PREFS, REG_FILE, PLATFORM, SANDBOX } from '../paths.js';
import { applyHosts } from './hosts.js';
import { applyMac, regFile, regBytes } from './policies.js';

function run(cmd, args, timeout = 15000) {
  return new Promise(resolve => execFile(cmd, args, { timeout, windowsHide: true }, (err, stdout, stderr) =>
    resolve({ ok: !err, out: String(stdout || ''), err: String(stderr || (err && err.message) || '') })));
}

export class Enforcer {
  constructor({ log = () => {}, platform = PLATFORM, sandbox = SANDBOX } = {}) {
    Object.assign(this, { log, platform, sandbox, lastReg: null });
  }

  /** rules: {blocked: [domains], adult, privateWindows, guard, ruleCount} */
  async apply(rules) {
    const res = { hosts: false, policies: false };
    try { res.hosts = applyHosts(HOSTS, rules.blocked); }
    catch (e) { this.log('hosts file not writable:', e.message); }
    if (res.hosts) await this.flushDns();

    if (this.platform === 'mac') {
      try {
        fs.mkdirSync(MANAGED_PREFS, { recursive: true });
        const changed = applyMac(MANAGED_PREFS, rules);
        res.policies = changed.length > 0;
        if (res.policies && !this.sandbox) await run('/usr/bin/killall', ['cfprefsd']);
      } catch (e) { this.log('browser policies failed:', e.message); }
    } else if (this.platform === 'win') {
      const text = regFile(rules);
      if (text !== this.lastReg) {
        try {
          fs.writeFileSync(REG_FILE, regBytes(text));
          if (!this.sandbox) {
            const r = await run('reg.exe', ['import', REG_FILE]);
            if (!r.ok) throw new Error(r.err);
          }
          this.lastReg = text; res.policies = true;
        } catch (e) { this.log('browser policies failed:', e.message); }
      }
    }
    return res;
  }

  async flushDns() {
    if (this.sandbox) return;
    if (this.platform === 'mac') { await run('/usr/bin/dscacheutil', ['-flushcache']); await run('/usr/bin/killall', ['-HUP', 'mDNSResponder']); }
    else if (this.platform === 'win') await run('ipconfig.exe', ['/flushdns']);
  }

  /** Remove everything Shomer added (used by uninstall). */
  async clear() {
    this.lastReg = null;
    return this.apply({ blocked: [], adult: false, privateWindows: false, guard: false, ruleCount: 0 });
  }

  /** Is a browser playing video? Windows only; the Mac agent reports this itself. */
  async mediaPlaying() {
    if (this.platform !== 'win' || this.sandbox) return false;
    const r = await run('powercfg.exe', ['/requests'], 8000);
    if (!r.ok) return false;
    const display = r.out.split(/\r?\n(?=[A-Z]+:)/).find(s => s.startsWith('DISPLAY:')) || '';
    return /(chrome|msedge|brave|firefox|opera|vivaldi)\.exe/i.test(display);
  }
}
