// Render an SVG to a PNG with AppKit:   swift scripts/svg-png.swift IN.svg OUT.png WIDTH [HEIGHT]
import AppKit
let a = CommandLine.arguments
guard a.count >= 4, let w = Int(a[3]), let img = NSImage(contentsOf: URL(fileURLWithPath: a[1])) else {
    print("usage: svg-png.swift IN.svg OUT.png WIDTH [HEIGHT]")
    exit(1)
}
let h = a.count > 4 ? Int(a[4])! : w
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: w, height: h)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
let src = img.size
let scale = (src.width > 0 && src.height > 0) ? min(CGFloat(w) / src.width, CGFloat(h) / src.height) : 1
let dw = src.width > 0 ? src.width * scale : CGFloat(w)
let dh = src.height > 0 ? src.height * scale : CGFloat(h)
img.draw(in: NSRect(x: (CGFloat(w) - dw) / 2, y: (CGFloat(h) - dh) / 2, width: dw, height: dh))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
