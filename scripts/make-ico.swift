// Builds windows/shomer.ico from the brand PNG: small sizes as 32-bit bitmaps (what the Windows tray
// and .NET's Icon class read reliably), 256 px as PNG.   swift scripts/make-ico.swift
import AppKit

let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: "src/shared/brand/icon-512.png") as CFURL, nil)!
let image = CGImageSourceCreateImageAtIndex(src, 0, nil)!

func render(_ n: Int) -> [UInt8] {
    var px = [UInt8](repeating: 0, count: n * n * 4)
    let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
    return px // RGBA premultiplied, top row first
}
func le16(_ v: Int) -> [UInt8] { [UInt8(v & 255), UInt8(v >> 8 & 255)] }
func le32(_ v: Int) -> [UInt8] { le16(v & 0xffff) + le16(v >> 16 & 0xffff) }

func bmp(_ n: Int) -> [UInt8] {
    let px = render(n)
    var out = le32(40) + le32(n) + le32(n * 2) + le16(1) + le16(32) + le32(0) + le32(0) + le32(0) + le32(0) + le32(0) + le32(0)
    for y in (0..<n).reversed() { // bottom-up, straight alpha BGRA
        for x in 0..<n {
            let i = (y * n + x) * 4, a = Int(px[i + 3])
            let un = { (c: UInt8) -> UInt8 in a == 0 ? 0 : UInt8(min(255, Int(c) * 255 / a)) }
            out += [un(px[i + 2]), un(px[i + 1]), un(px[i]), px[i + 3]]
        }
    }
    let maskRow = ((n + 31) / 32) * 4
    out += [UInt8](repeating: 0, count: maskRow * n) // alpha does the masking
    return out
}
func png(_ n: Int) -> [UInt8] {
    let rep = NSBitmapImageRep(cgImage: image)
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGraphicsContext.current?.imageInterpolation = .high
    rep.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
    NSGraphicsContext.restoreGraphicsState()
    return [UInt8](r.representation(using: .png, properties: [:])!)
}

let sizes = [16, 20, 24, 32, 40, 48, 64, 256]
let blobs = sizes.map { $0 == 256 ? png($0) : bmp($0) }
var out = le16(0) + le16(1) + le16(sizes.count)
var offset = 6 + 16 * sizes.count
for (n, b) in zip(sizes, blobs) {
    out += [UInt8(n == 256 ? 0 : n), UInt8(n == 256 ? 0 : n), 0, 0] + le16(1) + le16(32) + le32(b.count) + le32(offset)
    offset += b.count
}
for b in blobs { out += b }
try! Data(out).write(to: URL(fileURLWithPath: "windows/shomer.ico"))
print("windows/shomer.ico: \(sizes.map(String.init).joined(separator: ", ")) px, \(out.count) bytes")
