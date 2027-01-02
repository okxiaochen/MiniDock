import AppKit

private let glassType = NSClassFromString("NSGlassEffectView") as? NSView.Type

/// macOS 26 用系统的 Liquid Glass，旧系统用毛玻璃
func makeGlass(radius: CGFloat) -> NSView {
    if let glassType {
        let view = glassType.init(frame: .zero)
        view.setValue(radius, forKey: "cornerRadius")
        // 固定跟随系统深浅色；否则玻璃会随背景变暗变亮，而上面的文字和圆点不会跟着变
        if glassType.instancesRespond(to: Selector(("set_adaptiveAppearance:"))) { view.setValue(1, forKey: "_adaptiveAppearance") }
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

/// 折叠区面板的玻璃。公开的默认样式面积一大就发白，所以用系统小组件的材质，它会透出更多背后的颜色。
/// 材质编号没有公开，系统不支持时退回公开的 clear 样式。
private func makePanelGlass(radius: CGFloat) -> NSView {
    let view = makeGlass(radius: radius)
    guard let glassType else { return view }
    if glassType.instancesRespond(to: Selector(("set_variant:"))) {
        view.setValue(4, forKey: "_variant")
        view.setValue(Scrim(radius: radius, light: 0.12, dark: 0.3), forKey: "contentView")
    } else {
        view.setValue(1, forKey: "style")      // NSGlassEffectView.Style.clear
        view.setValue(Scrim(radius: radius), forKey: "contentView")
    }
    return view
}

/// 面板背景：柔和的外阴影 + 玻璃 + 极细的描边
final class PanelBackground: NSView {
    private let radius: CGFloat
    private let glass: NSView
    private let shadowLayer = CALayer(), shadowMask = CAShapeLayer(), rim = CAShapeLayer()

    init(radius: CGFloat) {
        self.radius = radius
        glass = makePanelGlass(radius: radius)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        shadowLayer.shadowColor = .black
        shadowLayer.shadowOpacity = 0.2
        shadowLayer.shadowRadius = 16
        shadowLayer.shadowOffset = CGSize(width: 0, height: -5)
        shadowMask.fillRule = .evenOdd         // 阴影只画在外面，不弄脏玻璃
        shadowLayer.mask = shadowMask
        layer?.addSublayer(shadowLayer)
        addSubview(glass)
        let edge = NSView()
        edge.wantsLayer = true
        edge.layer?.addSublayer(rim)
        addSubview(edge)
        rim.fillColor = nil
        rim.lineWidth = 0.5
        updateRim()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateRim() }
    private func updateRim() {
        rim.strokeColor = effectiveAppearance.isDark ? CGColor(gray: 1, alpha: 0.22) : CGColor(gray: 0, alpha: 0.1)
    }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        glass.frame = bounds
        let r = min(radius, size.width / 2, size.height / 2)
        let path = CGPath(roundedRect: bounds, cornerWidth: r, cornerHeight: r, transform: nil)
        shadowLayer.shadowPath = path
        let outside = CGMutablePath()
        outside.addRect(bounds.insetBy(dx: -60, dy: -60))
        outside.addPath(path)
        shadowMask.path = outside
        rim.path = CGPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), cornerWidth: r, cornerHeight: r, transform: nil)
    }
}

