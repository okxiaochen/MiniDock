import AppKit
import ServiceManagement

struct Folder: Codable, Identifiable, Equatable {
    static let defaultID = "more"
    var id: String
    var name: String
    var apps: [String]          // 记住归属
    var isDefault: Bool { id == Self.defaultID }
    /// 默认折叠区没改过名时，名称跟随界面语言
    var title: String { isDefault && name.isEmpty ? L("More", "更多") : name }
}

struct Config: Codable, Equatable {
    var apps: [String]
    var folders: [Folder]
    var autoHide = true
    var magnify = true
    var magnification = 1.7
    var iconSize = 48.0
    var hideSystemDock = true
    var revealWidth = 0.5       // 屏幕底边中间多宽的一段能唤出 Dock（占屏幕宽度的比例）
    var newAppsInDock = false   // 没归类的 App：false 放进“更多”，true 直接显示在 Dock 上
}

extension Config {
    // 逐项读取，以后新增设置时旧配置仍然可用
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apps = try c.decode([String].self, forKey: .apps)
        folders = try c.decode([Folder].self, forKey: .folders)
        autoHide = try c.decodeIfPresent(Bool.self, forKey: .autoHide) ?? true
        magnify = try c.decodeIfPresent(Bool.self, forKey: .magnify) ?? true
        magnification = try c.decodeIfPresent(Double.self, forKey: .magnification) ?? 1.7
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? 48
        hideSystemDock = try c.decodeIfPresent(Bool.self, forKey: .hideSystemDock) ?? true
        revealWidth = min(max(try c.decodeIfPresent(Double.self, forKey: .revealWidth) ?? 0.5, 0.2), 1)
        newAppsInDock = try c.decodeIfPresent(Bool.self, forKey: .newAppsInDock) ?? false
        // 早期版本把默认名称直接存成了“更多”
        for i in folders.indices where folders[i].isDefault && folders[i].name == "更多" { folders[i].name = "" }
    }
}

struct AppInfo: Equatable {
    let id: String
    let name: String
    let url: URL
    let running: Bool
    var launched = Date.distantPast
}

final class Store: ObservableObject {
    static let finder = "com.apple.finder"
    private let defaults = UserDefaults.standard

