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
            // SHOMER_SNAP_SIZE=800x1800 lets the screenshot script capture a whole page
            let size = env["SHOMER_SNAP_SIZE"]?.split(separator: "x").compactMap { Double($0) }
            window.setContentSize(size?.count == 2 ? NSSize(width: size![0], height: size![1]) : NSSize(width: 800, height: 612))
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

/// The menu bar item. On a site or app with a limit it becomes the live timer ("36:12 / 1h", ticking every second):
/// the idea is that timing yourself makes you spend the time on purpose. Click it for the details and today's
/// entertainment total. Off a limited site it is just the Shomer mark.
@MainActor
final class ShomerMenuBar: NSObject, NSMenuDelegate {
    private static let showTimerKey = "ShomerMenuBarTimer"
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var openHandler: () -> Void = {}
    private var summary: [(name: String, value: String, tone: NSColor)] = []
    private var goal: Int?
    private var focusActive = false
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private let tracker = LiveTimerTracker()
    private var liveItems: [NSMenuItem] = []
    private var showTimer: Bool {
        get { UserDefaults.standard.object(forKey: Self.showTimerKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.showTimerKey); render() }
    }

    override init() {
        super.init()
        if let img = Bundle.main.image(forResource: "menubar") {
            img.isTemplate = true
            img.size = NSSize(width: 14, height: 18)
            item.button?.image = img
            item.button?.imagePosition = .imageLeft
        } else {
            item.button?.title = "Shomer"
        }
        item.button?.toolTip = "Shomer"
        menu.delegate = self
        item.menu = menu
        schedulePoll(every: 4)
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.render() }
        }
        RunLoop.main.add(tick, forMode: .common) // keeps ticking while the menu is open
        tickTimer = tick
        poll()
    }

    private func schedulePoll(every sec: TimeInterval) {
        if let t = pollTimer, t.timeInterval == sec { return }
        pollTimer?.invalidate()
        let t = Timer(timeInterval: sec, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    func poll() {
        guard let token = readServiceToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/api/state") else { return }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data, let snap = try? JSONDecoder().decode(ShomerSnapshot.self, from: data) else { return }
            Task { @MainActor in self.apply(snap) }
        }.resume()
    }

    private func apply(_ snap: ShomerSnapshot) {
        ShomerNotifier.shared.process(snapshot: snap)
        tracker.ingest(snap)
        var rows: [(name: String, value: String, tone: NSColor)] = []
        if let f = snap.state.focus {
            rows.append(("Focus", "until " + ShomerFormat.timeOf(f.end), .controlAccentColor))
        }
        for l in snap.state.limits where l.applies {
            var txt = l.status == "off" ? "done for today" : l.status == "cooldown" ? "on a break" : "\(ShomerFormat.hm(l.leftSec / 60)) left"
            if l.trial == true { txt += " · trial" }
            if let p = l.pacing, p.enabled, p.multiplier > 1.05 { txt += String(format: " · %.1f×", p.multiplier) }
            let tone: NSColor = l.status == "off" ? .systemRed : l.leftSec <= 300 ? .systemOrange : .secondaryLabelColor
            rows.append((l.name, txt, tone))
        }
        summary = rows
        goal = ShomerNotifier.shared.prefs.goal
        focusActive = snap.state.focus != nil
        schedulePoll(every: tracker.isActive ? 2 : 4)
        render()
    }

    /// The menu bar title, and the live rows at the top of the menu when it is open.
    private func render() {
        guard let button = item.button else { return }
        let now = Date()
        if showTimer, let r = tracker.current(at: now) {
            let color: NSColor = !r.counting ? .secondaryLabelColor : r.isLow ? .systemOrange : .labelColor
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .medium)
            button.attributedTitle = NSAttributedString(string: " " + r.compactText, attributes: [.font: font, .foregroundColor: color, .baselineOffset: 0.5])
            button.toolTip = "\(r.name): \(ShomerFormat.stopwatch(r.usedSec)) of \(ShomerFormat.limitShort(r.allowedSec)) today"
        } else if !button.title.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
            button.toolTip = "Shomer"
        }
        updateLiveItems(now)
    }

    private func liveLines(_ now: Date) -> [NSAttributedString] {
        var out: [NSAttributedString] = []
        let bold = NSFont.menuFont(ofSize: 0).withWeight(.semibold)
        let mono = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let small = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        let gray: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.secondaryLabelColor]
        if let r = tracker.current(at: now) {
            let dot: NSColor = !r.counting ? .tertiaryLabelColor : r.isLow ? .systemOrange : .systemGreen
            let title = NSMutableAttributedString(string: "● ", attributes: [.font: bold, .foregroundColor: dot])
            title.append(NSAttributedString(string: r.name, attributes: [.font: bold, .foregroundColor: NSColor.labelColor]))
            if r.group != r.name {
                title.append(NSAttributedString(string: "  in \(r.group)", attributes: gray))
            }
            out.append(title)
            out.append(NSAttributedString(string: "\(ShomerFormat.stopwatch(r.usedSec)) of \(ShomerFormat.limitShort(r.allowedSec))  ·  \(ShomerFormat.stopwatch(r.leftSec)) left",
                                          attributes: [.font: mono, .foregroundColor: r.isLow ? NSColor.systemOrange : NSColor.labelColor]))
            var meta = [r.counting ? "This sitting " + (r.sittingSec < 60 ? "<1m" : ShomerFormat.hm(r.sittingSec / 60)) : "Paused while you are away"]
            if r.multiplier > 1.05 { meta.append(String(format: "time counts %.1f× faster", r.multiplier)) }
            out.append(NSAttributedString(string: meta.joined(separator: "  ·  "), attributes: gray))
        }
        let ent = tracker.entertainment(at: now)
        if ent >= 1 {
            var txt = "Entertainment today  \(ShomerFormat.stopwatch(ent))"
            if let goal { txt += ent / 60 > Double(goal) ? "  ·  past your \(ShomerFormat.hm(Double(goal))) goal" : "  of \(ShomerFormat.hm(Double(goal))) goal" }
            out.append(NSAttributedString(string: txt, attributes: tracker.isActive ? gray : [.font: mono]))
        }
        return out
    }

    private func updateLiveItems(_ now: Date) {
        guard !liveItems.isEmpty else { return }
        let lines = liveLines(now)
        for (i, it) in liveItems.enumerated() where i < lines.count { it.attributedTitle = lines[i] }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        liveItems = liveLines(Date()).map { line in
            // enabled (so macOS does not grey it out); clicking it opens Shomer
            let it = NSMenuItem(title: "", action: #selector(openApp), keyEquivalent: "")
            it.target = self
            it.attributedTitle = line
            return it
        }
        if !liveItems.isEmpty {
            liveItems.forEach(menu.addItem)
            menu.addItem(.separator())
        }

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
            menu.addItem(.sectionHeader(title: "Today"))
            let para = NSMutableParagraphStyle()
            para.tabStops = [NSTextTab(textAlignment: .right, location: 250)]
            let font = NSFont.menuFont(ofSize: 0)
            for row in summary.prefix(8) {
                // enabled, so macOS does not grey it out; choosing it opens Shomer
                let it = NSMenuItem(title: row.name, action: #selector(openApp), keyEquivalent: "")
                it.target = self
                let t = NSMutableAttributedString(string: row.name + "\t", attributes: [.font: font, .paragraphStyle: para])
                t.append(NSAttributedString(string: row.value, attributes: [.font: font, .foregroundColor: row.tone, .paragraphStyle: para]))
                it.attributedTitle = t
                menu.addItem(it)
            }
        }
        menu.addItem(.separator())
        let timerItem = NSMenuItem(title: "Live timer in the menu bar", action: #selector(toggleTimer), keyEquivalent: "")
        timerItem.target = self
        timerItem.state = showTimer ? .on : .off
        menu.addItem(timerItem)
        let closeItem = NSMenuItem(title: "Close Window", action: #selector(closeWindow), keyEquivalent: "w")
        closeItem.target = self
        menu.addItem(closeItem)
        poll()
    }

    func menuDidClose(_ menu: NSMenu) { liveItems = [] }

    @objc func openApp() { openHandler() }
    @objc func focus25() { sendQuickCommand(["type": "focus.start", "minutes": 25]) }
    @objc func focus60() { sendQuickCommand(["type": "focus.start", "minutes": 60]) }
    @objc func endFocus() { sendQuickCommand(["type": "focus.end"]) }
    @objc func toggleTimer() { showTimer.toggle() }
    @objc func closeWindow() { NSApp.windows.forEach { $0.close() } }

    private func sendQuickCommand(_ cmd: [String: Any]) {
        guard let token = readServiceToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/api/command"),
              let body = try? JSONSerialization.data(withJSONObject: ["cmd": cmd, "from": "Menu bar"]) else { return }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { _, _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self.poll()
            }
        }.resume()
    }
}

private extension NSFont {
    func withWeight(_ w: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: w)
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
            let bar = ShomerMenuBar()
            bar.openHandler = { [weak self] in
                Task { @MainActor in self?.showWindow() }
            }
            menuBar = bar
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
