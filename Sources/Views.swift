import AppKit

/// macOS 26 用系统的 Liquid Glass，旧系统用毛玻璃
func makeGlass(radius: CGFloat) -> NSView {
    if let type = NSClassFromString("NSGlassEffectView") as? NSView.Type {
        let view = type.init(frame: .zero)
        view.setValue(radius, forKey: "cornerRadius")
        return view
    }
    let view = NSVisualEffectView()
    view.material = .hudWindow
    view.blendingMode = .behindWindow
    view.state = .active
    let edge = radius * 2 + 1
    let mask = NSImage(size: NSSize(width: edge, height: edge), flipped: false) {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
        return true
    }
    mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    mask.resizingMode = .stretch
    view.maskImage = mask
    return view
}

final class IconView: NSView {
    var onPress: (() -> Void)?
    var image: CGImage? { didSet { if image !== oldValue { layer?.contents = image } } }

    init(label: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.minificationFilter = .trilinear
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }      // 鼠标统一由 RootView 处理
    override func accessibilityPerformPress() -> Bool { onPress?(); return onPress != nil }
}

/// 运行圆点和分隔线
final class ShapeView: NSView {
    var alpha: CGFloat
    init(alpha: CGFloat) { self.alpha = alpha; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        let r = min(bounds.width, bounds.height) / 2
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
    }
}

final class Bubble: NSView {
    private let glass = makeGlass(radius: 9)
    private let field = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        field.font = .systemFont(ofSize: 13)
        addSubview(glass)
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func show(_ text: String, x: CGFloat, y: CGFloat, maxX: CGFloat) {
        if field.stringValue != text { field.stringValue = text; field.sizeToFit() }
        let size = NSSize(width: field.frame.width + 20, height: 26)
        frame = NSRect(x: min(max(x - size.width / 2, 4), maxX - size.width - 4), y: y, width: size.width, height: size.height)
        glass.frame = bounds
        field.setFrameOrigin(NSPoint(x: 10, y: (size.height - field.frame.height) / 2))
        isHidden = false
    }
}

/// 折叠区图标：前四个 App 的缩略图和数量
func folderImage(icons: [CGImage], count: Int, dark: Bool) -> CGImage? {
    let n: CGFloat = 256
    guard let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let previous = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    defer { NSGraphicsContext.current = previous }
    let box = CGRect(x: 0, y: 0, width: n, height: n).insetBy(dx: 25, dy: 25)     // 与 App 图标自带的留白一致
    let path = NSBezierPath(roundedRect: box, xRadius: 47, yRadius: 47)
    (dark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.14)).setFill()
    path.fill()
    (dark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 1, alpha: 0.45)).setStroke()
    path.lineWidth = 3
    path.stroke()
    ctx.interpolationQuality = .high
    let s: CGFloat = 88
    for (i, icon) in icons.prefix(4).enumerated() {
        let x = i % 2 == 0 ? n / 2 - s - 1 : n / 2 + 1
        let y = i < 2 ? n / 2 + 1 : n / 2 - s - 1
        ctx.draw(icon, in: CGRect(x: x, y: y, width: s, height: s))
    }
    if count > 0 {
        let text = NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 48, weight: .semibold), .foregroundColor: dark ? NSColor.white : NSColor.black])
        let size = text.size()
        let w = max(size.width + 30, 66)
        let pill = CGRect(x: n - w - 2, y: n - 70, width: w, height: 66)
        (dark ? NSColor(white: 0.3, alpha: 1) : .white).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 33, yRadius: 33).fill()
        text.draw(at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2))
    }
    return ctx.makeImage()
}
