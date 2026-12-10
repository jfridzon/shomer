# AI & Contributor Guide

Guide for humans and coding assistants installing, extending, or auditing Shomer across macOS, Windows, and iOS.

## Architecture invariants

- **Zero runtime dependencies in JS**: Keep `src/core/`, `src/service/`, `src/agent/`, `src/ui/`, and `src/phone/` built strictly on Node.js built-ins (>=22) and Web APIs.
- **No personal data in the repository**: Never commit `apple/Config/Local.xcconfig`, Apple Developer Team IDs, device UDIDs, provisioning profiles, credentials, live `/Library/Application Support/Shomer` state, or personal site/block lists. Demo defaults live solely in `src/shared/demo.js`.
- **Single source of truth for rules & cryptography**: All command validation, tightening/loosening classification, commitment gating, anti-binge pacing math, and crypto (`PBKDF2-SHA256` 210k iter, canonical JSON `HMAC-SHA256`, `AES-256-GCM`) live in `src/core/`. Any native port in `apple/Shared/Model/` must stay byte-for-byte compatible and covered by `apple/Tests/ShomerTests.swift` and `test/core.test.js`.
- **Every setting change goes through `Engine.submit()`**: Tightening changes apply immediately; loosening changes pass through the commitment gate (password/guardian verification + pending delay). Never add a direct mutation shortcut.

## Layout

- `src/core/` — Pure rules engine, sub-limits, session pacing, schedules, commands, crypto, QR encoder
- `src/service/` — Root / SYSTEM HTTP daemon (`127.0.0.1:47321`, optional LAN `:47322`), hosts & browser policy enforcers, GitHub E2E relay
- `src/agent/` — Per-user active-tab sampler (`osascript` on macOS, UI Automation on Windows), YouTube Shorts protection, `/blocked` auto-return
- `src/ui/` & `src/phone/` — Local Web dashboard, interactive `/blocked` landing page, and installable Phone PWA
- `apple/` — Native SwiftUI `ShomerMac`, `ShomeriOS`, `ShomerWidgets` (Widgets + Live Activities), `Shared/` (`CryptoKit`), and Swift Testing `Tests/` (`apple/project.yml` -> `apple/Shomer.xcodeproj`)
- `mac/` — Lightweight `swiftc`-only WebKit fallback (`mac/build.sh`), used when only Xcode Command Line Tools are installed
- `windows/` — Single-file C# launcher & tray monitor compiled on the user's machine by `csc.exe`
- `scripts/` — Installers/uninstallers, `build-windows.mjs` (generic sanitized Windows release builder), `build-pages.js`, `screenshots.mjs`, `dev.js`, `e2e.mjs`

## Common commands

```sh
npm test                       # Node core + service + relay test suite
npm run build:site             # Build GitHub Pages bundle into _site/
npm run build:windows          # Build sanitized generic Windows zip + run PII checks
sh apple/scripts/build-mac.sh  # Build universal native SwiftUI Shomer.app into dist/
```

Native iOS Simulator tests:

```sh
xcodebuild -project apple/Shomer.xcodeproj -scheme ShomeriOS \
  -destination 'platform=iOS Simulator,name=iPhone 14 Pro' test
```

## AI installation assistant quickstart

1. Verify Node.js 22+ is installed.
2. **macOS**: Run `sudo sh scripts/install-mac.sh` (automatically builds native SwiftUI `Shomer.app` when Xcode is present, or `mac/build.sh` otherwise). Optionally deploy `ShomeriOS` + `ShomerWidgets` over Wi-Fi/USB with `apple/scripts/install-ios.sh --force` after signing into Xcode > Settings > Accounts.
3. **Windows**: Run PowerShell as Administrator and execute `powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1` (or build a portable folder via `npm run build:windows`).
4. Confirm health with `shomer doctor` (`shomer.cmd doctor` on Windows) and verify clean blank first-run state.
