import AppKit
import SwiftUI

private let env = ProcessInfo.processInfo.environment
private let servicePort = Int(env["SHOMER_PORT"] ?? "") ?? 47321
private let dataDir = env["SHOMER_DATA"] ?? "/Library/Application Support/Shomer"
private let codeDir = env["SHOMER_CODE"] ?? "/usr/local/lib/shomer-app"

private func readServiceToken() -> String? {
    guard let t = try? String(contentsOfFile: "\(dataDir)/token", encoding: .utf8) else { return nil }
    let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? nil : s
}

private func nodeBinaryPath() -> String {
    if let p = try? String(contentsOfFile: "\(codeDir)/node-path", encoding: .utf8) {
        let s = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.isExecutableFile(atPath: s) { return s }
    }
    for p in ["/opt/homebrew/bin/node", "/usr/local/bin/node"] where FileManager.default.isExecutableFile(atPath: p) {
        return p
    }
    return "/usr/local/bin/node"
}

// MARK: - Child Browser Helper (shares Shomer.app TCC permissions)

final class BrowserHelperHost {
    private var proc: Process?
    private var stopped = false

    func start() {
        guard !stopped else { return }
        let scriptPath = "\(codeDir)/src/agent/main.js"
        guard FileManager.default.fileExists(atPath: scriptPath) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: nodeBinaryPath())
        p.arguments = [scriptPath]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.start() }
        }
        do {
            try p.run()
            proc = p
        } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.start() }
        }
    }

    func stop() {
        stopped = true
        proc?.terminationHandler = nil
        proc?.terminate()
    }
}

// MARK: - Native SwiftUI Window

