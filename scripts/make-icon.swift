import AppKit

let out = "build/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: out)
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.06
    let r = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    NSColor(calibratedWhite: 0.11, alpha: 1).setFill()
    NSBezierPath(roundedRect: r, xRadius: s * 0.22, yRadius: s * 0.22).fill()
    let colors: [NSColor] = [.systemGreen, .systemYellow, .systemRed]
    let heights: [CGFloat] = [0.30, 0.46, 0.62]
    let bw = s * 0.13, gap = s * 0.07
    let total = 3 * bw + 2 * gap
    var x = (s - total) / 2
    let base = s * 0.24
    for i in 0..<3 {
        colors[i].setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: base, width: bw, height: s * heights[i]),
                     xRadius: bw / 2, yRadius: bw / 2).fill()
        x += bw + gap
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
