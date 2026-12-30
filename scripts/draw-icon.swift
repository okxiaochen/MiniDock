// 画 App 图标：swift scripts/draw-icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit

func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

func draw() {
    let box = NSRect(x: 100, y: 100, width: 824, height: 824)
    let base = rounded(box, 186)
    NSGradient(colors: [NSColor(red: 0.36, green: 0.55, blue: 1, alpha: 1), NSColor(red: 0.62, green: 0.36, blue: 0.95, alpha: 1)])!.draw(in: base, angle: -60)
    // Dock
    let bar = NSRect(x: 164, y: 236, width: 696, height: 212)
    NSColor(white: 1, alpha: 0.34).setFill(); rounded(bar, 66).fill()
    NSColor(white: 1, alpha: 0.6).setStroke(); let rim = rounded(bar.insetBy(dx: 3, dy: 3), 63); rim.lineWidth = 6; rim.stroke()
    let colors = [NSColor(red: 1, green: 0.45, blue: 0.4, alpha: 1), NSColor(red: 1, green: 0.78, blue: 0.25, alpha: 1), NSColor(red: 0.3, green: 0.82, blue: 0.5, alpha: 1)]
    for (i, c) in colors.enumerated() { c.setFill(); rounded(NSRect(x: 200 + CGFloat(i) * 158, y: 276, width: 132, height: 132), 34).fill() }
    // 折叠区，以及展开的面板
    NSColor(white: 1, alpha: 0.55).setFill(); rounded(NSRect(x: 690, y: 276, width: 132, height: 132), 34).fill()
    let panel = NSRect(x: 500, y: 500, width: 360, height: 300)
    NSColor(white: 1, alpha: 0.34).setFill(); rounded(panel, 66).fill()
    NSColor(white: 1, alpha: 0.6).setStroke(); let edge = rounded(panel.insetBy(dx: 3, dy: 3), 63); edge.lineWidth = 6; edge.stroke()
    NSColor.white.setFill()
    for i in 0..<2 { for j in 0..<2 {
        rounded(NSRect(x: 548 + CGFloat(i) * 146, y: 536 + CGFloat(j) * 122, width: 106, height: 106), 28).fill()
        rounded(NSRect(x: 712 + CGFloat(i) * 48, y: 298 + CGFloat(j) * 48, width: 40, height: 40), 11).fill()
    } }
}

let out = URL(fileURLWithPath: "build/AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = size * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    draw()
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
} }
