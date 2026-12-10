<p align="center">
  <img src="src/shared/brand/icon.svg" width="84" height="84" alt="Shomer emblem">
</p>

<h1 align="center">Shomer</h1>

<p align="center">
  <strong>System-level website time limits, anti-binge session pacing, blocking, and adult filtering—with native macOS, iOS, Live Activities, and Windows apps.</strong><br>
  Zero subscriptions. Zero browser extensions. Zero telemetry.
</p>

<p align="center">
  <a href="https://jfridzon.github.io/shomer/">Live Interactive Demo</a> &middot;
  <a href="docs/ARCHITECTURE.md">Architecture</a> &middot;
  <a href="docs/SECURITY.md">Security Model</a> &middot;
  <a href="docs/PHONE.md">Phone &amp; Remote Sync</a> &middot;
  <a href="apple/README.md">Native Apple Suite</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-dark.png">
    <img src="docs/images/app-light.png" width="760" alt="Shomer desktop app showing Today overview, shared limits, sub-limits, and active pacing">
  </picture>
</p>

---

## Highlights

- **Shared Limits & Nested Sub-Limits**: Group sites into a single daily budget (e.g., *Social: 45m/day* across Instagram & Threads) and optionally cap any individual domain inside that group (e.g., *instagram.com: 20m/day*).
- **Continuous Session Pacing (Anti-Binge)**: Prevent marathon sessions without sacrificing a fair daily allowance. After a configurable grace window, uninterrupted dwell ramps a live burn multiplier (`1.0x -> maxMultiplier`) and resets after a cooldown or break.
- **Focus Mode & Auto-Return**: Lock limited sites on demand via preset buttons, fractional custom durations (down to seconds), or an exact **Until HH:MM** wall-clock cutoff. Blocked browser tabs render an interactive `/blocked` experience and reload the original destination automatically the moment Focus or cooldown ends.
- **Targeted Path Blocking**: Block distracting feeds such as **YouTube Shorts** (`youtube.com/shorts/...` -> `youtube.com`) without breaking normal YouTube access.
- **Commitment Gates (Firm & Guardian Locked)**: Tightening changes apply immediately. Any loosening (raising a limit or sub-limit, increasing grace time, unblocking, ending Focus, weakening commitments, or uninstalling) requires password/guardian proof plus a cancellable waiting period (`15m` or `24h`), with PBKDF2-SHA256 verification and brute-force lockout.
- **True Enforcement Below the Browser**: Reconciles `/etc/hosts` and enterprise browser policies (`URLBlocklist`, `WebsiteFilter`, SafeSearch, Cloudflare Family DoH, proxy extension locks, and incognito controls) across **Chrome, Edge, Brave, Arc, Dia, Vivaldi, Opera, Firefox, and Safari** every 60 seconds.

---

## Showcase

<table>
  <tr>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/mac-insights-dark.png">
        <img src="docs/images/mac-insights-light.png" alt="Shomer Insights stacked daily chart and anti-binge analytics">
      </picture>
      <br><sub><b>Desktop · Insights &amp; Anti-Binge</b> — Daily stacked breakdowns, clean streaks, and continuous session analytics.</sub>
    </td>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/mac-limits-dark.png">
        <img src="docs/images/mac-limits-light.png" alt="Shomer Limits view with shared budgets, nested sub-limits, and anti-binge pacing">
      </picture>
      <br><sub><b>Desktop · Limits &amp; Sub-Limits</b> — Shared daily budgets, per-site inner caps, and session pacing rules.</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/phone-dark.png" width="240" alt="Shomer mobile view in dark mode">
      <br><sub><b>Mobile · Dark Mode</b> — Live budgets, pace badges, and one-tap Focus sync.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/phone-light.png" width="240" alt="Shomer mobile view in light mode">
      <br><sub><b>Mobile · Light Mode</b> — Synchronized limits and Focus controls on iPhone &amp; Android.</sub>
    </td>
  </tr>
</table>

---

## Quick Install

