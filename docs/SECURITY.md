# How Shomer holds up

Shomer is a commitment tool: it makes the easy way around your own limits slow and deliberate. This page is honest about what that covers.

## What it's built to stop

| Way around | What happens |
|---|---|
| Change a limit, unblock a site, end Focus, turn off the filter | Loosening: password and 15 minutes (firm), or guardian and 24 hours (locked). Tightening is always instant. |
| Uninstall | Same rule. The uninstaller asks the service first; if the service is stopped, it reads the saved settings and applies the same rule. |
| Edit the hosts file | Needs admin rights, and Shomer rewrites its section within a minute. |
| Turn off browser policies or the filter from inside the browser | Policies are managed by the system and can't be changed in browser settings. |
| A VPN or proxy extension | Blocked from taking over the proxy while a commitment is on. |
| Private / incognito windows | Can be turned off in Settings. |
| Edit Shomer's settings file | Root or SYSTEM only. |
| Kill the service | It restarts (launchd `KeepAlive`, scheduled task restart and 5-minute re-run). |
| Kill the browser helper | Restarts with the app. Blocking doesn't depend on it, only time counting does. |
| Guess the password | Five wrong tries lock out for ten minutes. The password is stored only as a PBKDF2 key (210,000 iterations). |

## What it doesn't stop

- **An administrator who sets out to remove it.** Anyone with admin rights can stop the service and edit files by hand. That's true of every app on a computer you administer. For a commitment that holds against yourself, use a standard (non-admin) account day to day and let someone else keep the admin password, with the **locked** level and them as guardian.
- **Browsers Shomer doesn't manage.** The hosts file blocks sites in every browser, but the adult filter, private-window rule and extension rule apply to Chrome, Edge, Brave, Arc, Dia, Vivaldi, Opera and Firefox. Safari isn't covered by the adult filter.
- **Other devices.** Shomer manages this computer. The phone app is a remote control, not a filter for the phone.
- **A system-wide VPN or custom DNS-over-HTTPS app** can get around the hosts file for some sites. Browser policies still block listed sites in managed browsers.
- **Time in some browsers.** Time is counted in Safari and Chromium browsers on a Mac, and in Chromium browsers and Firefox on Windows. Elsewhere (Firefox on a Mac, other apps) a site is still blocked when its time is up or it's on the list, but time spent there isn't counted.

## Local API

- The app API listens on `127.0.0.1` only and needs a random 256-bit token. Any local user can read the token (the app needs it), but loosening still needs the password, so the token alone loosens nothing under a commitment.
- The service checks the `Host` header against `127.0.0.1:47321` and `localhost:47321`, which stops DNS-rebinding attacks from web pages.
- The site icon route returns only images, with `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`, and stored icons are recognized by their bytes before they're served.
- Static files are served from four fixed folders with path-traversal checks.

## Phone

- **Pairing** shares a random 256-bit key through a QR code shown on the computer. Whoever scans it can control Shomer like the computer can, so the code is shown only on request. Removing the last paired phone retires the key; the next pairing makes a new one.
- **Wi-Fi**: the port refuses every request until you turn Wi-Fi access on. Every read and command is signed with HMAC-SHA256 under the pairing key, carries a timestamp (15 minutes) and an id that can be used once.
- **Away from home**: everything in the GitHub repository is AES-256-GCM encrypted with a key derived from the pairing key. GitHub sees file names and sizes, not content. Use a private repository and a fine-grained token limited to that repository's Contents.
- **Passwords from the phone** never leave it. The phone derives the same PBKDF2 key the computer stores and sends a proof bound to that one request.

## Reporting a problem

Open an issue without details and ask for a private channel, or use GitHub's private vulnerability reporting on this repository.
