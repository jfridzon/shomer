# Security & Commitment Model

Shomer is designed to add deliberate friction around impulsive browsing—making every weakening change slow, explicit, and resistant to accidental or hasty bypasses.

## What Shomer enforces

| Action / Bypass attempt | Behavior |
|---|---|
| Lowering a limit, starting Focus, blocking a site, turning filter/pacing on | **Tightening**: takes effect immediately. |
| Raising a limit/sub-limit/grace, unblocking, ending Focus, disabling filter, uninstalling | **Loosening**: gated under commitment (`firm`: owner password + 15m delay; `locked`: guardian password + 24h delay). |
| Running uninstaller while a commitment is active | Refuses cleanly—asks daemon first, or verifies saved commitment state offline if daemon is stopped. |
| Hand-editing the hosts file | Requires elevation; service reconciles its marker section every 60s. |
| Changing managed browser blocklists or adult DNS inside browser settings | Locked via system enterprise policies (`URLBlocklist`, `WebsiteFilter`, SafeSearch, Cloudflare Family DoH). |
| Installing VPN / proxy browser extensions to bypass rules | Browser proxy settings are locked while a commitment is active. |
| Opening Private / Incognito windows | Can be disabled in Settings via managed browser policy. |
| Inspecting or tampering with config files | Stored root-only (`/Library/Application Support/Shomer` on macOS) or `SYSTEM` / `Administrators` ACL (`C:\ProgramData\Shomer` on Windows). |
| Killing the background service or browser helper | Automatically restarted (`launchd KeepAlive`, Windows Scheduled Task restart + 5-minute trigger). |
| Brute-forcing commitment passwords | Five wrong guesses lock verification out for 10 minutes; stored solely as salted PBKDF2-SHA256 (210,000 iterations). |

## Honest boundaries

- **Administrator privileges on your own computer**: Anyone holding interactive root / Administrator access can modify system files or disable daemons. For strong self-enforcement, run daily work in a standard user account and assign **locked** guardian oversight to someone else.
- **Unrestricted alternative clients & VPNs**: System-wide VPN apps or browsers outside Chrome, Edge, Brave, Arc, Dia, Vivaldi, Opera, Firefox, and Safari may bypass some browser-level policies or time counting (hosts-file blocking still applies system-wide).
- **Phone scope**: Shomer controls desktop browsers on Mac/Windows. `ShomeriOS` / Phone PWA acts strictly as an authenticated remote controller and status monitor.

## Local & Remote Cryptography

- **Local GUI API (`127.0.0.1:47321`)**: Requires a random 256-bit bearer token and enforces strict `Host` header validation (`127.0.0.1` / `localhost`) to defeat DNS-rebinding attacks. Loosenings still require password verification.
- **Icon proxy (`/api/icon`)**: Validates magic image bytes from disk/fetch and responds with a sandboxed `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`.
- **LAN Sync (`:47322`)**: Disabled until explicitly enabled. Requests carry HMAC-SHA256 signatures with replay-checked nonces and 15-minute validity windows.
- **Remote GitHub Relay**: Sealed end-to-end with AES-256-GCM derived from the shared 256-bit pairing secret; password proofs derive PBKDF2 keys on-device so raw passwords never traverse the relay.

## Vulnerability Reporting

Open an issue without sensitive exploit details or use GitHub private vulnerability reporting on the repository.
