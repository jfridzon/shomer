# How Shomer works

Shomer is four small programs around one shared core, all plain JavaScript (Node 22, no dependencies) plus two thin native shells.

```
src/
  core/      the rules engine, commands, commitment gate, time accounting, crypto. Runs in Node and in browsers.
  service/   root / SYSTEM process: owns the rules, writes hosts + browser policies, serves the app and the phone API
  agent/     per-user browser helper: which site is in front, is the user idle, send a blocked tab away
  ui/        the computer app (one page), served by the service at 127.0.0.1
  phone/     the phone app (installable web app), served by the computer on Wi-Fi or by GitHub Pages
  shared/    look and feel, the logo and its animation, QR encoder, favicon helper, the web demo
mac/         Shomer.app: Swift + WebKit window, menu bar item, host for the browser helper
windows/     Shomer.exe: C# launcher (Edge app window, tray icon, host for the browser helper)
scripts/     install / uninstall for both systems, dev sandbox, website build, CI checks
```

## The core

`core/engine.js` is the brain. It takes a store (`read(name)`, `write(name, value)`) and an enforcer (`apply(rules)`), so the same class runs:

- in the **service**, with JSON files in the data folder and the real enforcer,
- in the **web demo**, with memory and no enforcer,
- in the **tests**, with a fake clock.

Every change is a **command** (`core/commands.js`): `limit.add`, `block.update`, `focus.start`, `commit.set` and so on. Each one goes through the same three steps:

1. **validate**: normalize input, reject nonsense (a limit of 0 minutes, "not a website").
2. **classify**: is this a *tightening* (applies right away, always), a *loosening*, or neutral? Raising a limit, unblocking, ending Focus early, turning the filter off and uninstalling are loosenings.
3. **gate**: under a commitment, a loosening needs the password (firm) or the guardian's password (locked), then waits 15 minutes or 24 hours as a *pending* change that can be cancelled. Five wrong passwords lock out for ten minutes.

Passwords are never stored. The service keeps a PBKDF2-SHA256 key (210,000 iterations, random salt) and compares in constant time.

The phone runs the same `classify` on its own copy of the config, so it knows before sending whether a change needs the password and can say "this waits 15 minutes".

## Counting time

The browser helper reports every 2.5 seconds: front app, URL of the front tab, seconds since the last keyboard or mouse input, and whether a video is playing. The service adds the elapsed time to every limit that covers that site when the report is fresh and the user isn't idle (two minutes), or media is playing. Usage is kept per day and per site, with a configurable reset hour (4:00 AM by default), for the last 60 days.

- **Mac**: AppleScript to Safari and Chromium browsers for the front tab (one call per sample), `ioreg` for idle time, `pmset -g assertions` for playing video. macOS asks once to let *Shomer* control the browser, because the helper runs as a child of Shomer.app.
- **Windows**: one long-lived PowerShell process using UI Automation to read the address bar of Chrome, Edge, Brave, Arc, Opera and Vivaldi (Firefox by its window title), and `GetLastInputInfo` for idle time. The service checks `powercfg /requests` for playing video.

## Blocking

When a site should be blocked (limit used up, Focus, quiet hours, on the block list, inside its schedule), it goes into the set the enforcer applies:

1. **The hosts file.** `0.0.0.0` and `::` for the domain, `www.` and `m.`, between Shomer's own marker lines. Your own lines are never touched. This blocks in every browser and app, after a DNS cache flush.
2. **Browser policies**, the same mechanism companies use to manage browsers: `URLBlocklist` for Chrome, Edge, Brave, Arc, Dia, Vivaldi and Opera, `WebsiteFilter` for Firefox. These close an already-open tab on its next navigation and can't be switched off from inside the browser. On a Mac they are plists in `/Library/Managed Preferences`; on Windows, values under `HKLM\SOFTWARE\Policies` written as one `.reg` file.
3. **The helper** sends the front tab to Shomer's block page, which says why and until when.

