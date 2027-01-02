import AppKit

enum Cell: Hashable { case app(String), folder(String), place(String), separator, gap, cleanup, update }

final class Tile {
    let view: IconView
    let dot = ShapeView(alpha: 0.75)
    var x: CGFloat = 0          // 当前显示的中心
    var dx: CGFloat = 0         // 换位动画的剩余位移
    var grow: CGFloat = 0       // 出现动画
    var highlight: CGFloat = 0
    var bounceStart: CFTimeInterval?
    init(_ label: String) { view = IconView(label: label) }
}

final class RootView: NSView {
    weak var dock: Dock?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func mouseDown(with event: NSEvent) { dock?.mouseDown(event.locationInWindow, event) }
    override func mouseDragged(with event: NSEvent) { dock?.mouseDragged(event.locationInWindow) }
    override func mouseUp(with event: NSEvent) { dock?.mouseUp(event.locationInWindow) }
    override func rightMouseDown(with event: NSEvent) { dock?.showMenu(event) }
    override func viewDidChangeEffectiveAppearance() { dock?.appearanceChanged() }
}

/// 整个 Dock 画在屏幕底部一个透明窗口里，每帧按鼠标位置重新排布。静止时停止刷新。
final class Dock: NSObject {
    enum Target: Equatable { case bar(Int), folder(String), none }
    struct Drag { let cell: Cell; let fromFolder: String?; let view: IconView; var target: Target }

    let store: Store
    let panel: NSPanel
    let root = RootView()
    var menuProvider: ((Cell?, String?) -> NSMenu)?      // (点中的格子, 所在的折叠区)
    var updateTitle: String? { didSet { if updateTitle != oldValue { wake() } } }   // 有新版本时显示在最右边
    var onUpdate: (() -> Void)?
    var onCleanup: (() -> Void)?                         // 点了折叠区里的“清理”
    var keepShown = false { didSet { wake() } }          // 设置窗口打开时保持显示
    var mouse: () -> NSPoint = { NSEvent.mouseLocation } // 测试时可替换
    var buttonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    private var lastButtonDown = CACurrentMediaTime()

    private let hint = RevealHint()
    private var hintUntil: CFTimeInterval = 0
    private let bar = makeGlass(radius: 21)
    private let separator = ShapeView(alpha: 0.22)
    private let bubble = Bubble()
    private(set) var tiles: [Cell: Tile] = [:]
    private var cells: [Cell] = []
    private var centers: [Cell: CGFloat] = [:]           // 不含动画位移的目标中心
    private(set) var barRect = NSRect.zero
    private var leftDX: CGFloat = 0, rightDX: CGFloat = 0

    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private(set) var shown: CGFloat = 1                  // 1 完全显示，0 完全滑出屏幕
    private var wantShown = true
    private var lastInside = CACurrentMediaTime()
    private(set) var amp: CGFloat = 0                    // 鱼眼强度
    private var magnetX: CGFloat = 0
    private var menuOpen = false
    private var press: (cell: Cell, folder: String?, start: NSPoint)?
    private var folderAtPress: String?                   // 按下鼠标时展开着的折叠区
    private(set) var drag: Drag?
    private var droppedAt: (Cell, CGFloat)?

    private(set) var openFolder: String?
    private(set) var popup: NSView?
    private let popupGlass = PanelBackground(radius: 24)
    private var popupOrigin: CGFloat = 0                 // 折叠区图标的位置，面板从这里展开
    private var popupIDs: [String] = []
    private var popupCleanup: PillButton?                // 里面有很久没用的 App 时出现
    private var popupCleanupCount = 0
    private var popupTiles: [(id: String, view: IconView, label: NSTextField)] = []
    private var popupAlpha: CGFloat = 0
    private var folderImages: [String: (key: String, image: CGImage?)] = [:]

