// Build a clean, completely generic Windows distribution bundle in dist/shomer-windows/ and dist/shomer-windows.zip.
// Verifies zero personal settings, credentials, tokens, or macOS/iOS files are included.
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join, resolve } from 'node:path';

const ROOT = resolve(import.meta.dirname, '..');
const OUT = join(ROOT, 'dist', 'shomer-windows');
const ZIP = join(ROOT, 'dist', 'shomer-windows.zip');

rmSync(OUT, { recursive: true, force: true });
rmSync(ZIP, { force: true });
mkdirSync(OUT, { recursive: true });

for (const rel of ['src', 'bin', 'windows', 'package.json', 'LICENSE']) {
  cpSync(join(ROOT, rel), join(OUT, rel), { recursive: true });
}

mkdirSync(join(OUT, 'scripts'), { recursive: true });
cpSync(join(ROOT, 'scripts', 'install-windows.ps1'), join(OUT, 'scripts', 'install-windows.ps1'));
cpSync(join(ROOT, 'scripts', 'uninstall-windows.ps1'), join(OUT, 'scripts', 'uninstall-windows.ps1'));

writeFileSync(
  join(OUT, 'Install-Shomer.cmd'),
  `@echo off\r\npowershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \\"%~dp0scripts\\install-windows.ps1\\"'"\r\n`
);

writeFileSync(
  join(OUT, 'Uninstall-Shomer.cmd'),
  `@echo off\r\npowershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \\"%~dp0scripts\\uninstall-windows.ps1\\"'"\r\n`
);

writeFileSync(
  join(OUT, 'README-WINDOWS.txt'),
`Shomer for Windows (Generic Release)
====================================

Requirements:
- Windows 10 or Windows 11
- Node.js 22 or newer (https://nodejs.org)

Install:
1. Extract this folder anywhere (keep all files together while installing).
2. Double-click Install-Shomer.cmd (accept the Administrator prompt),
   or run as Administrator in PowerShell:
     powershell -ExecutionPolicy Bypass -File scripts\\install-windows.ps1

What this includes:
- Blank first-run setup (zero preconfigured limits, passwords, tokens, or personal data)
- Hosts, firewall/browser policy enforcement, Focus, sub-limits, and continuous-session pacing
- Local Wi-Fi + optional encrypted GitHub phone companion
- Tray app compiled natively on your PC via .NET Framework C# compiler

Uninstall:
- Double-click Uninstall-Shomer.cmd (or use Settings > Apps > Shomer).
`
);

// Privacy / cleanliness verification across the entire Windows bundle
const FORBIDDEN_PATTERNS = [
  /shomer-brand-assets/i,
  /DEVELOPMENT_TEAM\s*=/i,
  /\.mobileprovision/i,
  /\.xcconfig/i,
  /\/Users\/[A-Za-z0-9._-]+\//,
  /github_pat_[A-Za-z0-9_]+/,
  /ghp_[A-Za-z0-9]+/,
];
const EXCLUDED_NAMES = new Set(['config.json', 'usage.json', 'events.json', 'token', 'Local.xcconfig']);

const walk = (dir) => {
  const out = [];
  for (const name of readdirSync(dir)) {
    if (name === '.DS_Store') { rmSync(join(dir, name), { force: true }); continue; }
    if (EXCLUDED_NAMES.has(name)) {
      throw new Error(`Sanitization check failed: forbidden runtime file ${name} in ${dir}`);
    }
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...walk(p));
    else out.push(p);
  }
  return out;
};

const files = walk(OUT);
for (const f of files) {
  if (!/\.(js|mjs|html|css|json|cs|ps1|cmd|txt|svg|webmanifest)$/i.test(f)) continue;
  const text = readFileSync(f, 'utf8');
  for (const re of FORBIDDEN_PATTERNS) {
    if (re.test(text)) {
      throw new Error(`Sanitization check failed in ${f}: matched ${re}`);
    }
  }
}

if (process.platform === 'darwin') {
  execFileSync('ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', OUT, ZIP], { stdio: 'inherit' });
} else if (process.platform === 'win32') {
  execFileSync('powershell', ['-NoProfile', '-Command', `Compress-Archive -Path '${OUT}' -DestinationPath '${ZIP}' -Force`], { stdio: 'inherit' });
} else {
  execFileSync('zip', ['-rq', ZIP, 'shomer-windows'], { cwd: join(ROOT, 'dist'), stdio: 'inherit' });
}
console.log(`Built clean generic Windows package (${files.length} files): ${OUT} + ${ZIP}`);