@MainActor
final class ShomerWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let store: MacStore
    private let backgroundMode: Bool

    init(store: MacStore, backgroundMode: Bool) {
        self.store = store
        self.backgroundMode = backgroundMode

        for k in ["NSWindow Frame ShomerMain", "NSWindow Frame ShomerNativeMain", "NSWindow Frame ShomerNativePortraitV2", "NSWindow Frame ShomerNativeSplitV3"] {
            UserDefaults.standard.removeObject(forKey: k)
        }
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 612),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Shomer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 360, height: 540)
        window.isReleasedWhenClosed = false
        window.center()

        let scheme: ColorScheme? = env["SHOMER_APPEARANCE"]?.lowercased() == "light" ? .light : (env["SHOMER_APPEARANCE"]?.lowercased() == "dark" ? .dark : nil)
        if let scheme {
            window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        }
        let root = Group {
            if let scheme {
                MacRootView().environment(store).preferredColorScheme(scheme)
            } else {
                MacRootView().environment(store)
            }
        }
        let host = NSHostingController(rootView: root)
        window.contentViewController = host

        super.init()
        window.delegate = self
    }

    func show() {
        if let app = env["SHOMER_APPEARANCE"]?.lowercased() {
            let nsApp = NSAppearance(named: app == "light" ? .aqua : .darkAqua)
            NSApp.appearance = nsApp
            window.appearance = nsApp
        }
        if let tab = env["SHOMER_TAB"]?.lowercased(), let sec = MacSection(rawValue: tab) {
            store.section = sec
        }
        NSApp.setActivationPolicy(.regular)
        if !window.isVisible {
            window.setContentSize(NSSize(width: 800, height: 612))
            window.center()
        }
        store.startPolling()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let snapPath = env["SHOMER_SNAP"], !snapPath.isEmpty {
            waitForSnapshotAndCapture(to: snapPath, deadline: Date().addingTimeInterval(15))
        }
    }

    private func waitForSnapshotAndCapture(to path: String, deadline: Date) {
        if store.snapshot != nil || Date() >= deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.captureWindow(to: path)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.waitForSnapshotAndCapture(to: path, deadline: deadline)
        }
    }

    private func captureWindow(to path: String) {
        guard let target = window.contentView?.superview ?? window.contentView else { return }
        let bounds = target.bounds
        let scale: CGFloat = 2.0
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bounds.width * scale),
            pixelsHigh: Int(bounds.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        rep.size = bounds.size
        let app = window.appearance ?? NSApp.effectiveAppearance
        app.performAsCurrentDrawingAppearance {
            target.cacheDisplay(in: bounds, to: rep)
        }
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if backgroundMode {
            store.stopPolling()
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

// MARK: - Menu Bar Status Item

final class ShomerMenuBar: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var openHandler: () -> Void = {}
    private var summary: [(String, String)] = []
    private var focusActive = false
    private var timer: Timer?

    override init() {
        super.init()
        if let img = Bundle.main.image(forResource: "menubar") {
            img.isTemplate = true
            img.size = NSSize(width: 14, height: 18)
            item.button?.image = img
        } else {
            item.button?.title = "Shomer"
        }
        item.button?.toolTip = "Shomer"
        menu.delegate = self
        item.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func poll() {
        guard let token = readServiceToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/api/state") else { return }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data else { return }
            if let snap = try? JSONDecoder().decode(ShomerSnapshot.self, from: data) {
                Task { @MainActor in
                    ShomerNotifier.shared.process(snapshot: snap)
                }
            }
            guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let st = j["state"] as? [String: Any],
                  let lims = st["limits"] as? [[String: Any]] else { return }
            var rows: [(String, String)] = []
            var inFocus = false
            if let f = st["focus"] as? [String: Any], let end = f["end"] as? Double {
                inFocus = true
                rows.append(("Focus", "until " + DateFormatter.localizedString(from: Date(timeIntervalSince1970: end / 1000), dateStyle: .none, timeStyle: .short)))
            }
            for l in lims where (l["applies"] as? Bool) == true {
                let name = l["name"] as? String ?? ""
                let left = Int(((l["leftSec"] as? Double) ?? 0) / 60)
                let status = l["status"] as? String ?? ""
                var txt = status == "off" ? "done for today" : status == "cooldown" ? "break" : left >= 60 ? "\(left / 60)h \(left % 60)m left" : "\(left)m left"
                if let p = l["pacing"] as? [String: Any], (p["enabled"] as? Bool) == true, let mult = p["multiplier"] as? Double, mult > 1.05 {
                    txt += String(format: " · %.1f×", mult)
                }
                rows.append((name, txt))
            }
            DispatchQueue.main.async {
                self.summary = rows
                self.focusActive = inFocus
            }
        }.resume()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let openItem = NSMenuItem(title: "Open Shomer", action: #selector(openApp), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())
        if focusActive {
            let endF = NSMenuItem(title: "End Focus", action: #selector(endFocus), keyEquivalent: "")
            endF.target = self
            menu.addItem(endF)
        } else {
            let f25 = NSMenuItem(title: "Start Focus · 25 min", action: #selector(focus25), keyEquivalent: "")
            f25.target = self
            menu.addItem(f25)
            let f60 = NSMenuItem(title: "Start Focus · 1 hour", action: #selector(focus60), keyEquivalent: "")
            f60.target = self
            menu.addItem(f60)
        }

        if !summary.isEmpty {
            menu.addItem(.separator())
            for (n, v) in summary.prefix(8) {
                let it = NSMenuItem(title: "\(n) — \(v)", action: nil, keyEquivalent: "")
                it.isEnabled = false
                menu.addItem(it)
            }
        }
        menu.addItem(.separator())
        let closeItem = NSMenuItem(title: "Close Window", action: #selector(closeWindow), keyEquivalent: "w")
        closeItem.target = self
        menu.addItem(closeItem)
        poll()
    }

    @objc func openApp() { openHandler() }
    @objc func focus25() { sendQuickCommand(["type": "focus.start", "minutes": 25]) }
    @objc func focus60() { sendQuickCommand(["type": "focus.start", "minutes": 60]) }
    @objc func endFocus() { sendQuickCommand(["type": "focus.end"]) }
    @objc func closeWindow() { NSApp.windows.forEach { $0.close() } }

    private func sendQuickCommand(_ cmd: [String: Any]) {
        guard let token = readServiceToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/api/command"),
              let body = try? JSONSerialization.data(withJSONObject: ["cmd": cmd, "from": "Menu bar"]) else { return }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { [weak self] _, _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.poll() }
        }.resume()
    }
}

// MARK: - App Delegate & Entrypoint

@main
final class ShomerMacAppDelegate: NSObject, NSApplicationDelegate {
    private let background = CommandLine.arguments.contains("--background")
    private var winController: ShomerWindowController?
    private var menuBar: ShomerMenuBar?
    private let helper = BrowserHelperHost()
    private var store: MacStore?

    static func main() {
        let app = NSApplication.shared
        let delegate = ShomerMacAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let app = env["SHOMER_APPEARANCE"]?.lowercased() {
            NSApp.appearance = NSAppearance(named: app == "light" ? .aqua : .darkAqua)
        }
        buildMainMenu()
        Task { @MainActor in ShomerNotifier.shared.requestAuthorization() }
        if background {
            NSApp.setActivationPolicy(.accessory)
            menuBar = ShomerMenuBar()
            menuBar?.openHandler = { [weak self] in
                Task { @MainActor in self?.showWindow() }
            }
            if env["SHOMER_HELPER"] != "off" {
                helper.start()
            }
        } else {
            Task { @MainActor in self.showWindow() }
        }
    }

    @MainActor
    func showWindow() {
        if store == nil { store = MacStore() }
        if winController == nil, let store {
            winController = ShomerWindowController(store: store, backgroundMode: background)
        }
        winController?.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in self.showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !background
    }

    func applicationWillTerminate(_ notification: Notification) {
        helper.stop()
    }

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Shomer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Shomer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        if !background {
            appMenu.addItem(withTitle: "Quit Shomer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }
}