The enforcer re-applies every minute, which repairs a hand-edited hosts file or a deleted policy. With a commitment on, the policies also stop extensions from taking over the proxy (how most VPN extensions get around blocks), and with the setting on, private windows are disabled.

The **adult filter** sets DNS-over-HTTPS to Cloudflare for Families in browsers and forces SafeSearch and YouTube Restricted Mode.

## The app

The service serves `src/ui` at `http://127.0.0.1:47321/app/`. The page gets a random 256-bit token in the URL fragment from the native shell, keeps it in session storage, and sends it as a bearer token. The service also checks the `Host` header, so a web page that points a hostname at 127.0.0.1 (DNS rebinding) gets nothing.

- **Mac**: `Shomer.app` is about 300 lines of Swift: a WKWebView over real sidebar vibrancy, a transparent title bar, a menu bar item with time left, and in `--background` mode (started at login) the host for the browser helper. Built from source by the installer with `swiftc`, universal (Apple silicon and Intel), ad-hoc signed.
- **Windows**: `Shomer.exe` is a C# 5 program compiled by the installer with the `csc.exe` that ships in every Windows 10 and 11. It opens Edge in app mode with its own profile, shows a tray icon with time left, and in `--background` mode hosts the browser helper.

The site icons are real favicons. The service fetches each site's page, picks the best `<link rel=icon>` (plain icons at 32 px or more and SVG over Apple touch icons, which often have a white tile), caches it, and serves it to the app. It resolves DNS itself, so it can still fetch the icon of a site the hosts file is blocking.

### Linking to another program

The screens never assume the engine is Shomer's own. A service that sits on top of another blocker can hand `createServers` its own engine (the same `snapshot()` and `submit()` shape) and add a `managed` object to the snapshot: which settings the other program owns (`off`, for example `focus` or `limit.days`) and the text to show in their place. The app and the phone hide those controls and show that text. Such a service passes `systemDNS: true` to `Icons`, so fetching an icon never reaches around the other program's hosts file, and starts the menu bar item with `SHOMER_HELPER=off` when the other program counts time itself.

## The phone

See [PHONE.md](PHONE.md). In short: pairing shares a random 256-bit key through a QR code. On Wi-Fi the phone signs every request with HMAC-SHA256 (the computer answers nothing unsigned and refuses replays). Away from home, both sides exchange AES-256-GCM sealed files through a private GitHub repository: the phone drops commands into `inbox/`, the computer publishes its state to a `state` branch that it replaces on every update, so the repository never grows.

## Install layout

| | Mac | Windows |
|---|---|---|
| Code | `/usr/local/lib/shomer-app` (root) | `C:\Program Files\Shomer` |
| Node | private copy in the code folder when self-contained | private copy, `node.exe` |
| Data | `/Library/Application Support/Shomer` (root) | `C:\ProgramData\Shomer` (SYSTEM + Administrators) |
| Service | LaunchDaemon `app.shomer.service` | scheduled task `\Shomer\Shomer Service` (SYSTEM, at startup, every 5 min) |
| Helper | LaunchAgent `app.shomer.agent` → `Shomer.app --background` | scheduled task `\Shomer\Shomer Agent` (each user, at sign-in) |
| App | `/Applications/Shomer.app` | Start menu, `Shomer.exe` |
| CLI | `/usr/local/bin/shomer` | `shomer.cmd` on PATH |
| Ports | 47321 (127.0.0.1 only), 47322 (Wi-Fi, off until turned on) | same, firewall rule for private networks only |

## Tests

`npm test` runs `node:test` suites over the core (rules, schedules across midnight, usage, commands, the commitment gate, lockout, phone envelopes and proofs, QR encoding) and the service (hosts rendering that keeps your lines, Mac plists and Windows `.reg` output, the HTTP API with its token and Host checks, path traversal, the Wi-Fi API, the GitHub relay against an in-memory GitHub).

CI ([ci.yml](../.github/workflows/ci.yml)) adds, on fresh GitHub runners: the Mac app build, a QR round trip through macOS's own detector, and full install → block → refuse uninstall under a commitment → update in place → uninstall → nothing left behind, on both macOS and Windows.
