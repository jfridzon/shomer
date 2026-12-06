// Shomer for Mac: a native window around the app the service serves on 127.0.0.1, a menu bar item with
// time left, and the host for the browser helper (so macOS asks "Shomer" for browser access, not "node").
//
// Modes
//   Shomer               the window (what Finder and Spotlight open)
//   Shomer --background  started at login by launchd: menu bar item + browser helper, no window
// Opening the app while the background copy runs just brings up its window.

import AppKit
import WebKit

// SHOMER_PORT / SHOMER_DATA / SHOMER_CODE point the app at a development sandbox (npm run dev).
// SHOMER_HELPER=off keeps the menu bar item but not the browser helper, for a service that counts time another way.
let env = ProcessInfo.processInfo.environment
let servicePort = Int(env["SHOMER_PORT"] ?? "") ?? 47321
let dataDir = env["SHOMER_DATA"] ?? "/Library/Application Support/Shomer"
let codeDir = env["SHOMER_CODE"] ?? "/usr/local/lib/shomer-app"

func readToken() -> String? {
    guard let t = try? String(contentsOfFile: "\(dataDir)/token", encoding: .utf8) else { return nil }
    let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? nil : s
}

func nodePath() -> String {
    if let p = try? String(contentsOfFile: "\(codeDir)/node-path", encoding: .utf8) {
        let s = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.isExecutableFile(atPath: s) { return s }
    }
    for p in ["/opt/homebrew/bin/node", "/usr/local/bin/node"] where FileManager.default.isExecutableFile(atPath: p) { return p }
    return "/usr/local/bin/node"
}

// MARK: - The browser helper, kept running as a child so it shares this app's permissions

final class Helper {
    private var proc: Process?
    private var stopped = false

    func start() {
        guard !stopped else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: nodePath())
        p.arguments = ["\(codeDir)/src/agent/main.js"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            // restart after a pause; the service may be updating
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.start() }
        }
        do { try p.run(); proc = p } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.start() }
        }
    }

    func stop() { stopped = true; proc?.terminationHandler = nil; proc?.terminate() }
}

// MARK: - Window