/// 玻璃上的一层淡底色：背后内容与深浅色模式相反时，文字也看得清
private final class Scrim: NSView {
    private let radius: CGFloat, light: CGFloat, dark: CGFloat
    init(radius: CGFloat, light: CGFloat = 0.26, dark: CGFloat = 0.42) {
        self.radius = radius; self.light = light; self.dark = dark
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        (effectiveAppearance.isDark ? NSColor(white: 0.1, alpha: dark) : NSColor(white: 1, alpha: light)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

/// 玻璃上的文字：带一圈反色柔光，背后颜色接近时也能看清
final class GlassLabel: NSTextField {
    convenience init(_ text: String, font: NSFont) {
        self.init(labelWithString: text)
        self.font = font
        wantsLayer = true
        updateGlow()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateGlow() }
    private func updateGlow() {
        let glow = NSShadow()
        glow.shadowColor = effectiveAppearance.isDark ? NSColor(white: 0, alpha: 0.8) : NSColor(white: 1, alpha: 0.7)
        glow.shadowBlurRadius = 3
        shadow = glow
    }
}

final class IconView: NSView {
    var onPress: (() -> Void)?
    var image: CGImage? { didSet { if image !== oldValue { layer?.contents = image } } }
    private let badgeView = BadgeView()
    var badge: String? {
        didSet {
            guard badge != oldValue else { return }
            badgeView.isHidden = badge == nil
            badgeView.text = badge ?? ""
            setAccessibilityValue(badge)
            placeBadge()
        }
    }
    /// 折叠区图标散开时，总数淡出，换成各个 App 自己的角标
    var badgeAlpha: CGFloat = 1 { didSet { if badgeAlpha != oldValue { badgeView.alphaValue = badgeAlpha } } }
    private var moonLayer: CALayer?
    /// 很久没用：右下角显示月亮，和右上角的角标错开
    var moon = false {
        didSet {
            guard moon != oldValue else { return }
            if moon, moonLayer == nil {
                let m = CALayer()
                m.contents = moonIcon
                m.minificationFilter = .trilinear
                layer?.addSublayer(m)
                moonLayer = m
            }
            moonLayer?.isHidden = !moon
            setAccessibilityHelp(moon ? L("Not used lately", "很久没用") : nil)
            placeMoon()
        }
    }
    private func placeMoon() {
        guard moon else { return }
        let s = bounds.width * 0.46       // 图片四周有留白，实际看到的约是三分之一
        moonLayer?.frame = CGRect(x: bounds.width - s + s * 0.1, y: -s * 0.1, width: s, height: s)
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); placeBadge(); placeMoon() }
    private func placeBadge() {
        guard let badge else { return }
        let h = bounds.width * 0.36, w = BadgeView.width(badge, height: h)
        badgeView.frame = NSRect(x: bounds.width - w + h * 0.06, y: bounds.height - h + h * 0.06, width: w, height: h)
    }

    /// 直接放在桌面上时加一圈柔和的阴影
    func castShadow() {
        let soft = NSShadow()
        soft.shadowColor = NSColor(white: 0, alpha: 0.28)
        soft.shadowBlurRadius = 9
        soft.shadowOffset = NSSize(width: 0, height: -3)
        shadow = soft
    }

    init(label: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.minificationFilter = .trilinear
        layer?.masksToBounds = false
        badgeView.isHidden = true
        addSubview(badgeView)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }      // 鼠标统一由 RootView 处理
    override func accessibilityPerformPress() -> Bool { onPress?(); return onPress != nil }
}

/// 折叠区标题旁的小按钮
final class PillButton: NSView {
    var onPress: (() -> Void)?
    private let label: GlassLabel
    init(_ text: String) {
        label = GlassLabel(text, font: .systemFont(ofSize: 11, weight: .medium))
        label.sizeToFit()
        super.init(frame: NSRect(x: 0, y: 0, width: label.frame.width + 16, height: 20))
        label.setFrameOrigin(NSPoint(x: 8, y: (20 - label.frame.height) / 2))
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }      // 鼠标统一由 RootView 处理
    override func accessibilityPerformPress() -> Bool { onPress?(); return onPress != nil }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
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

/// 标出能唤出 Dock 的那段屏幕底边
final class RevealHint: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { needsDisplay = true }
        super.setFrameSize(size)
    }
    override func draw(_ dirtyRect: NSRect) {
        let color = NSColor.controlAccentColor
        NSGradient(starting: color.withAlphaComponent(0.65), ending: color.withAlphaComponent(0))?.draw(in: bounds, angle: 90)
        let side = NSGradient(starting: .white, ending: NSColor(white: 1, alpha: 0))   // 白边让它在任何壁纸上都看得清
        for x in [0, bounds.width - 2] { side?.draw(in: NSRect(x: x, y: 0, width: 2, height: bounds.height), angle: 90) }
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 7).fill()
        color.setFill()
        NSRect(x: 2, y: 0, width: bounds.width - 4, height: 5).fill()
    }
}