Requires **[Node.js 22+](https://nodejs.org)**. Fresh installs start completely clean with zero preset sites or credentials.

### macOS (`ShomerMac` + Background Enforcer)

```sh
git clone https://github.com/jfridzon/shomer.git
cd shomer
sudo sh scripts/install-mac.sh
```

- Automatically builds the native SwiftUI **Shomer.app** (`apple/ShomerMac`) when Xcode is installed, or falls back seamlessly to the lightweight `swiftc` build (`mac/build.sh`).
- Re-running the installer upgrades in place while preserving existing limits and commitments.

### iPhone (`ShomeriOS` + `ShomerWidgets` + Live Activities)

1. Connect your iPhone via USB or Wi-Fi and sign into **Xcode › Settings › Accounts** (works with free or paid Apple Developer accounts).
2. Run:

```sh
apple/scripts/install-ios.sh --force
apple/scripts/auto-renew-ios.sh on   # optional: 30m background 7-day auto-renewal LaunchAgent
```

Or scan the QR code in **Shomer › Phone** to add the Phone Web App (`src/phone/`) to any iPhone or Android Home Screen with zero installation.

### Windows (`Shomer.exe` + SYSTEM Service + UI Automation)

Run PowerShell **as Administrator**:

```powershell
git clone https://github.com/jfridzon/shomer.git
cd shomer
powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
```

Or package a standalone, privacy-verified Windows distribution folder and `.zip`:

```sh
npm run build:windows
# Outputs dist/shomer-windows/ (run Install-Shomer.cmd as Administrator)
```

---

## Engineering Architecture

Shomer pairs a **zero-dependency Node.js 22 core** (`src/core/`) with native platform shells and cross-platform cryptography:

| Layer | Technology | Responsibility |
|---|---|---|
| **Core Engine** | Pure ES Modules (`src/core/`) | Stateless command validation, tightening/loosening classifier, sub-limits, session pacing math, 60-day usage accounting, QR encoder |
| **System Service** | Node.js Daemon (`src/service/`) | Root/`SYSTEM` REST API (`127.0.0.1:47321`), LAN sync (`:47322`), hosts writer, managed browser policies, E2E GitHub relay |
| **Browser Agent** | `src/agent/` + `osascript` / PowerShell UIA | 2.5s active-tab URL/idle/media sampler, YouTube Shorts protection, HMAC-verified `/blocked` redirects & auto-return |
| **Apple Suite** | Swift 5 / SwiftUI / `CryptoKit` / WidgetKit | `ShomerMac`, `ShomeriOS`, `ShomerWidgets` (Dynamic Island Live Activities & App Intents), byte-compatible `CryptoKit` & `.local` mDNS sync |
| **Windows Shell** | C# `.NET Framework 4` (`windows/Shomer.cs`) | Built on target machine with built-in `csc.exe`; Edge app window, tray countdown badge, helper lifecycle host |

See [`AGENTS.md`](AGENTS.md) for AI-assisted installation, contributor rules, and test commands, or inspect [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), [`docs/SECURITY.md`](docs/SECURITY.md), and [`apple/README.md`](apple/README.md).

---

## Verification

```sh
npm test                 # Core engine, pacing, sub-limits, commitment gate, local & Wi-Fi APIs, GitHub relay tests
npm run build:site       # Build GitHub Pages site + live browser demo into _site/
npm run build:windows    # Package generic Windows bundle & verify zero personal data
npm run build:mac        # Build universal native SwiftUI Shomer.app (arm64 + x86_64)
```

Native Apple tests (Swift Testing):

```sh
xcodebuild -project apple/Shomer.xcodeproj -scheme ShomeriOS \
  -destination 'platform=iOS Simulator,name=iPhone 14 Pro' test
```

## Privacy Guarantee

Everything runs locally on your own hardware. No telemetry, no accounts, and no third-party servers leave your network—remote phone sync uses end-to-end `AES-256-GCM` encryption over a private repository that only you own. All repository source, builds, and demo screenshots use strictly synthetic sample data.

[MIT License](LICENSE)
