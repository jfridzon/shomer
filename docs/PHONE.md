# The phone app

The phone app works on iPhone and Android. It's a web app you add to the home screen, so there's nothing to install from a store and nothing to keep updated.

## On the same Wi-Fi

1. On the computer, open **Shomer › Phone** and turn on **Wi-Fi access**.
2. Tap **Show pairing code** and scan it with the phone's camera.
3. Add the page to your home screen: Safari's share button › **Add to Home Screen**, or Chrome's menu › **Install app**.

The phone talks straight to the computer at `http://<computer>:47322`. On Windows the installer opens that port for private networks only. On a Mac, if the firewall is on and asks about `node`, allow it.

## From anywhere

Away from home the phone and computer pass encrypted notes through a private GitHub repository that you own. Nothing else is involved.

1. Create a **private** repository, for example `shomer-sync`. It can be empty.
2. Create a [fine-grained token](https://github.com/settings/personal-access-tokens/new):
   - Repository access: **Only select repositories** › your sync repository
   - Permissions: **Contents: Read and write**. Nothing else.
3. On the computer, open **Shomer › Phone › Away from home** and enter `you/shomer-sync` and the token. Shomer checks that the repository is private and the token can write to it.
4. Pair again (or for the first time). The code now opens the phone app from this project's website over HTTPS and carries the repository and token, so the phone can reach it from anywhere.

How it works: the phone drops sealed commands into `inbox/`. The computer checks every 20 seconds, applies them under the same commitment rules, deletes them, and publishes its state to a `state` branch. That branch is always one commit that replaces the last, so the repository stays small. Everything is AES-256-GCM encrypted with a key derived from the pairing key.

## Forks

The pairing code for "from anywhere" points at the phone app on GitHub Pages. If you publish your own copy, change the address in [`src/shared/site.js`](../src/shared/site.js):

```js
export const PHONE_APP_URL = 'https://<you>.github.io/shomer/phone/';
```

and enable Pages for the repository (Settings › Pages › Source: GitHub Actions). The [website workflow](../.github/workflows/pages.yml) publishes the site, the demo and the phone app on every push to `main`.