final class Bubble: NSView {
    private let glass: NSView
    private let field = NSTextField(labelWithString: "")
    init(radius: CGFloat = 9) {
        glass = makeGlass(radius: radius)
        super.init(frame: .zero)
        field.font = .systemFont(ofSize: 13)
        addSubview(glass)
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// group 是所在折叠区的名字，用浅色写在前面
    func show(_ text: String, in group: String? = nil, x: CGFloat, y: CGFloat, maxX: CGFloat) {
        let lead = group.map { $0 + "  " } ?? ""
        if field.stringValue != lead + text {
            let font = NSFont.systemFont(ofSize: 13)
            let s = NSMutableAttributedString(string: lead, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
            s.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
            field.attributedStringValue = s
            field.sizeToFit()
        }
        let size = NSSize(width: field.frame.width + 20, height: 26)
        frame = NSRect(x: min(max(x - size.width / 2, 4), maxX - size.width - 4), y: y, width: size.width, height: size.height)
        glass.frame = bounds
        field.setFrameOrigin(NSPoint(x: 10, y: (size.height - field.frame.height) / 2))
        isHidden = false
    }
}

/// 折叠区图标：四个 App 的缩略图，有通知的带红点
/// 带阴影的单个图标。算阴影很慢，所以先画好，散开动画的每一帧直接用。图标占中间 256，四周各留 32。
func cardImage(_ icon: CGImage, dark: Bool) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: 320, height: 320, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    let rect = CGRect(x: 32, y: 32, width: 256, height: 256)
    if dark {           // 黑色图标在深色 Dock 上要有一圈浅边才看得见
        ctx.setShadow(offset: .zero, blur: 9, color: CGColor(gray: 1, alpha: 0.5))
        ctx.draw(icon, in: rect)
    }
    ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 16, color: CGColor(gray: 0, alpha: 0.35))
    ctx.draw(icon, in: rect)
    return ctx.makeImage()
}

/// 折叠区图标，用 cardImage 画好的图标拼成。平时摞着，最前面的一张最大；spread 从 0 到 1 时散开，能看清前四个，
/// 各自的未读数也跟着显示出来。有未读的排在前面，所以先放右边：角标在外侧，不会和别的图标混淆。
typealias FolderSpot = (x: CGFloat, y: CGFloat, size: CGFloat, angle: CGFloat)     // 中心、可见大小、角度

/// 两到四个 App 散开后的位置（256×256）：从左到右、从上到下。点击时也按它判断点中了哪个。
func folderSpots(_ count: Int) -> [FolderSpot] {
    switch count {
    case 2: return [(70, 128, 106, 6), (186, 128, 106, -6)]
    case 3: return [(66, 158, 102, 10), (190, 158, 102, -10), (128, 80, 100, 0)]
    default: return [(72, 172, 94, 10), (184, 172, 94, -10), (80, 80, 94, 4), (176, 80, 94, -4)]
    }
}

