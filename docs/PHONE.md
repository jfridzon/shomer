# Phone & Remote Companion

Control time limits, Focus sessions, sub-limits, pacing rules, and Insights from iPhone or Android over local Wi-Fi or anywhere via an end-to-end encrypted private repository.

Choose between two companion clients:

1. **Native iOS App (`apple/`)** — SwiftUI app with Dynamic Island & Lock Screen Live Activities, Home Screen widgets, Control Center Focus toggle, and `CryptoKit` parity (`apple/README.md`).
2. **Zero-Install Web App (`src/phone/`)** — Progressive Web App for iPhone & Android, served locally over Wi-Fi or via GitHub Pages.

---

## Option A · Native iOS App (iPhone + Live Activities)

Pair your iPhone via USB or enable Finder/Xcode Wi-Fi sync, sign into Xcode > Settings > Accounts with any Apple ID (even a free personal team), and run:

```sh
apple/scripts/install-ios.sh --force
```

Optional: enable automatic 7-day free developer profile re-signing in the background every 30 minutes while on the same Wi-Fi:

```sh
apple/scripts/auto-renew-ios.sh on
```

Open **Shomer › Phone** on your computer, turn on **Wi-Fi access**, reveal the QR code, and scan it inside **ShomeriOS** to pair.

---

## Option B · Phone Web App (iPhone & Android)

1. Open **Shomer › Phone** on your computer and enable **Wi-Fi access**.
2. Click **Show pairing code** and scan with your phone's camera.
3. Add the page to your Home Screen from Safari's share sheet or Chrome's install menu.

Over local Wi-Fi (`:47322`), your phone talks directly to your computer via IP or Bonjour `.local` hostname, signing every request with HMAC-SHA256 + timestamp + single-use nonce.

---

## Away from Home Sync (E2E Encrypted GitHub Relay)

To control your computer away from home without third-party servers or subscriptions:

1. Create a **private** GitHub repository (for example `shomer-sync`).
2. Generate a [fine-grained personal access token](https://github.com/settings/personal-access-tokens/new):
   - **Repository access**: *Only select repositories* -> your private sync repo.
   - **Permissions**: **Contents: Read and write** only.
3. In **Shomer › Phone › Away from home**, enter `you/shomer-sync` and the token (Shomer verifies the repo is private before enabling).
4. Re-display the pairing QR code and scan once.

Every command (`inbox/*.json`) and state update (`state` branch `state.json`, force-pushed as a single rolling commit) is sealed with **AES-256-GCM** using a key derived from your pairing secret. GitHub never sees plaintext limits, usage, or sites.

---

## Customizing for Forks

If you host your own fork on GitHub Pages, update `PHONE_APP_URL` in [`src/shared/site.js`](../src/shared/site.js):

```js
export const PHONE_APP_URL = 'https://<you>.github.io/shomer/phone/';
```

Enable **Settings › Pages › Source: GitHub Actions**. Every push to `main` deploys the landing site, interactive demo, and phone PWA via [`.github/workflows/pages.yml`](../.github/workflows/pages.yml).
