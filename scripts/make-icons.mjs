// Render every app PNG, menubar PNG, Windows .ico (and Mac .icns when requested) from the brand SVGs.
//   node scripts/make-icons.mjs          (macOS: uses swift; pass --icns to rebuild mac/AppIcon.icns)
import { existsSync, mkdirSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const png = (svg, out, w, h = w) =>
  execFileSync('swift', ['scripts/svg-png.swift', svg, out, String(w), String(h)], { stdio: 'inherit' });

png('src/shared/brand/icon-full.svg', 'src/shared/brand/icon-180.png', 180);
png('src/shared/brand/icon-full.svg', 'src/shared/brand/icon-maskable-512.png', 512);
png('src/shared/brand/icon.svg', 'src/shared/brand/icon-192.png', 192);
png('src/shared/brand/icon.svg', 'src/shared/brand/icon-512.png', 512);

png('mac/menubar.svg', 'mac/menubar.png', 28, 36);
png('mac/menubar.svg', 'mac/menubar@2x.png', 56, 72);

if (process.argv.includes('--icns') || !existsSync('mac/AppIcon.icns')) {
  const set = join(tmpdir(), 'AppIcon.iconset');
  rmSync(set, { recursive: true, force: true });
  mkdirSync(set);
  for (const n of [16, 32, 128, 256, 512]) {
    png('mac/icon-mac.svg', join(set, `icon_${n}x${n}.png`), n);
    png('mac/icon-mac.svg', join(set, `icon_${n}x${n}@2x.png`), n * 2);
  }
  execFileSync('iconutil', ['-c', 'icns', set, '-o', 'mac/AppIcon.icns']);
  rmSync(set, { recursive: true, force: true });
}

execFileSync('swift', ['scripts/make-ico.swift'], { stdio: 'inherit' });
console.log('Icons made.');
