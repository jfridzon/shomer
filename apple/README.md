# Shomer for Mac & iPhone (Native SwiftUI)

Native macOS, iOS, WidgetKit, and Live Activities suite built with XcodeGen and SwiftUI.

## Structure

- `Shared/Model/` — Models, `CryptoKit` HMAC-SHA256 / PBKDF2-SHA256 / AES-256-GCM (byte-compatible with `src/core/`), command classification, local macOS + remote Wi-Fi / mDNS / GitHub relay clients, `NSFileCoordinator` App Group store, and `ShomerLiveTimer` (the ticking "time used / limit" reading shared by the menu bar and the Live Activity).
- `Shared/UI/` — `ShomerMarkView` (exact 1024x1024 shin-padlock vector geometry with **Vertical lift** and **Mechanical pivot** animations), `ShomerSoundPlayer` (synthesized PCM WAV mechanical lock sounds: Brass Padlock, Precision Latch, Heavy Vault, Crisp Snap), progress rings, pacing pills, and favicon loader.
- `Shared/Intents/` — App Intents (`StartFocusIntent`, `RefreshShomerIntent`) and `FocusActivityAttributes` / `SessionActivityAttributes` (live timer) for Dynamic Island and Lock Screen Live Activities.
- `ShomerMac/` — Native macOS SwiftUI app (`app.shomer.Shomer`) with `--background` menu bar (live timer `36:12 / 1h` on limited sites, toggle in its menu) + browser helper host (`src/agent/main.js`), `UNUserNotificationCenter` alerts, and instant tightening/loosening gating.
- `ShomeriOS/` — Native iOS SwiftUI companion app with QR scanner, Wi-Fi / `.local` mDNS + encrypted GitHub relay sync, Focus (presets, fractional minutes, until-time), Limits + Sub-limits + Session Pacing, and Insights.
- `ShomerWidgets/` — Home Screen / Lock Screen widgets, Control Center Focus action, and the Focus and live-timer Live Activities.
- `Tests/` — Swift Testing suite covering crypto byte-compatibility, pairing links, geometry bounds, and command classification.

## Commands

```sh
# Regenerate Shomer.xcodeproj after editing project.yml
xcodegen generate --spec apple/project.yml

# Build universal native Shomer.app for macOS into dist/Shomer.app
npm run build:mac

# Run iOS unit tests in Simulator
xcodebuild -project apple/Shomer.xcodeproj -scheme ShomeriOS \
  -destination 'platform=iOS Simulator,name=iPhone 14 Pro' test

# Install ShomeriOS to paired iPhone over Wi-Fi/USB (requires an Xcode Apple ID)
apple/scripts/install-ios.sh --force

# Enable 30-minute background auto-renew LaunchAgent for 7-day free signing profiles
apple/scripts/auto-renew-ios.sh on
```
