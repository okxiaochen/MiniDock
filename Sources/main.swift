import AppKit
import SwiftUI

final class MenuItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, on: Bool = false, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    let updater = Updater()
    var dock: Dock!
    var settings: NSWindow?
    private var observers: [Any] = []
    private var sigterm: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ note: Notification) {
        store.refresh()
        dock = Dock(store: store)
        dock.menuProvider = { [weak self] in self?.menu($0, in: $1) ?? NSMenu() }

        updater.onChange = { [weak self] in
            guard let self else { return }
            self.dock.updateTitle = self.updater.available.map { L("Update to MiniDock \($0.version)", "更新到 MiniDock \($0.version)") }
        }
        dock.onUpdate = { [weak self] in self?.offerUpdate() }
        dock.onCleanup = { [weak self] in self?.offerQuitIdle() }
        Task { await updater.checkInBackground() }
        let updatePoll = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { await self?.updater.checkInBackground() }
        }
        updatePoll.tolerance = 300

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.store.refresh() })
        }
        // 用 ⌘Tab 等方式切换 App 时，收起打开着的折叠区
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier { self?.store.used(id) }
            self?.dock.closeFolder()
        })
        // 有些 App 运行中才切换“是否显示在 Dock”，没有通知，低频补查
        let poll = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.store.refresh() }
        poll.tolerance = 2
        store.refreshBadges()
        let badgePoll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.store.refreshBadges() }
        badgePoll.tolerance = 1
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.dock.screenChanged() })
        // 被 kill 时也走正常退出，保证系统 Dock 能恢复
        signal(SIGTERM, SIG_IGN)
        sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigterm?.setEventHandler { NSApp.terminate(nil) }
        sigterm?.resume()

        if store.config.hideSystemDock { SystemDock.hide() }
    }

    func applicationWillTerminate(_ note: Notification) { store.saveUsage(); SystemDock.restore() }

    // 再次打开 App 时弹出设置，避免找不到入口
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    // MARK: 右键菜单

    func menu(_ cell: Cell?, in folder: String?) -> NSMenu {
        let menu = NSMenu()
        switch cell {
        case .place(let path):
            menu.addItem(MenuItem(L("Open", "打开")) { [self] in store.openPlace(path) })
            menu.addItem(MenuItem(L("Remove from Dock", "从 Dock 中移除")) { [self] in store.removePlace(path) })
            return menu
        case .app(let id):
            if store.idle.contains(id) {
                let title = store.unusedText(id)
                let info = NSMenuItem(title: title.prefix(1).uppercased() + title.dropFirst(), action: nil, keyEquivalent: "")
                info.isEnabled = false
                menu.addItem(info)
                menu.addItem(MenuItem(L("Never Mark as Unused", "不再标记")) { [self] in store.config.idleIgnored.append(id) })
                menu.addItem(MenuItem(L("Clean Up Unused Apps (\(store.idle.count))…", "清理很久没用的 App（\(store.idle.count) 个）…")) { [self] in offerQuitIdle() })
                menu.addItem(.separator())
            }
            let pinned = store.config.apps.contains(id)
            if !pinned { menu.addItem(MenuItem(L("Keep in Dock", "放到常用")) { [self] in store.pin(id) }) }
            let move = NSMenuItem(title: L("Move to Folder", "移到折叠区"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for f in store.config.folders {
                sub.addItem(MenuItem(f.title, on: f.id == folder) { [self] in store.assign(id, to: f.id) })
            }
            sub.addItem(.separator())
            sub.addItem(MenuItem(L("New Folder…", "新建折叠区…")) { [self] in promptNewFolder(adding: id) })
            move.submenu = sub
            menu.addItem(move)
            if pinned, id != Store.finder { menu.addItem(MenuItem(L("Remove from Dock", "从常用中移除")) { [self] in store.unassign(id) }) }
            if store.running[id] != nil {
                menu.addItem(.separator())
                menu.addItem(MenuItem(L("Hide", "隐藏窗口")) { [self] in store.hide(id) })
                if id != Store.finder { menu.addItem(MenuItem(L("Quit", "退出")) { [self] in store.quit(id) }) }
            } else {
                menu.addItem(.separator())
                menu.addItem(MenuItem(L("Open", "打开")) { [self] in store.open(id) })
            }
            return menu
        case .folder(let id):
            guard let f = store.folder(id) else { break }
            menu.addItem(MenuItem(L("Rename…", "重命名…")) { [self] in
                if let name = ask(L("Rename Folder", "重命名折叠区"), value: f.title), let i = store.config.folders.firstIndex(where: { $0.id == id }) {
                    store.config.folders[i].name = name
                }
            })
            if !f.isDefault { menu.addItem(MenuItem(L("Delete Folder", "删除折叠区")) { [self] in store.deleteFolder(id) }) }
            menu.addItem(.separator())
        default: break
        }
        if let release = updater.available {
            menu.addItem(MenuItem(L("Update to \(release.version)…", "更新到 \(release.version)…")) { [self] in offerUpdate() })
            menu.addItem(.separator())
        }
        let c = store.config
        menu.addItem(MenuItem(L("Automatically Hide and Show", "自动隐藏"), on: c.autoHide) { [self] in store.config.autoHide.toggle() })
        menu.addItem(MenuItem(L("Enlarge Icons on Hover", "鼠标经过时放大图标"), on: c.magnify) { [self] in store.config.magnify.toggle() })
        menu.addItem(MenuItem(L("Hide the System Dock", "隐藏系统 Dock"), on: c.hideSystemDock) { [self] in setHideSystemDock(!c.hideSystemDock) })
        menu.addItem(MenuItem(L("Open at Login", "登录时启动"), on: LoginItem.enabled) { [self] in setLogin(!LoginItem.enabled) })
        menu.addItem(.separator())
        menu.addItem(MenuItem(L("New Folder…", "新建折叠区…")) { [self] in promptNewFolder() })
        menu.addItem(MenuItem(L("Add a Finder Folder…", "添加访达文件夹…")) { [self] in addPlaces() })
        menu.addItem(MenuItem(L("Settings…", "设置…")) { [self] in showSettings() })
        menu.addItem(.separator())
        menu.addItem(MenuItem(L("Quit MiniDock", "退出 MiniDock")) { NSApp.terminate(nil) })
        return menu
    }

    // MARK: 动作

    func offerUpdate() {
        guard let release = updater.available else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("MiniDock \(release.version) is available", "MiniDock \(release.version) 可以更新了")
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "**", with: "")
        alert.informativeText = L("You have \(updater.current).", "你现在用的是 \(updater.current)。") + "\n\n" + String(notes.prefix(900))
        alert.addButton(withTitle: L("Update and Reopen", "更新并重新打开"))
        alert.addButton(withTitle: L("Later", "以后再说"))
        alert.addButton(withTitle: L("Skip This Version", "跳过这个版本"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { @MainActor in
                await updater.install(release)
                if case .failed(let reason) = updater.state { showError(L("Couldn’t update MiniDock", "没能更新 MiniDock"), reason) }
            }
        case .alertThirdButtonReturn: updater.skip(release)
        default: break
        }
    }

    /// 列出很久没用的 App，勾选的才退出。退出走正常流程，有没保存的内容时 App 会自己询问。
    func offerQuitIdle() {
        let ids = Array(store.idle.prefix(12))
        guard !ids.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        let boxes = ids.map { id in
            let box = NSButton(checkboxWithTitle: "\(store.info(id)?.name ?? id) — \(store.unusedText(id))", target: nil, action: nil)
            box.state = .on
            return box
        }
        let list = NSStackView(views: boxes)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 8
        list.frame.size = list.fittingSize
        // 直接把 NSStackView 交给 NSAlert 会贴到窗口左边，包一层才能和文字对齐
        let holder = NSView(frame: list.frame)
        list.translatesAutoresizingMaskIntoConstraints = true
        holder.addSubview(list)
        let alert = NSAlert()
        alert.messageText = L("Quit apps you haven’t used lately?", "退出这些很久没用的 App？")
        alert.informativeText = L("They’re still open, but you haven’t switched to them for a while. Apps with unsaved changes will ask you first.", "它们一直开着，但你有一阵子没切换过去了。有没保存的内容时，App 会先问你。")
        alert.accessoryView = holder
        alert.addButton(withTitle: L("Quit Selected", "退出选中的"))
        alert.addButton(withTitle: L("Cancel", "取消")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: L("Never Mark Selected", "不再标记选中的"))
        let answer = alert.runModal()
        let selected = zip(ids, boxes).filter { $0.1.state == .on }.map(\.0)
        switch answer {
        case .alertFirstButtonReturn: selected.forEach(store.quit)
        case .alertThirdButtonReturn: store.config.idleIgnored += selected
        default: break
        }
    }

    /// 系统的授权提示不会说明用途，所以先讲清楚再请求
    func explainBadgeAccess() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Show badges for Messages and similar apps?", "显示“信息”等 App 的角标？")
        alert.informativeText = L("""
            These apps report their unread count only to the system Dock. To read it from there, MiniDock needs the Accessibility permission.

            macOS describes this permission as letting an app control your computer, because it can be used that way. MiniDock uses it for one thing: reading the badge on each app in the system Dock. It doesn’t use it to read your messages or windows, record what you type, or control other apps, and the badges never leave your Mac.

            This is optional. Without it, everything else works, and only these badges are missing. You can turn it off at any time in System Settings → Privacy & Security → Accessibility.
            """, """
            这些 App 只把未读数交给系统 Dock。要从那里读取，MiniDock 需要“辅助功能”权限。

            macOS 会提示这个权限能控制你的电脑，因为它确实有这个能力。MiniDock 只用它做一件事：读取系统 Dock 上每个 App 的角标。不会用它读取你的信息或窗口内容、记录键盘输入，或操作其他 App，角标也不会传出这台 Mac。

            这是可选的。不允许的话，其他功能都照常，只是少了这些角标。以后随时可以到“系统设置 → 隐私与安全性 → 辅助功能”里关掉。
            """)
        alert.addButton(withTitle: L("Continue", "继续"))
        alert.addButton(withTitle: L("Not Now", "以后再说"))
        if alert.runModal() == .alertFirstButtonReturn { Badges.requestAccess() }
    }

    private func showError(_ title: String, _ detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    func setHideSystemDock(_ on: Bool) {
        store.config.hideSystemDock = on
        on ? SystemDock.hide() : SystemDock.restore()
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on) } catch {
            showError(L("Couldn’t change the login setting", "没能更改登录启动"), error.localizedDescription)
        }
    }

    func addPlaces() {
        NSApp.activate(ignoringOtherApps: true)
        let open = NSOpenPanel()
        open.canChooseFiles = false
        open.canChooseDirectories = true
        open.allowsMultipleSelection = true
        open.prompt = L("Add to Dock", "添加到 Dock")
        guard open.runModal() == .OK else { return }
        open.urls.forEach { store.addPlace($0.path) }
    }

    func promptNewFolder(adding app: String? = nil) {
        guard let name = ask(L("New Folder", "新建折叠区"), value: "") else { return }
        let id = store.addFolder(name)
        if let app { store.assign(app, to: id) }
    }

    private func ask(_ title: String, value: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: L("OK", "好"))
        alert.addButton(withTitle: L("Cancel", "取消"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        field.stringValue = value
        field.placeholderString = L("For example, Work", "例如：开发")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store, updater: updater, actions: self)))
            w.title = L("MiniDock Settings", "MiniDock 设置")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            // 先让内容定好大小再居中，否则窗口随后变大，位置会偏
            w.layoutIfNeeded()
            if let content = w.contentView { w.setContentSize(content.fittingSize) }
            if let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
                w.setFrameOrigin(NSPoint(x: (area.midX - w.frame.width / 2).rounded(), y: (area.midY - w.frame.height / 2).rounded()))
            }
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
        settings?.makeFirstResponder(nil)      // 不要一打开就选中输入框
    }

    // 只在设置窗口处于最前时保持显示，方便预览；切到别的 App 就恢复自动隐藏
    func windowDidBecomeKey(_ note: Notification) { dock.keepShown = true }
    func windowDidResignKey(_ note: Notification) { dock.keepShown = false }
    func windowWillClose(_ note: Notification) { dock.keepShown = false; settings = nil }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