    @Published var config: Config {
        didSet {
            guard config != oldValue else { return }
            if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: "config") }
            onChange?()
        }
    }
    @Published private(set) var running: [String: AppInfo] = [:]
    @Published private(set) var badges: [String: String] = [:]
    var onChange: (() -> Void)?
    private var installed: [String: AppInfo] = [:]
    private var icons: [String: CGImage] = [:]

    init() {
        if let data = defaults.data(forKey: "config"), let saved = try? JSONDecoder().decode(Config.self, from: data) {
            config = saved
        } else {
            // 首次启动：沿用系统 Dock 里固定的 App
            let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
            let pinned = tiles.compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
            let apps = [Self.finder] + pinned.filter { $0 != Self.finder }
            config = Config(apps: apps, folders: [Folder(id: Folder.defaultID, name: "", apps: [])])
        }
    }

    func refresh() {
        var now: [String: AppInfo] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            guard let id = app.bundleIdentifier, let url = app.bundleURL, now[id] == nil else { continue }
            now[id] = AppInfo(id: id, name: app.localizedName ?? id, url: url, running: true, launched: app.launchDate ?? .distantPast)
        }
        if now != running { running = now; onChange?() }
    }

    func refreshBadges() {
        DispatchQueue.global(qos: .utility).async {
            let now = Badges.read()
            DispatchQueue.main.async { [weak self] in
                guard let self, now != self.badges else { return }
                self.badges = now
                self.onChange?()
            }
        }
    }

    func badge(_ folder: Folder) -> String? { Badges.total(contents(folder).compactMap { badges[$0] }) }

    /// 折叠区缩略图里显示的四个 App：有通知的排前面，数量多的更靠前，其余保持原来的顺序
    func thumbnail(_ folder: Folder) -> [(id: String, badged: Bool)] {
        let ranked = contents(folder).enumerated().map { (i, id) in (i: i, id: id, count: badges[id].map(Badges.count) ?? -1) }
        return ranked.sorted { $0.count != $1.count ? $0.count > $1.count : $0.i < $1.i }.prefix(4).map { ($0.id, $0.count >= 0) }
    }

    func info(_ id: String) -> AppInfo? {
        if let app = running[id] { return app }
        if let app = installed[id] { return app }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        let app = AppInfo(id: id, name: name, url: url, running: false)
        installed[id] = app
        return app
    }

    func icon(_ id: String) -> CGImage? {
        if let image = icons[id] { return image }
        guard let app = info(id) else { return nil }
        var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
        let image = NSWorkspace.shared.icon(forFile: app.url.path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
        icons[id] = image
        return image
    }

    // MARK: 归类

    /// 正在运行、但既没固定也没放进任何折叠区的 App，按打开的先后排列
    private var unassigned: [String] {
        let assigned = Set(config.apps + config.folders.flatMap(\.apps))
        return running.values.filter { !assigned.contains($0.id) }
            .sorted { ($0.launched, $0.id) < ($1.launched, $1.id) }.map(\.id)
    }

    /// Dock 上直接显示的 App：固定的，以及（按设置）新打开的
    var visibleApps: [String] { config.apps.filter { info($0) != nil } + (config.newAppsInDock ? unassigned : []) }
    func folder(_ id: String) -> Folder? { config.folders.first { $0.id == id } }

    /// 折叠区里正在运行的 App。空的折叠区不显示。
    func contents(_ folder: Folder) -> [String] {
        let ids = folder.apps.filter { running[$0] != nil } + (folder.isDefault && !config.newAppsInDock ? unassigned : [])
        return ids.sorted { running[$0]!.name.localizedStandardCompare(running[$1]!.name) == .orderedAscending }
    }

    private func detached(_ id: String) -> Config {
        var c = config
        c.apps.removeAll { $0 == id }
        for i in c.folders.indices { c.folders[i].apps.removeAll { $0 == id } }
        return c
    }

    func pin(_ id: String, at index: Int? = nil) {
        let others = visibleApps.filter { $0 != id }
        var c = detached(id)
        if let index, index < others.count, let at = c.apps.firstIndex(of: others[index]) { c.apps.insert(id, at: at) }
        else { c.apps.append(id) }
        config = c
    }

    func assign(_ id: String, to folderID: String) {
        var c = detached(id)
        if let i = c.folders.firstIndex(where: { $0.id == folderID }) { c.folders[i].apps.append(id) }
        config = c
    }

    func unassign(_ id: String) { config = detached(id) }

    @discardableResult
    func addFolder(_ name: String) -> String {
        let id = UUID().uuidString
        let at = config.folders.firstIndex { $0.isDefault } ?? config.folders.count
        config.folders.insert(Folder(id: id, name: name, apps: []), at: at)
        return id
    }

    func deleteFolder(_ id: String) { config.folders.removeAll { $0.id == id && !$0.isDefault } }

    func moveFolder(_ id: String, before next: String?) {
        var folders = config.folders
        guard let from = folders.firstIndex(where: { $0.id == id }) else { return }
        let item = folders.remove(at: from)
        folders.insert(item, at: next.flatMap { n in folders.firstIndex { $0.id == n } } ?? folders.count)
        config.folders = folders
    }

    // MARK: 操作 App

    func open(_ id: String) {
        guard let app = info(id) else { return }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: options) { _, error in
            if let error { NSLog("MiniDock 打开 %@ 失败: %@", app.name, error.localizedDescription) }
        }
    }
    private func instances(_ id: String) -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: id) }
    func hide(_ id: String) { instances(id).forEach { $0.hide() } }
    func quit(_ id: String) { instances(id).forEach { $0.terminate() } }
}

/// 隐藏系统 Dock：打开自动隐藏，并把弹出延迟调到极长。
/// App 弹跳提醒和调度中心仍会让它露面，所以再关掉弹跳，并把图标缩到最小。
/// 原值会先存下来，关闭开关或退出时恢复。
enum SystemDock {
    static var domain = "com.apple.dock"
    static var restart: () -> Void = {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
        p.waitUntilExit()
    }
    private static let hidden: [String: NSNumber] = [
        "autohide": NSNumber(value: true), "autohide-delay": NSNumber(value: 1000.0),
        "no-bouncing": NSNumber(value: true), "tilesize": NSNumber(value: 1), "magnification": NSNumber(value: false),
    ]
    private static let backupKey = "systemDockBackup"

    static func hide() {
        if UserDefaults.standard.dictionary(forKey: backupKey) == nil {
            var backup: [String: Any] = [:]     // 原来没有的键不写入，恢复时删掉
            for key in hidden.keys { if let v = CFPreferencesCopyAppValue(key as CFString, domain as CFString) { backup[key] = v } }
            UserDefaults.standard.set(backup, forKey: backupKey)
        }
        write(hidden)
    }

    static func restore() {
        guard let backup = UserDefaults.standard.dictionary(forKey: backupKey) else { return }
        write(backup)
        UserDefaults.standard.removeObject(forKey: backupKey)
    }

    private static func write(_ values: [String: Any]) {
        for key in hidden.keys { CFPreferencesSetAppValue(key as CFString, values[key] as CFPropertyList?, domain as CFString) }
        CFPreferencesAppSynchronize(domain as CFString)
        restart()
    }
}

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
}
