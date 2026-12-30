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
    var dock: Dock!
    var settings: NSWindow?
    private var observers: [Any] = []
    private var sigterm: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ note: Notification) {
        store.refresh()
        dock = Dock(store: store)
        dock.menuProvider = { [weak self] in self?.menu($0, in: $1) ?? NSMenu() }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.store.refresh() })
        }
        // 有些 App 运行中才切换“是否显示在 Dock”，没有通知，低频补查
        let poll = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.store.refresh() }
        poll.tolerance = 2
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.dock.screenChanged() })
        // 被 kill 时也走正常退出，保证系统 Dock 能恢复
        signal(SIGTERM, SIG_IGN)
        sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigterm?.setEventHandler { NSApp.terminate(nil) }
        sigterm?.resume()

        if store.config.hideSystemDock { SystemDock.hide() }
    }

    func applicationWillTerminate(_ note: Notification) { SystemDock.restore() }

    // 再次打开 App 时弹出设置，避免找不到入口
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    // MARK: 右键菜单

    func menu(_ cell: Cell?, in folder: String?) -> NSMenu {
        let menu = NSMenu()
        switch cell {
        case .app(let id):
            if folder != nil { menu.addItem(MenuItem("放到常用") { [self] in store.pin(id) }) }
            let move = NSMenuItem(title: "移到折叠区", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for f in store.config.folders {
                sub.addItem(MenuItem(f.name, on: f.id == folder) { [self] in store.assign(id, to: f.id) })
            }
            sub.addItem(.separator())
            sub.addItem(MenuItem("新建折叠区…") { [self] in promptNewFolder(adding: id) })
            move.submenu = sub
            menu.addItem(move)
            if folder == nil, id != Store.finder { menu.addItem(MenuItem("从常用中移除") { [self] in store.unassign(id) }) }
            if store.running[id] != nil {
                menu.addItem(.separator())
                menu.addItem(MenuItem("隐藏窗口") { [self] in store.hide(id) })
                if id != Store.finder { menu.addItem(MenuItem("退出") { [self] in store.quit(id) }) }
            } else {
                menu.addItem(.separator())
                menu.addItem(MenuItem("打开") { [self] in store.open(id) })
            }
            return menu
        case .folder(let id):
            guard let f = store.folder(id) else { break }
            menu.addItem(MenuItem("重命名…") { [self] in
                if let name = ask("重命名折叠区", value: f.name), let i = store.config.folders.firstIndex(where: { $0.id == id }) {
                    store.config.folders[i].name = name
                }
            })
            if !f.isDefault { menu.addItem(MenuItem("删除折叠区") { [self] in store.deleteFolder(id) }) }
            menu.addItem(.separator())
        default: break
        }
        let c = store.config
        menu.addItem(MenuItem("自动隐藏", on: c.autoHide) { [self] in store.config.autoHide.toggle() })
        menu.addItem(MenuItem("鼠标经过时放大", on: c.magnify) { [self] in store.config.magnify.toggle() })
        menu.addItem(MenuItem("隐藏系统 Dock", on: c.hideSystemDock) { [self] in setHideSystemDock(!c.hideSystemDock) })
        menu.addItem(MenuItem("登录时启动", on: LoginItem.enabled) { [self] in setLogin(!LoginItem.enabled) })
        menu.addItem(.separator())
        menu.addItem(MenuItem("新建折叠区…") { [self] in promptNewFolder() })
        menu.addItem(MenuItem("设置…") { [self] in showSettings() })
        menu.addItem(.separator())
        menu.addItem(MenuItem("退出 MiniDock") { NSApp.terminate(nil) })
        return menu
    }

    // MARK: 动作

    func setHideSystemDock(_ on: Bool) {
        store.config.hideSystemDock = on
        on ? SystemDock.hide() : SystemDock.restore()
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on) } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "没能更改登录启动"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func promptNewFolder(adding app: String? = nil) {
        guard let name = ask("新建折叠区", value: "") else { return }
        let id = store.addFolder(name)
        if let app { store.assign(app, to: id) }
    }

    private func ask(_ title: String, value: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "好")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        field.stringValue = value
        field.placeholderString = "例如：开发"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store, actions: self)))
            w.title = "MiniDock 设置"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settings = w
        }
        dock.keepShown = true
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) { dock.keepShown = false; settings = nil }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
