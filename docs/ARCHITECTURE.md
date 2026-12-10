# How Shomer works

Shomer combines a shared, dependency-free JavaScript engine (Node.js 22+) with native platform apps across macOS, iOS, and Windows:

```
src/
  core/      Rules engine, sub-limits, anti-binge session pacing, commands, commitment gate, usage, Crypto API.
  service/   Root / SYSTEM daemon: owns rules, writes hosts + enterprise browser policies, serves HTTP API + LAN sync + GitHub E2E relay.
  agent/     Per-user browser helper: samples active front tab URL/idle/media, protects YouTube Shorts URLs, redirects blocked tabs.
  ui/        Web UI dashboard and interactive /blocked landing page (v2 animated shin padlock + cursor particles + auto-return).
  phone/     Installable Phone PWA served over local Wi-Fi or GitHub Pages.
  shared/    Shared UI theme, animated logo & Web Audio synthesizer, QR encoder, favicon helper, browser demo harness.
apple/       Native SwiftUI suite (XcodeGen): ShomerMac, ShomeriOS, ShomerWidgets (Widgets + Live Activities), Shared CryptoKit, Swift Tests.
mac/         Lightweight swiftc WebKit + menu bar fallback used when only Xcode Command Line Tools are installed.
windows/     C# WinForms + Edge app-mode launcher & tray countdown compiled locally by .NET Framework csc.exe.
scripts/     Cross-platform installers/uninstallers, sanitized generic Windows builder, screenshot runner, CI & e2e checks.
```

## The core

`src/core/engine.js` separates state and policy evaluation from OS side effects using injected storage and enforcer adapters, allowing the same engine to run identically in:

- the **background daemon**, backed by locked JSON files and OS enforcers,
- the **browser demo**, backed by in-memory sample state,
- the **test suite**, with deterministic fake clocks.

Every mutation is a typed **command** (`src/core/commands.js`) processed in three stages:

1. **Validate**: normalize domains/schedules, reject invalid inputs (zero-minute budgets, malformed domains, contradictory overrides).
2. **Classify**: categorize each change (and per-field sub-limit or pacing edit) as a **tightening** (applies immediately) or a **loosening** (raising a budget, adding grace minutes, disabling pacing, unblocking a site, ending Focus, weakening commitments, or uninstalling).
3. **Gate**: under `firm` (owner password, 15m wait) or `locked` (guardian password, 24h wait), loosenings become cancellable *pending* changes and five failed guesses trigger a 10-minute lockout.

Passwords are never stored in plain text or synced remotely; Shomer stores salted PBKDF2-SHA256 keys (210,000 iterations) compared in constant time.

## Counting time, sub-limits & anti-binge pacing

Every 2.5 seconds, the per-user browser helper reports front app name, front URL, user idle seconds, and active media playback:

- **macOS**: AppleScript queries to Safari and Chromium browsers, `ioreg` HID idle time, and `pmset -g assertions` for playback.
- **Windows**: Persistent PowerShell UI Automation process reading Chrome/Edge/Brave/Arc/Opera/Vivaldi address bars and Firefox titles, `GetLastInputInfo` idle time, and `powercfg /requests` media state.

When active and non-idle (or playing media):

- **Shared group limits & sub-limits**: Time counts concurrently against every matching limit group and any per-site cap (e.g., max 20m/day on `instagram.com` inside a 45m/day Social group).
- **Continuous session pacing (anti-binge)**: Long uninterrupted sessions trigger a multiplicative burn rate after an initial grace window, ramping smoothly up to `maxMultiplier` and decaying during cooldown/break intervals so users can still enjoy daily budgets without endless binges.

## Enforcement & interactive block experience

Sites whose daily budget, sub-limit, Focus session, quiet hours, or schedule has fired enter the enforced set every 60 seconds:

1. **System hosts file**: Appends `0.0.0.0` and `::` entries (`domain`, `www.`, `m.`) between Shomer marker comments without altering existing lines, flushing OS DNS caches.
2. **Enterprise browser policies**: Writes native `URLBlocklist` / `WebsiteFilter` policies (`/Library/Managed Preferences` on macOS, `HKLM\SOFTWARE\Policies` `.reg` on Windows) covering Chrome, Edge, Brave, Arc, Dia, Vivaldi, Opera, and Firefox. Includes managed extension proxy locks under active commitments and optional private/incognito blocking.
3. **Interactive block landing page & Shorts guard**: The agent catches blocked tabs and specific blocked paths (such as `youtube.com/shorts` without blocking standard `youtube.com`) and redirects them to `/blocked`, displaying the animated v2 lock emblem, particle backdrop, active countdown, and HMAC-signed auto-return polling so tabs automatically reload the original destination when Focus or cooldown ends.

## Native apps & phone synchronization

- **Apple suite (`apple/`)**: Shared SwiftUI components render byte-identical cryptographic proofs (`CryptoKit`) to the Node daemon. `ShomerMac` hosts the child browser agent (inheriting macOS Automation permissions cleanly), delivers native `UNUserNotificationCenter` alerts, and serves the desktop control panel. `ShomeriOS` and `ShomerWidgets` synchronize over signed local Wi-Fi (including mDNS `.local` fallback) or an AES-256-GCM private GitHub repository (`inbox/` commands + rolling `state` branch), updating Lock Screen / Dynamic Island Focus Live Activities in real time.
- **Windows shell (`windows/Shomer.cs`)**: Zero-dependency C# launcher compiled directly on the host machine by Windows' built-in `.NET Framework 4` `csc.exe`, managing tray countdown icons and the isolated desktop app window.

## Verification

- `npm test` — `node:test` suites covering core rules, midnight-spanning schedules, sub-limits, anti-binge pacing, commitment gates, lockouts, authenticated HTTP local & Wi-Fi APIs, path traversal defense, and GitHub relay cryptography.
- `xcodebuild test` — Swift Testing verification of canonical JSON, HMAC/PBKDF2/AES-GCM parity, vector mark bounds, domain normalization, and command classification.
- CI ([`ci.yml`](../.github/workflows/ci.yml)) verifies macOS/Windows/Linux test matrices, universal macOS builds, clean generic Windows bundle sanitization, QR decoding, and full install/enforce/commitment-guard/uninstall end-to-end runs on macOS and Windows.
