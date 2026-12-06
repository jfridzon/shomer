// Where things live. SHOMER_ROOT points everything at a folder instead of the real system,
// which is how the tests and `npm run dev` run the whole service without admin rights.

import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

export const ROOT = process.env.SHOMER_ROOT ? path.resolve(process.env.SHOMER_ROOT) : null;
export const SANDBOX = !!ROOT;
export const PLATFORM = process.env.SHOMER_PLATFORM || (process.platform === 'win32' ? 'win' : process.platform === 'darwin' ? 'mac' : 'linux');
export const PORT = Number(process.env.SHOMER_PORT || 47321);
export const LAN_PORT = Number(process.env.SHOMER_LAN_PORT || 47322);
export const SRC = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

const winRoot = process.env.SystemRoot || 'C:\\Windows';
const programData = process.env.ProgramData || 'C:\\ProgramData';

export const DATA = ROOT ? path.join(ROOT, 'data')
  : PLATFORM === 'win' ? path.join(programData, 'Shomer')
  : PLATFORM === 'mac' ? '/Library/Application Support/Shomer'
  : path.join(os.homedir(), '.shomer');

export const HOSTS = ROOT ? path.join(ROOT, 'hosts')
  : PLATFORM === 'win' ? path.join(winRoot, 'System32', 'drivers', 'etc', 'hosts') : '/etc/hosts';

export const MANAGED_PREFS = ROOT ? path.join(ROOT, 'managed') : '/Library/Managed Preferences';
export const REG_FILE = ROOT ? path.join(ROOT, 'policies.reg') : path.join(DATA, 'policies.reg');

export const files = {
  config: path.join(DATA, 'config.json'),
  usage: path.join(DATA, 'usage.json'),
  events: path.join(DATA, 'events.json'),
  token: path.join(DATA, 'token'),
  icons: path.join(DATA, 'icons'),
  log: path.join(DATA, 'shomer.log'),
};