final class WindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    let window: NSWindow
    let web: WKWebView

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Shomer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 380, height: 480)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("ShomerMain")
        if window.frame.origin == .zero { window.center() }

        // real vibrancy behind the sidebar; the page draws its own surfaces on top
        let glass = NSVisualEffectView()
        glass.material = .sidebar
        glass.blendingMode = .behindWindow
        glass.state = .followsWindowActiveState

        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: conf)
        web.setValue(false, forKey: "drawsBackground")
        web.allowsBackForwardNavigationGestures = false
        web.translatesAutoresizingMaskIntoConstraints = false

        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        window.delegate = self
        window.contentView = glass
        glass.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: glass.leadingAnchor), web.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            web.topAnchor.constraint(equalTo: glass.topAnchor), web.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        // the top strip moves the window, like a title bar
        let drag = DragStrip()
        drag.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(drag)
        NSLayoutConstraint.activate([
            drag.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: 80), drag.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            drag.topAnchor.constraint(equalTo: glass.topAnchor), drag.heightAnchor.constraint(equalToConstant: 28),
        ])
        load()
    }

    func load() {
        guard let token = readToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/app/?shell=mac&platform=mac#t=\(token)") else {
            showProblem("Shomer’s service is not running. Open Terminal and run: shomer doctor")
            return
        }
        web.load(URLRequest(url: url))
    }

    func showProblem(_ text: String) {
        let html = """
        <html><body style="font:15px -apple-system;display:grid;place-items:center;height:100vh;margin:0;color:#666;background:transparent;text-align:center">
        <div><p>\(text)</p><button onclick="location.reload()" style="font:inherit;padding:8px 16px;border-radius:16px;border:0;background:#1F5BFF;color:#fff">Try again</button></div></body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        if web.url == nil || web.url?.host != "127.0.0.1" { load() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // retry a few times while the service starts
    private var retries = 0
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        retries += 1
        if retries < 10 { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.load() } }
        else { showProblem("Shomer’s service is not answering. Open Terminal and run: shomer doctor") }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { retries = 0 }

    // only our own pages open inside; links go to the default browser
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload { decisionHandler(.download); return }
        if let u = action.request.url, u.host == "127.0.0.1" || u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { decisionHandler(.allow); return }
        if let u = action.request.url { NSWorkspace.shared.open(u) }
        decisionHandler(.cancel)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = action.request.url { NSWorkspace.shared.open(u) }
        return nil
    }
    // CSV export arrives as a download
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = Downloads.shared }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = Downloads.shared }

    func windowWillClose(_ notification: Notification) {
        // the window closes; Shomer keeps running in the menu bar
        NSApp.setActivationPolicy(.accessory)
    }
}

final class Downloads: NSObject, WKDownloadDelegate {
    static let shared = Downloads()
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        var url = dir.appendingPathComponent(suggestedFilename)
        var n = 1
        while FileManager.default.fileExists(atPath: url.path) { n += 1; url = dir.appendingPathComponent("\(n)-\(suggestedFilename)") }
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) {}
}

final class DragStrip: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func mouseUp(with event: NSEvent) { if event.clickCount == 2 { window?.performZoom(nil) } }
}

// MARK: - Menu bar

final class MenuBar: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var open: () -> Void = {}
    private var summary: [(String, String)] = []
    private var timer: Timer?

    override init() {
        super.init()
        if let img = Bundle.main.image(forResource: "menubar") {
            img.isTemplate = true
            img.size = NSSize(width: 14, height: 18)
            item.button?.image = img
        } else { item.button?.title = "Shomer" }
        item.button?.toolTip = "Shomer"
        menu.delegate = self
        item.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func poll() {
        guard let token = readToken(), let url = URL(string: "http://127.0.0.1:\(servicePort)/api/state") else { return }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let st = j["state"] as? [String: Any], let lims = st["limits"] as? [[String: Any]] else { return }
            var rows: [(String, String)] = []
            if let f = st["focus"] as? [String: Any], let end = f["end"] as? Double {
                rows.append(("Focus", "until " + DateFormatter.localizedString(from: Date(timeIntervalSince1970: end / 1000), dateStyle: .none, timeStyle: .short)))
            }
            for l in lims where (l["applies"] as? Bool) == true {
                let name = l["name"] as? String ?? ""
                let left = Int(((l["leftSec"] as? Double) ?? 0) / 60)
                let status = l["status"] as? String ?? ""
                rows.append((name, status == "off" ? "done for today" : left >= 60 ? "\(left / 60)h \(left % 60)m left" : "\(left)m left"))
            }
            DispatchQueue.main.async { self.summary = rows }
        }.resume()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let o = NSMenuItem(title: "Open Shomer", action: #selector(openApp), keyEquivalent: "o"); o.target = self; menu.addItem(o)
        if !summary.isEmpty {
            menu.addItem(.separator())
            for (n, v) in summary.prefix(8) {
                let it = NSMenuItem(title: "\(n) — \(v)", action: nil, keyEquivalent: ""); it.isEnabled = false; menu.addItem(it)
            }
        }
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Close Window", action: #selector(closeWindow), keyEquivalent: "w"); q.target = self; menu.addItem(q)
        poll()
    }
    @objc func openApp() { open() }
    @objc func closeWindow() { NSApp.windows.forEach { $0.close() } }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let background = CommandLine.arguments.contains("--background")
    var win: WindowController?
    var bar: MenuBar?
    let helper = Helper()

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMainMenu()
        if background {
            NSApp.setActivationPolicy(.accessory)
            bar = MenuBar()
            bar?.open = { [weak self] in self?.showWindow() }
            if env["SHOMER_HELPER"] != "off" { helper.start() }
        } else {
            showWindow()
        }
    }

    func showWindow() {
        if win == nil { win = WindowController() }
        win?.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
    // the background copy stays for the menu bar and the helper; the plain window app quits with its window
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !background }
    func applicationWillTerminate(_ n: Notification) { helper.stop() }

    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Shomer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Shomer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // the background copy hosts the browser helper, so it has no Quit; closing the window is enough
        if !background { appMenu.addItem(withTitle: "Quit Shomer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q") }
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
