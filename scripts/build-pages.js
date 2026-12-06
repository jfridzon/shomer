// Builds the website into _site/: the landing page, the live demo (app/), the phone app (phone/) and
// the shared code they load. GitHub Pages serves it; `npm run demo` serves it locally.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const out = path.join(root, process.argv[2] || '_site');
const copy = (from, to) => fs.cpSync(path.join(root, from), path.join(out, to), { recursive: true, filter: f => !/\.DS_Store$/.test(f) });

fs.rmSync(out, { recursive: true, force: true });
copy('site', '.');
copy('src/ui', 'app');
copy('src/phone', 'phone');
copy('src/core', 'core');
copy('src/shared', 'shared');
fs.rmSync(path.join(out, 'app', 'blocked.html'), { force: true }); // only meaningful on a computer running Shomer
fs.writeFileSync(path.join(out, '.nojekyll'), '');
let n = 0;
(function count(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) e.isDirectory() ? count(path.join(d, e.name)) : n++; })(out);
console.log(`Built ${path.relative(root, out)}/ (${n} files)`);
