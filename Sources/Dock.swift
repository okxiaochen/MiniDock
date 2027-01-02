import AppKit

enum Cell: Hashable { case app(String), folder(String), place(String), file(String), trash, separator, gap, cleanup, openInFinder, update }

final class Tile {
    let view: IconView
    let dot = ShapeView(alpha: 0.75)
    var x: CGFloat = 0          // 当前显示的中心
    var dx: CGFloat = 0         // 换位动画的剩余位移
    var grow: CGFloat = 0       // 出现动画
    var highlight: CGFloat = 0
    var spread: CGFloat = 0     // 折叠区图标散开的程度
    var bounceStart: CFTimeInterval?
    init(_ label: String) { view = IconView(label: label) }
}

final class RootView: NSView, NSDraggingSource {
    weak var dock: Dock?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func mouseDown(with event: NSEvent) { dock?.mouseDown(event.locationInWindow, event) }
    override func mouseDragged(with event: NSEvent) { dock?.mouseDragged(event.locationInWindow, event) }
    override func scrollWheel(with event: NSEvent) { dock?.scroll(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)) }
    override func mouseUp(with event: NSEvent) { dock?.mouseUp(event.locationInWindow) }
    override func rightMouseDown(with event: NSEvent) { dock?.showMenu(event) }
    override func viewDidChangeEffectiveAppearance() { dock?.appearanceChanged() }

    // 把文件拖出去：移动还是拷贝由接收的一方决定
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.copy, .move, .generic, .link, .delete] }
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) { dock?.noteFileDrag() }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { dock?.fileDragEnded() }

    // 接收拖进来的文件
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dock?.fileDragOperation(sender.draggingLocation, Self.urls(sender), sender.draggingSourceOperationMask) ?? []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dock?.fileDragExited() }
    override func draggingEnded(_ sender: NSDraggingInfo) { dock?.fileDragEnded() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dock?.performFileDrop(sender.draggingLocation, Self.urls(sender), sender.draggingSourceOperationMask) ?? false
    }
    private static func urls(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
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
    var onDropFiles: (([URL], String, Bool) -> Void)?    // (文件, 目标文件夹, 是否拷贝)
    var onTrashFiles: (([URL]) -> Void)?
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
    private var popupButton: (view: PillButton, cell: Cell)?     // 标题右边的按钮：“清理”或“在访达中打开”
    private var popupCleanupCount = 0
    private var popupClip: NSView?                       // 网格里能滚动的部分
    private var popupScroll: CGFloat = 0, popupScrollMax: CGFloat = 0
    private struct FanItem { let id: String, row: NSView, icon: IconView, label: Bubble, center: NSPoint, angle: CGFloat }
    private var popupFan: [FanItem] = []                 // 扇形的每一项；center 是图标中心（窗口坐标）
    private var fanPlaced: CGFloat = -1                  // 上次排布时的展开程度
    private static let fanIcon: CGFloat = 56, fanRow: CGFloat = 63, fanGap: CGFloat = 8      // 尺寸照系统 Dock 量的
    private var fileDragging = false                     // 正从别处拖着文件
    private var dragCount = 0                            // 按下鼠标时拖放剪贴板的编号，变了就是开始拖了
    private var fileTarget: (cell: Cell, copy: Bool)?
    private var popupTiles: [(id: String, view: IconView, label: NSView)] = []
    private var popupAlpha: CGFloat = 0
    private var folderImages: [String: (key: String, image: CGImage?)] = [:]
    private var cards: [String: CGImage] = [:]           // 带阴影的 App 图标，拼折叠区图标用
    private var folderFrames: [String: (key: String, frames: [Int: CGImage])] = [:]     // 散开动画的每一步，用到时才画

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
        root.registerForDraggedTypes([.fileURL])
        dragCount = NSPasteboard(name: .drag).changeCount
        store.thumbnails.onReady = { [weak self] in self?.wake() }
        store.onChange = { [weak self] in self?.storeChanged() }
        screenChanged()

        // 全局鼠标事件只负责唤醒刷新；不需要辅助功能权限
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] e in
            if e.type == .leftMouseDragged { self?.noteFileDrag() }
            self?.mouseMoved()
        }
        NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] in self?.mouseMoved(); return $0 }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dragCount = NSPasteboard(name: .drag).changeCount
            self?.closeFolder()
        }
    }

    // MARK: 刷新循环

    func screenChanged() {
        guard let screen = NSScreen.screens.first else { return }
        let f = screen.frame
        panel.setFrame(NSRect(x: f.minX, y: f.minY, width: f.width, height: f.height * 0.9), display: true)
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
        if let id = openFolder, store.folder(id) == nil, store.place(id) == nil { closeFolder() }
        wake()
    }

    func appearanceChanged() { folderImages.removeAll(); folderFrames.removeAll(); cards.removeAll(); store.clearIcons(); wake() }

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
        if fileDragging, !buttonDown() { fileDragEnded() }
        let inside = isInside(p)
        // 把面板和 Dock 之间的空隙也算进来，否则移过去时点击会落到后面的窗口上
        let inPopup = popup.map { $0.frame.union(NSRect(x: $0.frame.minX, y: barRect.maxY, width: $0.frame.width, height: 1)).contains(p) } ?? false
        let held = inside || press != nil || drag != nil || menuOpen || openFolder != nil || keepShown

        // 自动隐藏：碰到屏幕底边中间的唤出范围就滑出，离开片刻后滑回。
        // 从远处唤出后，鼠标还在底部这一条里时多等一会儿，留出移到 Dock 上的时间
        let grace = p.y >= -1 && p.y <= barRect.maxY + 30 && root.bounds.minX...root.bounds.maxX ~= p.x ? 1.2 : 0.25
        if held || !c.autoHide { lastInside = now; wantShown = true }
        else if p.y <= 1.5, p.y >= -1, NSEvent.pressedMouseButtons == 0 || fileDragging, abs(p.x - root.bounds.midX) <= revealReach {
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
        let magnifying = inside && c.magnify && drag == nil && !fileDragging && !menuOpen && openFolder == nil
        if magnifying { magnetX = p.x }
        busy = approach(&amp, magnifying ? 1 : 0, dt, rate: 16) || busy

        updateDrag(p)
        // 鼠标停在折叠区上时图标散开；关掉放大也一样
        let hoverX = inside && drag == nil && !fileDragging && !menuOpen && openFolder == nil ? p.x : nil
        busy = layoutBar(dt, now, hoverX: hoverX) || busy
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
        var places = store.config.places.map { Cell.place($0.path) }
        if let drag, case .place = drag.cell {
            places.removeAll { $0 == drag.cell }
            if case .bar(let i) = drag.target { places.insert(.gap, at: min(i, places.count)) }
        }
        folders += places
        if updateTitle != nil { folders.append(.update) }
        if store.config.showTrash { folders.append(.trash) }
        return apps + (folders.isEmpty ? [] : [.separator]) + folders
    }

    private func layoutBar(_ dt: CGFloat, _ now: CFTimeInterval, hoverX: CGFloat?) -> Bool {
        let list = currentCells()
        let changed = list != cells
        let first = cells.isEmpty
        cells = list
        let gap: CGFloat = 4, sepW: CGFloat = store.config.showDivider ? 13 : 0, pad: CGFloat = 7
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
                separator.isHidden = !store.config.showDivider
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
                let sole = soleApp(id)
                isRunning = sole != nil
                busy = approach(&tile.spread, hoverX.map { abs($0 - center) <= widths[i] / 2 } ?? false ? 1 : 0, dt, rate: 14, eps: 0.02) || busy
                tile.view.image = sole.flatMap(store.icon) ?? image(forFolder: id, spread: tile.spread)
                tile.view.badge = store.folder(id).flatMap(store.badge)
                tile.view.badgeAlpha = sole == nil ? 1 - tile.spread : 1
                tile.view.moon = hasIdle(id)
            } else if case .place(let path) = cell { tile.view.image = openFolder == path ? closeStackIcon(dark: root.effectiveAppearance.isDark) : image(forPlace: path)
            } else if cell == .trash { tile.view.image = Trash.image(store.trashCount, root.effectiveAppearance)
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
        if fileTarget?.cell == cell { return true }
        guard case .folder(let id) = cell, let drag, case .app = drag.cell else { return false }
        return drag.target == .folder(id)
    }

    private func name(_ cell: Cell) -> String {
        switch cell {
        case .app(let id): return store.info(id)?.name ?? id
        case .folder(let id): return store.folder(id)?.title ?? ""
        case .place(let path): return FileManager.default.displayName(atPath: path)
        case .trash: return L("Trash", "废纸篓")
        case .update: return updateTitle ?? ""
        default: return ""
        }
    }

    /// 拖着 App 时要能看出这是折叠区，所以恢复成折叠区的样子
    private func soleApp(_ folder: String) -> String? {
        if let drag, case .app = drag.cell { return nil }
        return store.soleApp(folder)
    }

    /// 折叠区里有两到四个 App 时，散开后能直接点：离鼠标最近的那个
    private func pointedApp(_ folder: String, at p: NSPoint) -> String? {
        guard drag == nil, let f = store.folder(folder), let frame = tiles[.folder(folder)]?.view.frame, frame.width > 0 else { return nil }
        let apps = store.contents(f)
        guard (2...4).contains(apps.count) else { return nil }
        let x = (p.x - frame.minX) / frame.width * 256, y = (p.y - frame.minY) / frame.height * 256
        return zip(apps, folderSpots(apps.count)).min { hypot($0.1.x - x, $0.1.y - y) < hypot($1.1.x - x, $1.1.y - y) }?.0
    }
    func pointedApp(_ folder: String) -> String? { pointedApp(folder, at: localMouse()) }

    private func hasIdle(_ folder: String) -> Bool {
        guard !store.idle.isEmpty, let f = store.folder(folder) else { return false }
        return store.contents(f).contains(where: store.idle.contains)
    }

    /// 气泡里的文字；很久没用的 App 带上天数，废纸篓带上数量
    private func hoverText(_ cell: Cell) -> String {
        if cell == .trash, store.trashCount > 0 { return name(cell) + " · " + L("\(store.trashCount) \(store.trashCount == 1 ? "item" : "items")", "\(store.trashCount) 项") }
        if case .folder(let id) = cell, let app = soleApp(id) { return hoverText(.app(app)) }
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

    private func image(forFolder id: String, spread: CGFloat = 0) -> CGImage? {
        guard let folder = store.folder(id) else { return nil }
        let apps = store.thumbnail(folder).filter { store.icon($0.id) != nil }
        // 能直接点的时候，散开后的位置固定按名称排，不随最近使用变动
        let order = store.contents(folder)
        let slots = (2...4).contains(apps.count) && order.count == apps.count ? apps.compactMap { order.firstIndex(of: $0.id) } : nil
        let key = apps.map { $0.id + "=" + (store.badges[$0.id] ?? "") }.joined(separator: ","), steps: CGFloat = 20
        let step = apps.count < 2 ? 0 : Int((spread * steps).rounded())
        if folderFrames[id]?.key != key { folderFrames[id] = (key, [:]) }
        if let ready = folderFrames[id]?.frames[step] { return ready }
        let image = folderImage(icons: apps.compactMap { app in card(app.id).map { (id: app.id, image: $0, badge: store.badges[app.id]) } }, slots: slots, spread: CGFloat(step) / steps, dark: root.effectiveAppearance.isDark)
        folderFrames[id]?.frames[step] = image
        return image
    }

    private func card(_ id: String) -> CGImage? {
        if let ready = cards[id] { return ready }
        let image = store.icon(id).flatMap { cardImage($0, dark: root.effectiveAppearance.isDark) }
        cards[id] = image
        return image
    }

    private func image(forPlace path: String) -> CGImage? {
        guard let place = store.place(path), !place.asFolder, let files = store.files[path]?.prefix(3), !files.isEmpty else { return store.placeIcon(path) }
        let found = files.map { ($0, store.thumbnails.image($0)) }
        let key = found.map { "\($0.0.path)|\($0.0.modified.timeIntervalSince1970)|\($0.1.ready)" }.joined(separator: ",")
        if let cached = folderImages[path], cached.key == key { return cached.image }
        let image = stackImage(found.compactMap { $0.1.image })
        folderImages[path] = (key, image)
        return image
    }

    private func layoutBubble(_ p: NSPoint, inside: Bool) {
        let w = root.bounds.width
        if let target = fileTarget, let tile = tiles[target.cell] {
            let text = target.cell == .trash ? L("Move to Trash", "移到废纸篓")
                : target.copy ? L("Copy to “\(name(target.cell))”", "拷贝到“\(name(target.cell))”") : L("Move to “\(name(target.cell))”", "移到“\(name(target.cell))”")
            bubble.show(text, x: tile.x, y: tile.view.frame.maxY + 8, maxX: w)
        } else if let drag {
            if drag.target == .none, case .place = drag.cell {
                bubble.show(L("Remove", "移除"), x: p.x, y: p.y + 36, maxX: w)
            } else if drag.target == .none, drag.fromFolder == nil, case .app(let id) = drag.cell, id != Store.finder {
                bubble.show(L("Remove", "移除"), x: p.x, y: p.y + 36, maxX: w)
            } else if case .folder(let id) = drag.target {
                if id != openFolder, let tile = tiles[.folder(id)] {
                    bubble.show(L("Add to “\(name(.folder(id)))”", "放入“\(name(.folder(id)))”"), x: tile.x, y: tile.view.frame.maxY + 10, maxX: w)
                } else { bubble.isHidden = true }
            } else { bubble.isHidden = true }
        } else if inside, openFolder == nil, !menuOpen, shown == 1, let cell = barCell(p), let tile = tiles[cell] {
            var text = hoverText(cell), group: String?
            if case .folder(let id) = cell, let app = pointedApp(id, at: p) { group = text; text = hoverText(.app(app)) }
            bubble.show(text, in: group, x: tile.x, y: tile.view.frame.maxY + 8, maxX: w)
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
        if let path = openFolder, let place = store.place(path) { return layoutPlace(place, dt) }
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
        popupButton.map { $0.view.alphaValue = press?.cell == $0.cell ? 0.6 : 1 }
        return busy
    }

    private func buildPopup(_ folder: Folder, _ ids: [String], _ cleanup: Int) {
        if popup == nil { popupAlpha = 0 }
        popup?.removeFromSuperview()
        resetPopup(ids)
        popupCleanupCount = cleanup
        if cleanup > 0 { setPopupButton(L("Clean Up \(cleanup)", "清理 \(cleanup) 个"), .cleanup) }
        let cw: CGFloat = 88, ch: CGFloat = 86, pad: CGFloat = 12, titleH: CGFloat = 26, icon: CGFloat = 56
        let title = GlassLabel(folder.title, font: .systemFont(ofSize: 13, weight: .semibold))
        title.sizeToFit()
        let cols = min(max(ids.count, 1), 5), rows = max((ids.count + cols - 1) / cols, 1)
        // 标题居中、按钮靠右，两边都留出按钮的宽度，免得叠在一起
        let side = popupButton.map { $0.view.frame.width + 10 } ?? 6
        let w = max(CGFloat(cols) * cw, title.frame.width + side * 2) + pad * 2
        let h = CGFloat(rows) * ch + pad * 2 + titleH
        let center = centers[.folder(folder.id)] ?? root.bounds.midX
        let view = NSView(frame: NSRect(x: min(max(center - w / 2, 8), root.bounds.width - w - 8), y: 5 + barRect.height + 10, width: w, height: h))
        title.setFrameOrigin(NSPoint(x: (w - title.frame.width) / 2, y: h - pad - 18))
        view.addSubview(title)
        if let button = popupButton?.view {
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

    private func resetPopup(_ ids: [String]) {
        popupIDs = ids
        popupTiles = []
        popupButton = nil
        popupClip = nil
        popupFan = []
        fanPlaced = -1
        popupScroll = 0
        popupScrollMax = 0
    }

    private func setPopupButton(_ title: String, _ cell: Cell) {
        let button = PillButton(title)
        button.onPress = { [weak self] in self?.click(cell) }
        popupButton = (button, cell)
    }

    // MARK: 访达文件夹的弹出内容

    private func showPlace(_ path: String) {
        guard let place = store.place(path) else { return }
        // 先读最新的内容；没有权限或是空的，就直接在访达里打开
        store.loadPlace(place) { [weak self] items in
            guard let self else { return }
            guard let items, !items.isEmpty else { return self.store.openPlace(path) }
            if place.view == .list { self.showList(place, items) } else { self.toggleFolder(path) }
        }
    }

    private func layoutPlace(_ place: Place, _ dt: CGFloat) -> Bool {
        let files = store.files[place.path] ?? []
        if files.isEmpty { openFolder = nil; return true }
        let fan = place.view == .fan || (place.view == .automatic && files.count <= 9)
        let shownFiles = Array(files.prefix(fan ? 12 : 200))
        let ids = shownFiles.map(\.path)
        if popup == nil || ids != popupIDs || fan == popupFan.isEmpty {
            let scroll = popupScroll
            if fan { buildFan(place, shownFiles, total: files.count) } else { buildGrid(place, shownFiles) }
            popupScroll = min(scroll, popupScrollMax)
        }
        let busy = approach(&popupAlpha, 1, dt, rate: fan ? 15 : 22, eps: 0.01)
        placePopup()
        let byPath = Dictionary(shownFiles.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        for t in popupTiles {
            if let file = byPath[t.id] {
                // 网格里只给看得见的生成预览
                if let clip = popupClip, let content = t.view.superview, !content.convert(t.view.frame, to: clip).intersects(clip.bounds) { continue }
                t.view.image = store.thumbnails.image(file).image
            }
            let cell: Cell = t.id.isEmpty ? .openInFinder : .file(t.id)
            if popupFan.isEmpty || popupAlpha == 1 { t.view.alphaValue = press?.cell == cell ? 0.6 : 1 }
        }
        popupButton.map { $0.view.alphaValue = press?.cell == $0.cell ? 0.6 : 1 }
        return busy
    }

    private func buildGrid(_ place: Place, _ files: [FileItem]) {
        if popup == nil { popupAlpha = 0 }
        popup?.removeFromSuperview()
        resetPopup(files.map(\.path))
        setPopupButton(L("Open in Finder", "在访达中打开"), .openInFinder)
        let cw: CGFloat = 96, ch: CGFloat = 92, pad: CGFloat = 12, titleH: CGFloat = 30, icon: CGFloat = 60
        let title = GlassLabel(place.title, font: .systemFont(ofSize: 13, weight: .semibold))
        title.sizeToFit()
        let button = popupButton!.view
        let cols = min(files.count, files.count > 20 ? 7 : 5), rows = (files.count + cols - 1) / cols
        let bottom = 5 + barRect.height + 10
        let most = max(1, min(5, floor((root.bounds.height - bottom - pad * 2 - titleH - 8) / ch)))
        // 放不下时多露出半行，看得出还能往下滚
        let visible = CGFloat(rows) <= most ? CGFloat(rows) : most - 0.5
        let w = max(CGFloat(cols) * cw, title.frame.width + (button.frame.width + 10) * 2) + pad * 2
        let h = visible * ch + pad * 2 + titleH
        let center = centers[.place(place.path)] ?? root.bounds.midX
        let view = NSView(frame: NSRect(x: min(max(center - w / 2, 8), root.bounds.width - w - 8), y: bottom, width: w, height: h))
        title.setFrameOrigin(NSPoint(x: (w - title.frame.width) / 2, y: h - pad - 18))
        button.setFrameOrigin(NSPoint(x: w - pad - button.frame.width, y: title.frame.midY - button.frame.height / 2))
        view.addSubview(title)
        view.addSubview(button)
        let clip = NSView(frame: NSRect(x: 0, y: pad, width: w, height: visible * ch))
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        let contentH = CGFloat(rows) * ch
        let content = NSView(frame: NSRect(x: 0, y: clip.frame.height - contentH, width: w, height: contentH))
        let inset = (w - CGFloat(cols) * cw) / 2
        for (i, file) in files.enumerated() {
            let x = inset + CGFloat(i % cols) * cw, y = contentH - CGFloat(i / cols + 1) * ch
            let tile = IconView(label: file.name)
            tile.frame = NSRect(x: x + (cw - icon) / 2, y: y + 26, width: icon, height: icon)
            tile.onPress = { [weak self] in self?.click(.file(file.path)) }
            let label = GlassLabel(file.name, font: .systemFont(ofSize: 11))
            label.alignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.frame = NSRect(x: x + 3, y: y + 6, width: cw - 6, height: 16)
            content.addSubview(tile)
            content.addSubview(label)
            popupTiles.append((file.path, tile, label))
        }
        clip.addSubview(content)
        view.addSubview(clip)
        popupClip = clip
        popupScrollMax = max(0, contentH - clip.frame.height)
        root.addSubview(view, positioned: .below, relativeTo: bubble)
        popup = view
        popupOrigin = center
    }

    /// 像系统 Dock 一样从图标处往上散开，越往上越往右弯
    private func buildFan(_ place: Place, _ files: [FileItem], total: Int) {
        if popup == nil { popupAlpha = 0 }
        popup?.removeFromSuperview()
        let icon = Self.fanIcon, row = Self.fanRow, first = 5 + barRect.height + 54
        let fit = max(1, Int((root.bounds.height - first - 40) / row))
        let items = Array(files.prefix(fit))
        resetPopup(files.map(\.path))
        let center = centers[.place(place.path)] ?? root.bounds.midX
        let more = total - items.count
        let last = more > 0 ? L("\(more.formatted()) More in Finder", "在访达中打开（还有 \(more.formatted()) 项）") : L("Open in Finder", "在访达中打开")
        // 一条抛物线；每一项顺着弧线倾斜。靠近屏幕右边时弯得少一些
        let rows = items.map { ($0.path, $0.name) } + [("", last)]
        let end = CGFloat(rows.count) - 0.2
        let bend = max(0, min(0.75, (root.bounds.width - center - icon / 2 - 12) / (end * end)))
        let dark = root.effectiveAppearance.isDark
        var box = NSRect(x: center - icon / 2, y: 5 + barRect.height, width: icon, height: row)
        let view = NSView()
        for (i, (id, name)) in rows.enumerated() {
            let n = CGFloat(i) + 0.8, c = NSPoint(x: center + bend * n * n, y: first + CGFloat(i) * row), angle = -atan(2 * bend * n / row)
            let label = Bubble(radius: 13)
            label.show(shorten(name), x: 1000, y: 0, maxX: 4000)
            let w = label.frame.width
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: w + Self.fanGap + icon, height: icon))
            holder.wantsLayer = true
            let tile = IconView(label: name)
            if id.isEmpty { tile.image = finderArrow(dark: dark) }
            tile.frame = NSRect(x: w + Self.fanGap, y: 0, width: icon, height: icon)
            tile.castShadow()
            tile.onPress = { [weak self] in self?.click(id.isEmpty ? .openInFinder : .file(id)) }
            label.setFrameOrigin(NSPoint(x: 0, y: (icon - label.frame.height) / 2))
            holder.addSubview(label)
            holder.addSubview(tile)
            view.addSubview(holder)
            popupTiles.append((id, tile, label))
            popupFan.append(FanItem(id: id, row: holder, icon: tile, label: label, center: c, angle: angle))
            let reach = w + Self.fanGap + icon / 2
            box = box.union(NSRect(x: c.x - reach - 8, y: c.y - icon / 2, width: reach + icon / 2 + 20, height: icon + 8 - sin(angle) * reach))
        }
        view.frame = box
        root.addSubview(view, positioned: .below, relativeTo: bubble)
        popup = view
        popupOrigin = center
    }

    private func shorten(_ name: String) -> String { name.count <= 46 ? name : name.prefix(26) + "…" + name.suffix(18) }

    private func showList(_ place: Place, _ items: [FileItem]) {
        let menu = NSMenu()
        FileMenu.fill(menu, items, folder: place.path, sort: place.sort, store: store)
        guard let tile = tiles[.place(place.path)] else { return }
        menuOpen = true
        wake()
        let y = min(tile.view.frame.maxY + 6 + menu.size.height, root.bounds.height)
        menu.popUp(positioning: nil, at: NSPoint(x: tile.x - menu.size.width / 2, y: y), in: root)
        menuOpen = false
        wake()
    }

    func scroll(_ dy: CGFloat) {
        guard popupScrollMax > 0, openFolder != nil else { return }
        popupScroll = min(max(popupScroll - dy, 0), popupScrollMax)
        wake()
    }

    /// 玻璃从折叠区图标处展开，内容随后淡入
    private func placePopup() {
        guard let popup else { return }
        let t = popupAlpha
        if !popupFan.isEmpty {
            popupGlass.isHidden = true
            popup.alphaValue = 1
            guard fanPlaced != t else { return }
            fanPlaced = t
            let from = NSPoint(x: popupOrigin, y: barRect.midY), half = Self.fanIcon / 2
            for item in popupFan {
                let c = NSPoint(x: from.x + (item.center.x - from.x) * t, y: from.y + (item.center.y - from.y) * t), a = item.angle * t
                // 绕图标中心倾斜：先算出整行的中心，再转
                let size = item.row.bounds.size, d = size.width / 2 - half
                let mid = NSPoint(x: c.x - cos(a) * d - popup.frame.minX, y: c.y - sin(a) * d - popup.frame.minY)
                item.row.frameCenterRotation = 0
                item.row.setFrameOrigin(NSPoint(x: mid.x - size.width / 2, y: mid.y - size.height / 2))
                item.row.frameCenterRotation = a * 180 / .pi
                if item.id.isEmpty { item.icon.frameCenterRotation = -a * 180 / .pi }     // 箭头保持水平
                item.icon.alphaValue = min(1, t * 1.6)
                item.label.alphaValue = max(0, (t - 0.7) / 0.3)
            }
            return
        }
        if let clip = popupClip, let content = clip.subviews.first {
            content.setFrameOrigin(NSPoint(x: 0, y: clip.frame.height - content.frame.height + popupScroll))
        }
        let to = popup.frame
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
            if let (button, cell) = popupButton, button.frame.insetBy(dx: -4, dy: -4).contains(q) { return (cell, id) }
            var inner = q
            if let clip = popupClip, let content = clip.subviews.first {
                guard clip.frame.contains(q) else { return nil }
                inner = NSPoint(x: q.x - clip.frame.minX - content.frame.minX, y: q.y - clip.frame.minY - content.frame.minY)
            }
            if !popupFan.isEmpty {
                // 每一行是斜的，把鼠标位置转回去再判断
                return popupFan.first { item in
                    let dx = p.x - item.center.x, dy = p.y - item.center.y, a = -item.angle
                    let x = dx * cos(a) - dy * sin(a), y = dx * sin(a) + dy * cos(a), half = Self.fanIcon / 2
                    return abs(x) <= half ? abs(y) <= Self.fanRow / 2 : x < 0 && x >= -(half + Self.fanGap + item.label.frame.width) && abs(y) <= 16
                }.map { ($0.id.isEmpty ? .openInFinder : .file($0.id), id) }
            }
            let isPlace = store.place(id) != nil
            return popupTiles.first { $0.view.frame.union($0.label.frame).contains(inner) }
                .map { (isPlace ? ($0.id.isEmpty ? .openInFinder : .file($0.id)) : .app($0.id), id) }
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
        dragCount = NSPasteboard(name: .drag).changeCount
        if let (cell, folder) = hit(p) { press = (cell, folder, p) }
        else if popup?.frame.contains(p) != true || !popupFan.isEmpty { closeFolder() }
        wake()
    }

    func mouseDragged(_ p: NSPoint, _ event: NSEvent? = nil) {
        guard drag == nil, let press, hypot(p.x - press.start.x, p.y - press.start.y) > 5 else { return }
        let view = IconView(label: "")
        switch press.cell {
        case .app(let id): view.image = store.icon(id)
        case .folder(let id): view.image = soleApp(id).flatMap(store.icon) ?? image(forFolder: id); closeFolder()
        case .place(let path): view.image = image(forPlace: path); closeFolder()
        case .file(let path):
            if let event { dragOut(path, p, event) }
            return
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
            click(pressed.cell, at: p)
        } else if drag != nil { updateDrag(p); drop(p) }
        else if let pressed, let now = hit(p), now.0 == pressed.cell, now.1 == pressed.folder { click(pressed.cell, at: p) }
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

    private func click(_ cell: Cell, at p: NSPoint? = nil) {
        switch cell {
        case .app(let id):
            if store.running[id] == nil { tiles[cell]?.bounceStart = CACurrentMediaTime() }
            closeFolder()
            store.open(id)
        case .folder(let id):
            if let app = soleApp(id) { closeFolder(); store.open(app) }
            else if let p, let app = pointedApp(id, at: p) {
                // 别的折叠区还展开着时图标没有散开，先收起来，看清了再点
                if openFolder != nil { closeFolder() } else { store.open(app) }
            } else { toggleFolder(id) }
        case .place(let path): if openFolder == path { closeFolder() } else { closeFolder(); showPlace(path) }
        case .file(let path):
            closeFolder()
            if !NSWorkspace.shared.open(URL(fileURLWithPath: path)) { NSSound.beep() }
        case .openInFinder:
            let path = openFolder
            closeFolder()
            if let path { store.openPlace(path) }
        case .trash: closeFolder(); store.openPlace(Trash.path)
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
        case .place:
            d.target = !nearBar ? .none
                : .bar(centers.filter { if case .place = $0.key { return $0.key != d.cell && $0.value < p.x } else { return false } }.count)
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
        case (.place(let path), .bar(let i)): store.movePlace(path, to: i)
        case (.place(let path), .none): store.removePlace(path)
        default: break
        }
        if d.fromFolder != nil, d.target != .none, d.target != .folder(d.fromFolder!) { closeFolder() }
    }

    // MARK: 拖放文件

    private func dragOut(_ path: String, _ p: NSPoint, _ event: NSEvent) {
        press = nil
        let item = NSDraggingItem(pasteboardWriter: NSURL(fileURLWithPath: path))
        let image = popupTiles.first { $0.id == path }?.view.image
        let side: CGFloat = 56, ratio = image.map { CGFloat($0.width) / CGFloat(max($0.height, 1)) } ?? 1
        let size = ratio > 1 ? NSSize(width: side, height: side / ratio) : NSSize(width: side * ratio, height: side)
        item.setDraggingFrame(NSRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height),
                              contents: image.map { NSImage(cgImage: $0, size: size) })
        root.beginDraggingSession(with: [item], event: event, source: root)
        closeFolder()
    }

    /// 拖文件时鼠标一直按着，平时这种情况 Dock 不会弹出，所以要认出来
    func noteFileDrag() {
        let board = NSPasteboard(name: .drag)
        if !fileDragging, board.changeCount != dragCount, board.types?.contains(.fileURL) == true { fileDragging = true }
        if fileDragging { wake() }
    }

    func fileDragEnded() {
        fileDragging = false
        fileTarget = nil
        dragCount = NSPasteboard(name: .drag).changeCount
        wake()
    }
    func fileDragExited() { fileTarget = nil; wake() }

    func fileDragOperation(_ p: NSPoint, _ urls: [URL], _ mask: NSDragOperation) -> NSDragOperation {
        fileDragging = true
        fileTarget = nil
        wake()
        guard !urls.isEmpty, let cell = barCell(p) else { return [] }
        switch cell {
        case .trash:
            guard FileOps.canTrash(urls), let op = [NSDragOperation.delete, .move, .generic].first(where: mask.contains) else { return [] }
            fileTarget = (cell, false)
            return op
        case .place(let path):
            guard let copy = FileOps.copies(mask, urls, to: URL(fileURLWithPath: path)) else { return [] }
            fileTarget = (cell, copy)
            return copy ? .copy : mask.contains(.move) ? .move : .generic
        default: return []
        }
    }

    func performFileDrop(_ p: NSPoint, _ urls: [URL], _ mask: NSDragOperation) -> Bool {
        let accepted = fileDragOperation(p, urls, mask) != []
        let target = fileTarget
        fileDragEnded()
        guard accepted, let target else { return false }
        // 等拖放结束再处理，否则弹出询问时，文件来源的 App 会一直等着
        DispatchQueue.main.async { [self] in
            if case .place(let path) = target.cell { onDropFiles?(urls, path, target.copy) } else { onTrashFiles?(urls) }
        }
        return true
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

/// 列表方式：用菜单显示，子文件夹展开时才读取
final class FileMenu: NSObject, NSMenuDelegate {
    private let path: String, sort: Place.Sort, store: Store
    private static var key = 0
    private init(path: String, sort: Place.Sort, store: Store) { self.path = path; self.sort = sort; self.store = store }

    static func fill(_ menu: NSMenu, _ items: [FileItem], folder: String, sort: Place.Sort, store: Store) {
        menu.removeAllItems()
        for file in items.prefix(300) {
            let item = MenuItem(file.name) { if !NSWorkspace.shared.open(file.url) { NSSound.beep() } }
            let icon = NSWorkspace.shared.icon(forFile: file.path)
            icon.size = NSSize(width: 18, height: 18)
            item.image = icon
            if file.browsable {
                let sub = NSMenu(), delegate = FileMenu(path: file.path, sort: sort, store: store)
                sub.delegate = delegate
                objc_setAssociatedObject(sub, &key, delegate, .OBJC_ASSOCIATION_RETAIN)     // 菜单不持有代理
                item.submenu = sub
            }
            menu.addItem(item)
        }
        if !items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(MenuItem(L("Open in Finder", "在访达中打开")) { store.openPlace(folder) })
    }

    func menuNeedsUpdate(_ menu: NSMenu) { Self.fill(menu, FileItem.list(path, sort: sort) ?? [], folder: path, sort: sort, store: store) }
}