    init(store: Store) {
        self.store = store
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "MiniDock"
        panel.level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        root.dock = self
        root.wantsLayer = true
        panel.contentView = root
        hint.isHidden = true
        [hint, popupGlass, bar, separator, bubble].forEach(root.addSubview)
        popupGlass.isHidden = true
        bubble.isHidden = true
        store.onChange = { [weak self] in self?.storeChanged() }
        screenChanged()

        // 全局鼠标事件只负责唤醒刷新；不需要辅助功能权限
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.mouseMoved() }
        NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] in self?.mouseMoved(); return $0 }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.closeFolder() }
    }

    // MARK: 刷新循环

    func screenChanged() {
        guard let screen = NSScreen.screens.first else { return }
        let f = screen.frame
        panel.setFrame(NSRect(x: f.minX, y: f.minY, width: f.width, height: min(720, f.height * 0.75)), display: true)
        link?.invalidate()
        link = screen.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
        applyConfig()
        panel.orderFrontRegardless()
        wake()
    }

    private func applyConfig() {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if store.config.autoHide { behavior.insert(.fullScreenAuxiliary) }   // 与原生一致：自动隐藏时全屏里也能唤出
        if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
    }

    private func storeChanged() {
        applyConfig()
        if let id = openFolder, store.folder(id) == nil { closeFolder() }
        wake()
    }

    func appearanceChanged() { folderImages.removeAll(); wake() }

    func wake() {
        guard let link, link.isPaused || lastTick == 0 else { return }
        lastTick = CACurrentMediaTime()
        link.isPaused = false
    }

    private func mouseMoved() {
        guard link?.isPaused == true else { return }
        let p = localMouse()
        if p.y <= 2 || (shown > 0 && hotArea.contains(p)) { wake() }
    }

    private func localMouse() -> NSPoint {
        let p = mouse()
        return NSPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY)
    }

    private var hotArea: NSRect { NSRect(x: barRect.minX, y: 0, width: barRect.width, height: barRect.maxY + 4) }

    private func isInside(_ p: NSPoint) -> Bool {
        guard shown > 0.2 else { return false }
        return hotArea.contains(p) || (amp > 0.05 && tiles.values.contains { $0.view.frame.contains(p) })
    }

    @objc private func step() {
        let now = CACurrentMediaTime()
        let dt = min(CGFloat(now - lastTick), 0.05)
        lastTick = now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let busy = tick(dt, now)
        CATransaction.commit()
        if !busy { link?.isPaused = true }
    }

    /// 向目标平滑靠近，返回是否还在动
    private func approach(_ v: inout CGFloat, _ target: CGFloat, _ dt: CGFloat, rate: CGFloat, eps: CGFloat = 0.004) -> Bool {
        if abs(v - target) <= eps { v = target; return false }
        v += (target - v) * (1 - exp(-rate * dt))
        return true
    }

    /// 唤出范围的一半宽度；至少比 Dock 宽一点
    private var revealReach: CGFloat { max(root.bounds.width * store.config.revealWidth / 2, barRect.width / 2 + 30) }

    /// 在设置里调整唤出范围时，在屏幕底边标出来，松手后淡出
    func previewReveal() {
        hintUntil = CACurrentMediaTime() + 1.2
        wake()
    }

    private func layoutHint(_ dt: CGFloat, _ now: CFTimeInterval) -> Bool {
        if now < hintUntil, buttonDown() { hintUntil = now + 1.2 }
        let on = now < hintUntil
        if !on && hint.isHidden { return false }
        var alpha = hint.isHidden ? 0 : hint.alphaValue
        let busy = approach(&alpha, on ? 1 : 0, dt, rate: on ? 20 : 8, eps: 0.02)
        hint.isHidden = !on && !busy
        hint.alphaValue = alpha
        let x = min(revealReach, root.bounds.width / 2)
        hint.frame = NSRect(x: root.bounds.midX - x, y: 0, width: x * 2, height: barRect.height + 40)
        return on || busy
    }

    private func tick(_ dt: CGFloat, _ now: CFTimeInterval) -> Bool {
        let c = store.config
        let p = localMouse()
        // 松开鼠标的事件偶尔收不到，不处理的话 Dock 会一直停在按住的状态
        if buttonDown() || press == nil { lastButtonDown = now }
        else if now - lastButtonDown > 0.3 { cancelPress() }
        let inside = isInside(p)
        // 把面板和 Dock 之间的空隙也算进来，否则移过去时点击会落到后面的窗口上
        let inPopup = popup.map { $0.frame.union(NSRect(x: $0.frame.minX, y: barRect.maxY, width: $0.frame.width, height: 1)).contains(p) } ?? false
        let held = inside || press != nil || drag != nil || menuOpen || openFolder != nil || keepShown

        // 自动隐藏：碰到屏幕底边中间的唤出范围就滑出，离开片刻后滑回。
        // 从远处唤出后，鼠标还在底部这一条里时多等一会儿，留出移到 Dock 上的时间
        let grace = p.y >= -1 && p.y <= barRect.maxY + 30 && root.bounds.minX...root.bounds.maxX ~= p.x ? 1.2 : 0.25
        if held || !c.autoHide { lastInside = now; wantShown = true }
        else if p.y <= 1.5, p.y >= -1, NSEvent.pressedMouseButtons == 0, abs(p.x - root.bounds.midX) <= revealReach {
            lastInside = now; wantShown = true
        } else if now - lastInside > grace { wantShown = false }
        var busy = c.autoHide && wantShown && !held
        let goal: CGFloat = wantShown ? 1 : 0
        if shown != goal {
            let d = dt / 0.24
            shown = goal > shown ? min(goal, shown + d) : max(goal, shown - d)
            busy = true
        }

        // 鱼眼
        let magnifying = inside && c.magnify && drag == nil && !menuOpen && openFolder == nil
        if magnifying { magnetX = p.x }
        busy = approach(&amp, magnifying ? 1 : 0, dt, rate: 16) || busy

        updateDrag(p)
        busy = layoutBar(dt, now) || busy
        busy = layoutPopup(dt) || busy
        busy = layoutHint(dt, now) || busy
        layoutBubble(p, inside: inside)

        let interactive = inside || inPopup || press != nil || drag != nil
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
        return busy || interactive
    }

    // MARK: 排布

    private func currentCells() -> [Cell] {
        var apps = store.visibleApps.map { Cell.app($0) }
        var draggingApp = false
        if let drag {
            apps.removeAll { $0 == drag.cell }
            if case .app = drag.cell {
                draggingApp = true
                if case .bar(let i) = drag.target { apps.insert(.gap, at: min(i, apps.count)) }
            }
        }
        // 拖动 App 时，空折叠区也临时露出来接收
        var folders = store.config.folders.filter { draggingApp || !store.contents($0).isEmpty }.map { Cell.folder($0.id) }
        if let drag, case .folder = drag.cell {
            folders.removeAll { $0 == drag.cell }
            if case .bar(let i) = drag.target { folders.insert(.gap, at: min(i, folders.count)) }
        }
        folders += store.config.places.map { .place($0) }
        if updateTitle != nil { folders.append(.update) }
        return apps + (folders.isEmpty ? [] : [.separator]) + folders
    }

    private func layoutBar(_ dt: CGFloat, _ now: CFTimeInterval) -> Bool {
        let list = currentCells()
        let changed = list != cells
        let first = cells.isEmpty
        cells = list
        let gap: CGFloat = 4, sepW: CGFloat = 13, pad: CGFloat = 7
        let screenW = root.bounds.width
        let icons = CGFloat(list.filter { $0 != .separator }.count)
        let size = min(CGFloat(store.config.iconSize), max(16, (screenW - 80) / max(icons, 1) - gap))
        let slot = size + gap

        let rest = list.map { $0 == .separator ? sepW : slot }
        let total = rest.reduce(0, +)
        let left = screenW / 2 - total / 2

        // 按静止位置算放大倍数，再以鼠标所在点为锚展开，所以鼠标下的图标不会跑开
        let mx = min(max(magnetX, left), left + total)
        let reach = slot * 3
        var scales: [CGFloat] = [], acc = left
        for (i, w) in rest.enumerated() {
            let d = abs(mx - (acc + w / 2))
            let f = list[i] == .separator || d >= reach ? 0 : pow(cos(d / reach * .pi / 2), 2)
            scales.append(1 + (CGFloat(store.config.magnification) - 1) * f * amp)
            acc += w
        }
        let widths = rest.indices.map { list[$0] == .separator ? sepW : size * scales[$0] + gap }
        var before: CGFloat = 0, restAcc = left
        for i in rest.indices {
            if mx > restAcc + rest[i] { before += widths[i] } else { before += widths[i] * (mx - restAcc) / rest[i]; break }
            restAcc += rest[i]
        }
        let start = mx - before
        let width = widths.reduce(0, +)

        let barH = size + 13, margin: CGFloat = 5
        let eased = shown * shown * (3 - 2 * shown)
        let base = margin - (1 - eased) * (barH + margin + 6)

        // 顺序变化时，记住旧位置再滑到新位置
        if changed && !first {
            leftDX = barRect.minX - (start - pad)
            rightDX = barRect.maxX - (start + width + pad)
        }
        var busy = approach(&leftDX, 0, dt, rate: 15, eps: 0.2)
        busy = approach(&rightDX, 0, dt, rate: 15, eps: 0.2) || busy
        barRect = NSRect(x: start - pad + leftDX, y: base, width: width + pad * 2 + rightDX - leftDX, height: barH)
        bar.frame = barRect

        centers.removeAll()
        separator.isHidden = true
        var x = start
        for (i, cell) in list.enumerated() {
            let center = x + widths[i] / 2
            x += widths[i]
            centers[cell] = center
            if cell == .gap { continue }
            if cell == .separator {
                separator.isHidden = false
                separator.frame = NSRect(x: center - 0.5, y: base + barH * 0.2, width: 1, height: barH * 0.6)
                continue
            }
            let isNew = tiles[cell] == nil
            let tile = tiles[cell] ?? addTile(cell)
            if isNew {
                if first { tile.grow = 1 }
                if let (c, from) = droppedAt, c == cell { tile.grow = 1; tile.dx = from - center }
            } else if changed && !first { tile.dx = tile.x - center }
            busy = approach(&tile.dx, 0, dt, rate: 15, eps: 0.2) || busy
            busy = approach(&tile.grow, 1, dt, rate: 14) || busy
            busy = approach(&tile.highlight, isTarget(cell) ? 1 : 0, dt, rate: 18) || busy
            tile.x = center + tile.dx

            var lift: CGFloat = 0
            var isRunning = false
            if case .app(let id) = cell {
                isRunning = store.running[id] != nil
                tile.view.image = store.icon(id)
                tile.view.badge = store.badges[id]
                tile.view.moon = store.idle.contains(id)
                if let t0 = tile.bounceStart {
                    let t = now - t0
                    let ending = t.truncatingRemainder(dividingBy: 0.7) < 0.03
                    if (isRunning && t > 0.7 && ending) || t > 12 { tile.bounceStart = nil }
                    else { lift = abs(sin(CGFloat(t) / 0.7 * .pi)) * size * 0.5; busy = true }
                }
            } else if case .folder(let id) = cell {
                tile.view.image = image(forFolder: id)
                tile.view.badge = store.folder(id).flatMap(store.badge)
                tile.view.moon = hasIdle(id)
            } else if case .place(let path) = cell { tile.view.image = store.placeIcon(path)
            } else if cell == .update { tile.view.image = updateIcon }

            let s = size * scales[i] * tile.grow * (1 + 0.16 * tile.highlight)
            tile.view.frame = NSRect(x: tile.x - s / 2, y: base + 8 + lift, width: s, height: s)
            tile.view.alphaValue = press?.cell == cell && press?.folder == nil ? 0.6 : 1
            tile.dot.isHidden = !isRunning
            tile.dot.frame = NSRect(x: tile.x - 2, y: base + 3, width: 4, height: 4)
        }
        if changed {
            droppedAt = nil
            for (cell, tile) in tiles where !list.contains(cell) {
                tile.view.removeFromSuperview()
                tile.dot.removeFromSuperview()
                tiles[cell] = nil
            }
        }
        return busy
    }

    private func isTarget(_ cell: Cell) -> Bool {
        guard case .folder(let id) = cell, let drag, case .app = drag.cell else { return false }
        return drag.target == .folder(id)
    }

    private func name(_ cell: Cell) -> String {
        switch cell {
        case .app(let id): return store.info(id)?.name ?? id
        case .folder(let id): return store.folder(id)?.title ?? ""
        case .place(let path): return FileManager.default.displayName(atPath: path)
        case .update: return updateTitle ?? ""
        default: return ""
        }
    }

    private func hasIdle(_ folder: String) -> Bool {
        guard !store.idle.isEmpty, let f = store.folder(folder) else { return false }
        return store.contents(f).contains(where: store.idle.contains)
    }

    /// 气泡里的文字；很久没用的 App 带上天数
    private func hoverText(_ cell: Cell) -> String {
        guard case .app(let id) = cell, store.idle.contains(id) else { return name(cell) }
        return name(cell) + " · " + store.unusedText(id)
    }

    private func addTile(_ cell: Cell) -> Tile {
        let tile = Tile(name(cell))
        tile.view.onPress = { [weak self] in self?.click(cell) }
        root.addSubview(tile.dot, positioned: .below, relativeTo: bubble)
        root.addSubview(tile.view, positioned: .below, relativeTo: bubble)
        tiles[cell] = tile
        return tile
    }

    private func image(forFolder id: String) -> CGImage? {
        guard let folder = store.folder(id) else { return nil }
        let apps = store.thumbnail(folder).compactMap { app in store.icon(app.id).map { (id: app.id, icon: $0, badged: app.badged) } }
        let key = apps.map { $0.id + ($0.badged ? "*" : "") }.joined(separator: ",")
        if let cached = folderImages[id], cached.key == key { return cached.image }
        let dark = root.effectiveAppearance.isDark
        let image = folderImage(icons: apps.map { ($0.icon, $0.badged) }, dark: dark)
        folderImages[id] = (key, image)
        return image
    }

    private func layoutBubble(_ p: NSPoint, inside: Bool) {
        let w = root.bounds.width
        if let drag {
            if drag.target == .none, drag.fromFolder == nil, case .app(let id) = drag.cell, id != Store.finder {
                bubble.show(L("Remove", "移除"), x: p.x, y: p.y + 36, maxX: w)
            } else if case .folder(let id) = drag.target {
                if id != openFolder, let tile = tiles[.folder(id)] {
                    bubble.show(L("Add to “\(name(.folder(id)))”", "放入“\(name(.folder(id)))”"), x: tile.x, y: tile.view.frame.maxY + 10, maxX: w)
                } else { bubble.isHidden = true }
            } else { bubble.isHidden = true }
        } else if inside, openFolder == nil, !menuOpen, shown == 1, let cell = barCell(p), let tile = tiles[cell] {
            bubble.show(hoverText(cell), x: tile.x, y: tile.view.frame.maxY + 8, maxX: w)
        } else { bubble.isHidden = true }
    }

    // MARK: 折叠区弹窗

    func toggleFolder(_ id: String) {
        if openFolder == id { closeFolder(); return }
        openFolder = id
        popup?.removeFromSuperview()
        popup = nil
        wake()
    }

    func closeFolder() {
        guard openFolder != nil, drag == nil else { return }
        openFolder = nil
        wake()
    }

    private func layoutPopup(_ dt: CGFloat) -> Bool {
        guard let id = openFolder, let folder = store.folder(id) else {
            guard let popup else { return false }
            let busy = approach(&popupAlpha, 0, dt, rate: 24, eps: 0.02)
            placePopup()
            if !busy { popup.removeFromSuperview(); self.popup = nil; popupGlass.isHidden = true }
            return busy
        }
        let ids = store.contents(folder)
        if ids.isEmpty && drag == nil { openFolder = nil; return true }
        let cleanup = hasIdle(id) ? store.idle.count : 0
        if popup == nil || ids != popupIDs || cleanup != popupCleanupCount { buildPopup(folder, ids, cleanup) }
        let busy = approach(&popupAlpha, 1, dt, rate: 22, eps: 0.01)
        placePopup()
        for t in popupTiles {
            t.view.badge = store.badges[t.id]
            t.view.moon = store.idle.contains(t.id)
            t.view.alphaValue = drag?.cell == .app(t.id) ? 0.25 : (press?.cell == .app(t.id) && press?.folder == id ? 0.6 : 1)
        }
        popupCleanup?.alphaValue = press?.cell == .cleanup ? 0.6 : 1
        return busy
    }

    private func buildPopup(_ folder: Folder, _ ids: [String], _ cleanup: Int) {
        if popup == nil { popupAlpha = 0 }
        popup?.removeFromSuperview()
        popupIDs = ids
        popupTiles = []
        popupCleanupCount = cleanup
        popupCleanup = cleanup > 0 ? PillButton(L("Clean Up \(cleanup)", "清理 \(cleanup) 个")) : nil
        popupCleanup?.onPress = { [weak self] in self?.click(.cleanup) }
        let cw: CGFloat = 88, ch: CGFloat = 86, pad: CGFloat = 12, titleH: CGFloat = 26, icon: CGFloat = 56
        let title = GlassLabel(folder.title, font: .systemFont(ofSize: 13, weight: .semibold))
        title.sizeToFit()
        let cols = min(max(ids.count, 1), 5), rows = max((ids.count + cols - 1) / cols, 1)
        // 标题居中、按钮靠右，两边都留出按钮的宽度，免得叠在一起
        let side = popupCleanup.map { $0.frame.width + 10 } ?? 6
        let w = max(CGFloat(cols) * cw, title.frame.width + side * 2) + pad * 2
        let h = CGFloat(rows) * ch + pad * 2 + titleH
        let center = centers[.folder(folder.id)] ?? root.bounds.midX
        let view = NSView(frame: NSRect(x: min(max(center - w / 2, 8), root.bounds.width - w - 8), y: 5 + barRect.height + 10, width: w, height: h))
        title.setFrameOrigin(NSPoint(x: (w - title.frame.width) / 2, y: h - pad - 18))
        view.addSubview(title)
        if let button = popupCleanup {
            button.setFrameOrigin(NSPoint(x: w - pad - button.frame.width, y: title.frame.midY - button.frame.height / 2))
            view.addSubview(button)
        }
        let inset = (w - CGFloat(cols) * cw) / 2
        for (i, id) in ids.enumerated() {
            let x = inset + CGFloat(i % cols) * cw, y = h - pad - titleH - CGFloat(i / cols + 1) * ch
            let tile = IconView(label: name(.app(id)))
            tile.image = store.icon(id)
            tile.frame = NSRect(x: x + (cw - icon) / 2, y: y + 24, width: icon, height: icon)
            tile.onPress = { [weak self] in self?.click(.app(id)) }
            let label = GlassLabel(name(.app(id)), font: .systemFont(ofSize: 11))
            label.alignment = .center
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: x + 2, y: y + 6, width: cw - 4, height: 16)
            view.addSubview(tile)
            view.addSubview(label)
            popupTiles.append((id, tile, label))
        }
        root.addSubview(view, positioned: .below, relativeTo: bubble)
        popup = view
        popupOrigin = center
        placePopup()
    }

    /// 玻璃从折叠区图标处展开，内容随后淡入
    private func placePopup() {
        guard let popup else { return }
        let to = popup.frame, t = popupAlpha
        let from = NSRect(x: popupOrigin - 28, y: to.minY, width: 56, height: 48)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        popupGlass.isHidden = false
        popupGlass.frame = NSRect(x: mix(from.minX, to.minX), y: to.minY, width: mix(from.width, to.width), height: mix(from.height, to.height))
        popup.alphaValue = max(0, (t - 0.85) / 0.15)
    }

    // MARK: 命中

    private func barCell(_ p: NSPoint) -> Cell? {
        tiles.first { p.x >= $0.value.view.frame.minX - 2 && p.x < $0.value.view.frame.maxX + 2 && p.y <= max(barRect.maxY, $0.value.view.frame.maxY) }?.key
    }

    private func hit(_ p: NSPoint) -> (Cell, String?)? {
        if let popup, let id = openFolder, popup.frame.contains(p) {
            let q = NSPoint(x: p.x - popup.frame.minX, y: p.y - popup.frame.minY)
            if let button = popupCleanup, button.frame.insetBy(dx: -4, dy: -4).contains(q) { return (.cleanup, id) }
            return popupTiles.first { $0.view.frame.union($0.label.frame).contains(q) }.map { (.app($0.id), id) }
        }
        return barCell(p).map { ($0, nil) }
    }

    /// 某个 App 在弹窗里的窗口坐标（测试用）
    func popupPoint(_ id: String) -> NSPoint? {
        guard let popup, let t = popupTiles.first(where: { $0.id == id }) else { return nil }
        return NSPoint(x: popup.frame.minX + t.view.frame.midX, y: popup.frame.minY + t.view.frame.midY)
    }

    // MARK: 鼠标

    func mouseDown(_ p: NSPoint, _ event: NSEvent) {
        if event.modifierFlags.contains(.control) { showMenu(event); return }
        folderAtPress = openFolder
        if let (cell, folder) = hit(p) { press = (cell, folder, p) }
        else if popup?.frame.contains(p) != true { closeFolder() }
        wake()
    }

    func mouseDragged(_ p: NSPoint) {
        guard drag == nil, let press, hypot(p.x - press.start.x, p.y - press.start.y) > 5 else { return }
        let view = IconView(label: "")
        switch press.cell {
        case .app(let id): view.image = store.icon(id)
        case .folder(let id): view.image = image(forFolder: id); closeFolder()
        default: return
        }
        root.addSubview(view)
        drag = Drag(cell: press.cell, fromFolder: press.folder, view: view, target: .none)
        updateDrag(p)
        wake()
    }

    func mouseUp(_ p: NSPoint) {
        let pressed = press
        press = nil
        if drag != nil, let pressed, isClick(pressed, p) {
            cancelPress()
            // 拖起折叠区图标时已经把它收起了，别再展开
            if case .folder(let id) = pressed.cell, folderAtPress == id { return wake() }
            click(pressed.cell)
        } else if drag != nil { updateDrag(p); drop(p) }
        else if let pressed, let now = hit(p), now.0 == pressed.cell, now.1 == pressed.folder { click(pressed.cell) }
        wake()
    }

    /// 点击时手稍微一动就会被当成拖动。松手时几乎没离开原处，或仍在折叠区里的同一个图标上，都算点击。
    private func isClick(_ pressed: (cell: Cell, folder: String?, start: NSPoint), _ p: NSPoint) -> Bool {
        if hypot(p.x - pressed.start.x, p.y - pressed.start.y) < 14 { return true }
        guard let folder = pressed.folder, let now = hit(p) else { return false }
        return now.0 == pressed.cell && now.1 == folder
    }

    private func cancelPress() {
        drag?.view.removeFromSuperview()
        drag = nil
        press = nil
    }

    private func click(_ cell: Cell) {
        switch cell {
        case .app(let id):
            if store.running[id] == nil { tiles[cell]?.bounceStart = CACurrentMediaTime() }
            closeFolder()
            store.open(id)
        case .folder(let id): toggleFolder(id)
        case .place(let path): closeFolder(); store.openPlace(path)
        case .cleanup: closeFolder(); onCleanup?()
        case .update: onUpdate?()
        default: break
        }
        wake()
    }

    private func updateDrag(_ p: NSPoint) {
        guard var d = drag else { return }
        let s = CGFloat(store.config.iconSize) * 1.12
        d.view.frame = NSRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
        let nearBar = barRect.insetBy(dx: -40, dy: 0).contains(NSPoint(x: p.x, y: barRect.midY)) && p.y < barRect.maxY + 28
        switch d.cell {
        case .app:
            if let popup, let open = openFolder, popup.frame.contains(p) { d.target = .folder(open) }
            else if !nearBar { d.target = .none }
            else if let sep = centers[.separator], p.x > sep {
                let nearest = centers.compactMap { (c, x) -> (String, CGFloat)? in
                    if case .folder(let id) = c { return (id, abs(x - p.x)) } else { return nil }
                }.min { $0.1 < $1.1 }
                d.target = nearest.map { .folder($0.0) } ?? .none
            } else {
                d.target = .bar(centers.filter { if case .app = $0.key { return $0.key != d.cell && $0.value < p.x } else { return false } }.count)
            }
        case .folder:
            d.target = !nearBar ? .none
                : .bar(centers.filter { if case .folder = $0.key { return $0.key != d.cell && $0.value < p.x } else { return false } }.count)
        default: break
        }
        drag = d
    }

    private func drop(_ p: NSPoint) {
        guard let d = drag else { return }
        d.view.removeFromSuperview()
        droppedAt = (d.cell, p.x)
        drag = nil
        switch (d.cell, d.target) {
        case (.app(let id), .bar(let i)): store.pin(id, at: i)
        case (.app(let id), .folder(let f)): if d.fromFolder != f { store.assign(id, to: f) }
        case (.app(let id), .none): if d.fromFolder == nil, id != Store.finder { store.unassign(id) }
        case (.folder(let id), .bar(let i)):
            let others = store.config.folders.filter { $0.id != id && !store.contents($0).isEmpty }
            store.moveFolder(id, before: i < others.count ? others[i].id : nil)
        default: break
        }
        if d.fromFolder != nil, d.target != .none, d.target != .folder(d.fromFolder!) { closeFolder() }
    }

    func showMenu(_ event: NSEvent) {
        press = nil
        let found = hit(event.locationInWindow)
        guard let menu = menuProvider?(found?.0, found?.1) else { return }
        menuOpen = true
        wake()
        NSMenu.popUpContextMenu(menu, with: event, for: root)
        menuOpen = false
        wake()
    }
}
