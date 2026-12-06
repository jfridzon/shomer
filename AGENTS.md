# Working on Shomer

Notes for anyone (people or coding agents) changing this code.

- **No dependencies.** Node 22+ built-ins only, browser APIs only. No build step: the files in `src/` are what runs.
- **`src/core` runs everywhere** (Node, browsers, the phone). No `node:` imports there; Web Crypto, `TextEncoder` and plain JS only.
- **Every rule change is a command** in `src/core/commands.js` with `validate`, `classify` (tighten / loosen / neutral) and `describe`. A new way to loosen anything must classify as `loosen`, or the commitment gate is bypassed. Add a test.
- **Never touch what isn't ours.** The hosts file only between Shomer's markers; browser policy files only if they carry the `ShomerManaged` key.
- **Try changes without admin rights:** `npm run dev` runs the whole service in `.dev/` (hosts and policies are written into that folder). `npm test` must pass on macOS, Windows and Linux.
- **Copy:** short and plain. "computer" and "phone", never a brand of either. No exclamation marks.
- **Motion:** calm and damped, no bounce. Respect `prefers-reduced-motion`.
- **Site icons** are real favicons fetched at run time. Don't add bundled icons or third-party icon services (they would learn which sites people limit).