/// slots 是各个 App 散开后的位置编号；不传就按 icons 的顺序
func folderImage(icons: [(id: String, image: CGImage, badge: String?)], slots: [Int]? = nil, spread: CGFloat, dark: Bool) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    var pile: [FolderSpot], open: [FolderSpot]
    switch icons.count {
    case 0, 1:      // 只在往里拖 App 时出现，画个框表示可以放进去
        ctx.addPath(CGPath(roundedRect: CGRect(x: 25, y: 25, width: 206, height: 206), cornerWidth: 47, cornerHeight: 47, transform: nil))
        ctx.setFillColor(CGColor(gray: dark ? 1 : 0, alpha: dark ? 0.16 : 0.07))
        ctx.fillPath()
        pile = [(128, 128, 110, 0)]
        open = pile
    case 2:         // 两个并排就看得清，不用摞
        pile = [(76, 122, 110, 11), (178, 132, 110, -11)]
        if let slots { pile = slots.map { pile[$0] } }      // 本来就并排，左右不要对调
        open = folderSpots(2)
    case 3:
        pile = [(124, 104, 134, -4), (82, 138, 112, 17), (176, 134, 110, -13)]
        open = folderSpots(3)
    default:
        pile = icons.count == 4 ? [(124, 104, 134, -4), (82, 138, 112, 17), (176, 134, 110, -13), (132, 170, 100, 6)]
            : [(124, 106, 122, -5), (86, 126, 110, 21), (172, 120, 108, -9), (80, 160, 96, -13), (180, 156, 96, -30)]
        open = [(184, 172, 94, -10), (176, 80, 94, -4), (72, 172, 94, 10), (80, 80, 94, 4), (128, 128, 80, 0)]
    }
    if let slots { open = slots.map { folderSpots(slots.count)[$0] } }      // 和点击时判断的位置一致
    var marks: [(text: String, x: CGFloat, y: CGFloat)] = []
    for i in pile.indices.reversed() where i < icons.count {
        // 每个 App 有自己的歪法，看着随意，但同一个 App 不会每次都变
        let hash = icons[i].id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let loose: CGFloat = icons.count == 1 ? 0 : icons.count > 4 ? 1 - 0.6 * spread : 0.6 - 0.2 * spread
        func jitter(_ shift: UInt64) -> CGFloat { (CGFloat((hash >> shift) % 201) / 100 - 1) * loose }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * spread }
        let a = pile[i], b = open[i]
        ctx.saveGState()
        if i == 4 { ctx.setAlpha(1 - spread) }      // 散开后只显示四个，第五个淡出
        ctx.translateBy(x: mix(a.x, b.x) + jitter(24) * 8, y: mix(a.y, b.y) + jitter(40) * 8)
        ctx.rotate(by: (mix(a.angle, b.angle) + jitter(8) * 13) * .pi / 180)
        let s = mix(a.size, b.size) * 320 / 206     // 图标自带留白，外面还有一圈阴影
        ctx.draw(icons[i].image, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
        ctx.restoreGState()
        if spread > 0, i < 4, let text = icons[i].badge {
            let half = mix(a.size, b.size) / 2 - 14
            var x = mix(a.x, b.x) + jitter(24) * 8 + half
            if b.x < 128 { x = min(x, x + 20 - BadgeView.width(text, height: 58) / 2) }      // 左边的数字往里收，别盖到右边的图标
            marks.append((text, x, mix(a.y, b.y) + jitter(40) * 8 + half))
        }
    }
    // 角标最后画，不歪，也不会被别的图标盖住
    if !marks.isEmpty {
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        defer { NSGraphicsContext.current = previous }
        ctx.setAlpha(spread)
        for mark in marks {
            let h: CGFloat = 58, w = BadgeView.width(mark.text, height: h)
            BadgeView.draw(mark.text, in: NSRect(x: min(mark.x - w / 2, 255 - w), y: min(mark.y - h / 2, 255 - h), width: w, height: h))
        }
    }
    return ctx.makeImage()
}

/// 有新版本时显示的图标
let updateIcon = symbolIcon("arrow.down.circle.fill", .systemBlue)
/// 很久没用的 App 右下角的月亮
let moonIcon = symbolIcon("moon.circle.fill", .systemIndigo)

private func symbolIcon(_ name: String, _ color: NSColor) -> CGImage? {
    let config = NSImage.SymbolConfiguration(pointSize: 100, weight: .medium)
        .applying(.init(paletteColors: [.white, color]))
    let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    let image = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
        symbol?.draw(in: rect.insetBy(dx: 34, dy: 34))
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
}

private var drawnIcons: [String: CGImage] = [:]
private func drawnIcon(_ key: String, dark: Bool, symbol: String, size: CGFloat, color: NSColor, _ background: @escaping (NSRect) -> Void) -> CGImage? {
    let id = key + (dark ? "-dark" : "")
    if let image = drawnIcons[id] { return image }
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [color]))
    let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    let image = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
        background(rect)
        if let mark { mark.draw(in: NSRect(x: (256 - mark.size.width) / 2, y: (256 - mark.size.height) / 2, width: mark.size.width, height: mark.size.height)) }
        return true
    }.cgImage(forProposedRect: nil, context: nil, hints: nil)
    drawnIcons[id] = image
    return image
}

/// 扇形最上面“在访达中打开”的圆形箭头
func finderArrow(dark: Bool) -> CGImage? {
    drawnIcon("arrow", dark: dark, symbol: "arrowshape.turn.up.right.fill", size: 118, color: NSColor(white: dark ? 0.85 : 0.42, alpha: 1)) { rect in
        let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3))
        NSColor(white: dark ? 0.25 : 0.94, alpha: 1).setFill(); circle.fill()
        NSColor(white: dark ? 0.5 : 0.7, alpha: 1).setStroke(); circle.lineWidth = 3; circle.stroke()
    }
}

/// 文件夹展开时，Dock 上的图标变成收起的箭头
func closeStackIcon(dark: Bool) -> CGImage? {
    drawnIcon("close", dark: dark, symbol: "chevron.down", size: 84, color: dark ? .white : .black) { rect in
        NSColor(white: dark ? 1 : 0, alpha: 0.16).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: 25, dy: 25), xRadius: 47, yRadius: 47).fill()
    }
}
