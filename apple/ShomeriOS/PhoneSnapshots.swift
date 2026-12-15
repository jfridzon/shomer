import SwiftUI
import UIKit

/// README screenshots from a real iPhone (`node scripts/screenshots.mjs --device`). Launched with SHOMER_PHONE_SNAPS and
/// a demo pairing link, the app shows the demo computer, walks its tabs in dark and light and saves each screen to
/// Documents/snaps. The demo pairing lives only in memory: the real pairing, widgets, notifications and the Live
/// Activity are left alone, and the next normal launch is back on the real computer.
@MainActor
enum PhoneSnapshots {
    static let enabled = ProcessInfo.processInfo.environment["SHOMER_PHONE_SNAPS"] != nil

    static func run(_ store: PhoneStore) async {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = docs.appendingPathComponent("snaps", isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        for _ in 0..<80 where store.lastSyncedAt == nil {
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard store.lastSyncedAt != nil else {
            try? "Could not reach the demo computer: \(store.errorText ?? "no answer")".write(to: dir.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
            return
        }

        let raw = ProcessInfo.processInfo.environment["SHOMER_PHONE_SNAPS"] ?? ""
        let asked = raw.split(separator: ",").map(String.init).filter { $0 != "1" }
        let tabs = asked.isEmpty ? ["today", "focus", "limits", "insights", "settings"] : asked
        for style in [UIUserInterfaceStyle.dark, .light] {
            window?.overrideUserInterfaceStyle = style
            for tab in tabs {
                store.tab = tab
                try? await Task.sleep(for: .seconds(2.5))
                await store.refresh()
                try? await Task.sleep(for: .seconds(1))
                if let png = capture()?.pngData() {
                    try? png.write(to: dir.appendingPathComponent("phone-\(tab)-\(style == .dark ? "dark" : "light").png"))
                }
            }
        }
        try? "done".write(to: dir.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    /// The app's window at 2x (the status bar belongs to the system and is drawn later by the script).
    private static func capture() -> UIImage? {
        guard let w = window else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: w.bounds, format: format).image { _ in
            _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: true)
        }
    }
}
