// Lays iPhone screen captures side by side with rounded screen corners and a 9:41 status bar, on a transparent
// background. Usage: swift scripts/phone-frame.swift out.png dark|light shot1.png shot2.png ...
import AppKit

let args = CommandLine.arguments
let out = args[1], dark = args[2] == "dark"
let shots = args.dropFirst(3).compactMap { NSImage(contentsOfFile: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
guard let first = shots.first else { fatalError("no images") }
let w = CGFloat(first.width), h = CGFloat(first.height), s = w / 393 // pixels per point
let gap = 28 * s, pad = 8 * s
let W = pad * 2 + w * CGFloat(shots.count) + gap * CGFloat(shots.count - 1), H = h + pad * 2
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let fg = dark ? NSColor.white : NSColor.black
for (i, img) in shots.enumerated() {
    let r = CGRect(x: pad + CGFloat(i) * (w + gap), y: pad, width: w, height: h)
    let path = CGPath(roundedRect: r, cornerWidth: 55 * s, cornerHeight: 55 * s, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3 * s), blur: 6 * s, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.draw(img, in: r)
    // status bar
    let top = r.maxY
    let island = CGRect(x: r.midX - 62.5 * s, y: top - 11 * s - 37 * s, width: 125 * s, height: 37 * s)
    ctx.addPath(CGPath(roundedRect: island, cornerWidth: 18.5 * s, cornerHeight: 18.5 * s, transform: nil))
    ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    let time = NSAttributedString(string: "9:41", attributes: [.font: NSFont.systemFont(ofSize: 17 * s, weight: .semibold), .foregroundColor: fg])
    let ts = time.size()
    time.draw(at: CGPoint(x: r.minX + 61 * s - ts.width / 2, y: top - 29.5 * s - ts.height / 2))
    var x = r.maxX - 30 * s
    for name in ["battery.100percent", "wifi", "cellularbars"] {
        let cfg = NSImage.SymbolConfiguration(pointSize: 15 * s, weight: .semibold).applying(.init(paletteColors: [fg]))
        if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let sz = sym.size
            x -= sz.width
            sym.draw(in: CGRect(x: x, y: top - 29.5 * s - sz.height / 2, width: sz.width, height: sz.height))
            x -= 6 * s
        }
    }
    ctx.restoreGState()
    ctx.addPath(path); ctx.setStrokeColor(NSColor.gray.withAlphaComponent(0.35).cgColor); ctx.setLineWidth(1.5 * s); ctx.strokePath()
}
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
