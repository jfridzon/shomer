// Removes everything Shomer put into the system (hosts lines, browser policies). The uninstallers run
// this after stopping the service. It never touches anything outside Shomer's own markers.

import { Enforcer } from './enforce/index.js';

const r = await new Enforcer({ log: m => console.error(m) }).clear();
console.log(`hosts ${r.hosts ? 'cleaned' : 'already clean'}, browser policies ${r.policies ? 'removed' : 'already clean'}`);
