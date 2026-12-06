<p align="center"><img src="src/shared/brand/icon-512.png" width="96" alt=""></p>

<h1 align="center">Shomer</h1>

<p align="center"><b>Daily time limits for any website.</b><br>
Site blocking and an adult filter too. For Mac and Windows, with a phone app. Free and open source.</p>

<p align="center">
  <a href="https://jfridzon.github.io/shomer/">Website</a> ·
  <a href="https://jfridzon.github.io/shomer/app/?demo">Live demo</a> ·
  <a href="#install">Install</a> ·
  <a href="docs/ARCHITECTURE.md">How it works</a> ·
  <a href="docs/SECURITY.md">How it holds up</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-dark.png">
    <img src="docs/images/app-light.png" alt="Shomer on a Mac: today's time across five limits, Twitch with one minute left" width="860">
  </picture>
</p>

## What it does

**Time limits.** Give a site a daily budget, like 30 minutes of YouTube. Time counts only while the site is in front and you're active (or a video is playing). When the budget is used up, the site closes until tomorrow. Group sites under one limit, pick the days it applies, add 5 or 15 minutes when you need them.

**Blocking.** Block a site all day or on a schedule (say, ESPN on weekdays 9 to 5). **Focus** blocks everything you limit for a set time, and **quiet hours** do the same every night.

**Adult filter.** One switch turns on Cloudflare's family DNS, SafeSearch and YouTube Restricted Mode in Chrome, Edge, Brave, Arc and Firefox.

**Commitment.** At setup you choose how hard Shomer is to loosen:

| Level | Tightening | Loosening (raise a limit, unblock, end Focus, uninstall) |
|---|---|---|
| Off | right away | right away |
| Firm | right away | your password, then a 15-minute wait you can cancel |
| Locked | right away | a guardian's password, then a 24-hour wait |

**Phone.** Pair an iPhone or Android phone with a QR code. See time left, start Focus and change limits from the phone. On the same Wi-Fi it talks to the computer directly. Away from home it goes through a private GitHub repository you own, end-to-end encrypted.

<p align="center">
  <img src="docs/images/phone-light.png" width="260" alt="Shomer on a phone: today's limits">
  &nbsp;
  <img src="docs/images/phone-dark.png" width="260" alt="Shomer on a phone, dark mode">
</p>

**Private.** Everything runs on your computer. No account, no server, no analytics. Site icons are fetched straight from each site, never through a third-party icon service.

## Install

Shomer needs [Node.js 22](https://nodejs.org) or newer.

### Mac (macOS 13 or newer)

```sh
git clone https://github.com/jfridzon/shomer.git
cd shomer
sudo sh scripts/install-mac.sh
```

For the app window and menu bar item, install Apple's command line tools first (`xcode-select --install`); the installer builds `Shomer.app` from source. Without them Shomer still works, and `shomer open` opens it in your browser.

### Windows (10 or 11)

In PowerShell as administrator:

```powershell
git clone https://github.com/jfridzon/shomer.git
cd shomer
powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
```

Shomer appears in the Start menu, in the notification area and in **Settings › Apps**. The installer compiles the small launcher with the C# compiler that ships with Windows; nothing is downloaded.

### Phone

On the computer, open **Shomer › Phone**, turn on Wi-Fi access and scan the code. Add the page to your home screen from the browser's share menu. To reach the computer from anywhere, follow [docs/PHONE.md](docs/PHONE.md).

### Command line

```
shomer open        open the window
shomer status      today's limits, focus, what is blocked
shomer doctor      check every part of the install and say what to fix
shomer uninstall   remove Shomer (commitment rules apply)
```

### Uninstall

`shomer uninstall` on a Mac, **Settings › Apps › Shomer** on Windows. With a commitment on, first ask for it in **Settings › Uninstall**; it waits like any other loosening. Uninstalling puts the hosts file and browser policies back exactly as they were.

## How it works

```
 phone ──Wi-Fi (signed)──┐            ┌── hosts file            (blocks in every browser and app)
 phone ──GitHub (sealed)─┤            ├── browser policies      (Chrome, Edge, Brave, Arc, Dia, Firefox)
                         ▼            │
 app window ──HTTP──▶  service  ──────┘    runs as root / SYSTEM, holds the rules and the time
                         ▲
 browser helper ─────────┘                 runs as you, says which site is in front
```

- **The service** (`src/service`) owns the rules. It runs as root (a LaunchDaemon) or SYSTEM (a scheduled task), so changing rules needs Shomer itself, not just a text editor. It writes blocked sites into the hosts file between its own markers and sets the same browser policies companies use to manage Chrome and Firefox.
- **The browser helper** (`src/agent`) runs as you and tells the service which site is in front: AppleScript on a Mac, UI Automation on Windows. It holds no rules.
- **The core** (`src/core`) is plain JavaScript that runs everywhere: the rules engine, commands and the commitment gate, time accounting, crypto. The service, the app, the phone and the web demo all run the same code, and the [live demo](https://jfridzon.github.io/shomer/app/?demo) is the real engine in your browser.
- **The app** (`src/ui`) is one page served by the service at `127.0.0.1`, shown in a native window: `Shomer.app` (Swift, WebKit, real vibrancy) on a Mac, Edge in app mode on Windows.

More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). What Shomer can and can't stand up to is in [docs/SECURITY.md](docs/SECURITY.md).

## Develop

No dependencies, no build step.

```sh
npm test                 # unit and integration tests (node:test)
npm run dev              # the whole service in a sandbox folder, nothing on your computer changes
npm run dev -- --fresh   # same, starting from first-time setup
npm run demo             # the website with the demo, at http://127.0.0.1:8080
npm run build:mac        # dist/Shomer.app
```

CI runs the tests on macOS, Windows and Linux, builds the Mac app, and does a full install, block, refuse-to-uninstall and uninstall on fresh macOS and Windows machines ([.github/workflows/ci.yml](.github/workflows/ci.yml)).

## License

[MIT](LICENSE)
