// Screenshot a page with WebKit, off screen:   swift scripts/snap.swift URL OUT.png WIDTH HEIGHT light|dark DELAY_SECONDS
import AppKit
import WebKit

let a = CommandLine.arguments
guard a.count == 7, let url = URL(string: a[1]), let w = Double(a[3]), let h = Double(a[4]), let delay = Double(a[6]) else {
    print("usage: snap.swift URL OUT.png WIDTH HEIGHT light|dark DELAY"); exit(2)
}
let out = a[2], dark = a[5] == "dark"
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let cfg = WKWebViewConfiguration()
cfg.websiteDataStore = .nonPersistent()
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: w, height: h), configuration: cfg)
web.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
win.contentView = web
win.alphaValue = 0.01 // on screen (so pages render and animate normally), but invisible,
win.ignoresMouseEvents = true // untouchable
win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow))) // and behind every other window
win.orderFrontRegardless()
web.load(URLRequest(url: url))
DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
    web.takeSnapshot(with: WKSnapshotConfiguration()) { img, err in
        guard let img, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("snapshot failed: \(String(describing: err))"); exit(1) }
        let rep = NSBitmapImageRep(cgImage: cg)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
        print("\(out) \(rep.pixelsWide)x\(rep.pixelsHigh)")
        exit(0)
    }
}
app.run()
