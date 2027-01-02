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
    var places: [Place] = []    // Dock 右侧的文件夹，例如“下载”
    var showTrash = true
    var showDivider = true      // App 和折叠区之间的分界线
    var idleDays = 3            // 几天没用的 App 标上月亮，0 表示不标
    var idleIgnored: [String] = []      // 不再建议退出的 App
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
        // 读不出来时不能抛错，否则整个配置都会被重置。早期测试版只存了路径，其余设置取自系统 Dock。
        if let saved = try? c.decodeIfPresent([Place].self, forKey: .places) { places = saved }
        else if let paths = try? c.decodeIfPresent([String].self, forKey: .places) {
            let known = SystemDock.items().folders
            places = paths.map { path in known.first { $0.path == path } ?? Place(path: path) }
        }
        showDivider = try c.decodeIfPresent(Bool.self, forKey: .showDivider) ?? true
        showTrash = try c.decodeIfPresent(Bool.self, forKey: .showTrash) ?? true
        idleDays = try c.decodeIfPresent(Int.self, forKey: .idleDays) ?? 3
        idleIgnored = try c.decodeIfPresent([String].self, forKey: .idleIgnored) ?? []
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
            updateIdle()
            if config.places != oldValue.places { refreshPlaces() }
            onChange?()
        }
    }
    @Published private(set) var running: [String: AppInfo] = [:]
    @Published private(set) var badges: [String: String] = [:]
    private(set) var idle: [String] = []       // 建议退出的 App，最久没用的排前面
    private(set) lazy var usage = Usage(from: defaults)
    var onChange: (() -> Void)?
    private var installed: [String: AppInfo] = [:]
    private var icons: [String: CGImage] = [:]
    private(set) var files: [String: [FileItem]] = [:]      // 各个文件夹里的内容，已排好序
    private(set) var trashCount = 0
    let thumbnails = Thumbnails()
    private let placeQueue = DispatchQueue(label: "places")   // 读取时可能在等用户授权，不能占用主线程
    private var stamps: [String: String] = [:]
    private var loading: Set<String> = []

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
        syncSystemDock()
        let before = idle
        let changed = now != running
        if changed { running = now }
        usage.update(launched: now.mapValues(\.launched), front: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        usage.save(to: defaults)
        updateIdle()
        if changed || idle != before { onChange?() }
    }

    // MARK: 很久没用的 App

    /// 例如“5 天没用”
    func unusedText(_ id: String) -> String {
        let days = usage.days(id)
        return L("not used for \(days) \(days == 1 ? "day" : "days")", "\(days) 天没用")
    }

    func used(_ id: String) { usage.touch(id); onChange?() }
    func saveUsage() { usage.save(to: defaults, force: true) }

    private func updateIdle() {
        // 有未读提醒的 App 多半是留着收消息的，不建议退出
        idle = usage.idle(days: config.idleDays, excluding: Set(config.idleIgnored + badges.keys + [Self.finder]))
    }

    // MARK: 文件夹

    /// 访达的“添加到 Dock”只会加到系统 Dock，这里把新加的 App 和文件夹同步过来。
    /// 第一次运行时只带上系统 Dock 里的文件夹（App 在首次启动时已经带过了）。
    private func syncSystemDock() {
        let items = SystemDock.items(), all = items.apps + items.folders.map(\.path)
        let seen = defaults.stringArray(forKey: "systemDockSeen")
        guard all != seen else { return }
        defaults.set(all, forKey: "systemDockSeen")
        // 没隐藏系统 Dock 时，用户可能是在单独整理它，不跟着改
        guard seen == nil || config.hideSystemDock else { return }
        let old = Set(seen ?? items.apps)
        for id in items.apps where !old.contains(id) && !config.apps.contains(id) { pin(id) }
        for place in items.folders where !old.contains(place.path) { addPlace(place) }
    }

    func place(_ path: String) -> Place? { config.places.first { $0.path == path } }
    func addPlace(_ place: Place) { if self.place(place.path) == nil { config.places.append(place) } }
    func removePlace(_ path: String) { config.places.removeAll { $0.path == path } }
    func updatePlace(_ path: String, _ change: (inout Place) -> Void) {
        if let i = config.places.firstIndex(where: { $0.path == path }) { change(&config.places[i]) }
    }
    func movePlace(_ path: String, to index: Int) {
        var places = config.places
        guard let from = places.firstIndex(where: { $0.path == path }) else { return }
        let item = places.remove(at: from)
        places.insert(item, at: min(index, places.count))
        config.places = places
    }

    /// 文件夹有变化时重新读取。显示成文件夹图标的，点开时才读。
    func refreshPlaces() {
        for place in config.places where !place.asFolder { loadPlace(place) }
        DispatchQueue.global(qos: .utility).async {
            let count = Trash.count()
            DispatchQueue.main.async { [weak self] in
                guard let self, count != self.trashCount else { return }
                self.trashCount = count
                self.onChange?()
            }
        }
    }

    /// done：用户点开时传入，读完后调用；这时即使没有变化也会重读一次
    func loadPlace(_ place: Place, done: (([FileItem]?) -> Void)? = nil) {
        let path = place.path, sort = place.sort, last = stamps[path]
        if done == nil { guard loading.insert(path).inserted else { return } }
        placeQueue.async {
            var s = stat()
            let found = stat(path, &s) == 0
            let stamp = "\(found)|\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)|\(sort.rawValue)"
            let same = stamp == last && done == nil
            let items = same ? nil : FileItem.list(path, sort: sort)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if done == nil { self.loading.remove(path) }
                if !same {
                    self.stamps[path] = stamp
                    if self.files[path] != items { self.files[path] = items; self.onChange?() }
                }
                done?(items)
            }
        }
    }
    func openPlace(_ path: String) { if !NSWorkspace.shared.open(URL(fileURLWithPath: path)) { NSSound.beep() } }

    func placeIcon(_ path: String) -> CGImage? {
        if let image = icons[path] { return image }
        let image = fileIcon(path)
        icons[path] = image
        return image
    }

    func refreshBadges() {
        DispatchQueue.global(qos: .utility).async {
            let now = Badges.read()
            DispatchQueue.main.async { [weak self] in
                guard let self, now != self.badges else { return }
                self.badges = now
                self.updateIdle()
                self.onChange?()
            }
        }
    }

    func badge(_ folder: Folder) -> String? { Badges.total(contents(folder).compactMap { badges[$0] }) }

    /// 折叠区缩略图里显示的 App；多取一个，用来判断是否超过四个
    func thumbnail(_ folder: Folder) -> [(id: String, badged: Bool)] {
        Array(usage.ranked(contents(folder)) { badges[$0].map(Badges.count) }.prefix(5))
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

    /// 切换深浅色后，App 和文件夹的图标可能也变了，重新读取
    func clearIcons() { icons = [:]; thumbnails.clearIcons() }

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

    /// 折叠区里只有一个 App 时，直接当成这个 App 显示
    func soleApp(_ folderID: String) -> String? {
        guard let folder = folder(folderID) else { return nil }
        let ids = contents(folder)
        return ids.count == 1 ? ids[0] : nil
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

    /// 系统 Dock 里固定的 App（标识）和文件夹（路径）
    static func items() -> (apps: [String], folders: [Place]) {
        func tiles(_ key: String) -> [[String: Any]] { CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? [[String: Any]] ?? [] }
        let apps = tiles("persistent-apps").compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let folders = tiles("persistent-others").compactMap { tile -> Place? in
            guard tile["tile-type"] as? String == "directory-tile",
                  let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
                  let text = file["_CFURLString"] as? String else { return nil }
            guard let path = text.hasPrefix("/") ? text : URL(string: text).flatMap({ $0.isFileURL ? $0.path : nil }) else { return nil }
            func number(_ key: String) -> Int { (data[key] as? NSNumber)?.intValue ?? -1 }
            return Place(path: path, view: Place.View(rawValue: number("showas")) ?? .automatic,
                         sort: Place.Sort(rawValue: number("arrangement")) ?? .added, asFolder: number("displayas") == 1)
        }
        return (apps, folders)
    }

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
