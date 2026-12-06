// Size the logo inside the app icons and render every PNG and the Mac .icns from the SVGs.
//   node scripts/make-icons.mjs        (macOS: uses swift and iconutil)
import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const ASPECT = 684 / 894.6;                // the logo's width / height
// file, logo height, logo centre (y) in a 1024 canvas; the centre sits a little low on purpose
const ICONS = [
  ['src/shared/brand/icon-full.svg', 620, 520],   // full bleed: iPhone home screen, maskable
  ['src/shared/brand/icon.svg', 640, 522],        // rounded: web app icons
  ['mac/icon-mac.svg', 540, 520],                 // Mac: 824 tile with margin
];
for (const [f, h, cy] of ICONS) {
  const w = h * ASPECT, s = readFileSync(f, 'utf8');
  const t = s.replace(/<svg x="[\d.]+" y="[\d.]+" width="[\d.]+" height="[\d.]+" viewBox="0 142.5/,
    `<svg x="${+(512 - w / 2).toFixed(2)}" y="${+(cy - h / 2).toFixed(2)}" width="${+w.toFixed(2)}" height="${h}" viewBox="0 142.5`);
  if (t === s && !s.includes(`height="${h}" viewBox="0 142.5`)) throw new Error('logo not found in ' + f);
  writeFileSync(f, t);
}
const png = (svg, out, n) => execFileSync('swift', ['scripts/svg-png.swift', svg, out, String(n)], { stdio: 'inherit' });
png('src/shared/brand/icon-full.svg', 'src/shared/brand/icon-180.png', 180);
png('src/shared/brand/icon-full.svg', 'src/shared/brand/icon-maskable-512.png', 512);
png('src/shared/brand/icon.svg', 'src/shared/brand/icon-192.png', 192);
png('src/shared/brand/icon.svg', 'src/shared/brand/icon-512.png', 512);
const set = join(tmpdir(), 'AppIcon.iconset'); rmSync(set, { recursive: true, force: true }); mkdirSync(set);
for (const n of [16, 32, 128, 256, 512]) {
  png('mac/icon-mac.svg', join(set, `icon_${n}x${n}.png`), n);
  png('mac/icon-mac.svg', join(set, `icon_${n}x${n}@2x.png`), n * 2);
}
execFileSync('iconutil', ['-c', 'icns', set, '-o', 'mac/AppIcon.icns']);
rmSync(set, { recursive: true });
console.log('Icons made.');
