import Foundation

/// 记录每个正在运行的 App 上次使用（切到前台）的时间，用来找出很久没用的 App。
/// 只知道 MiniDock 运行期间的情况：第一次见到的 App 从那时算起，MiniDock 关掉过一阵子就全部重新算。
struct Usage {
    static let day: TimeInterval = 86400
    private static let maxGap: TimeInterval = 300       // 更新重启之类的短暂中断不算
    private(set) var lastUsed: [String: Date] = [:]
    private(set) var recent: [String: Date] = [:]       // 真正切换到前台的时间，只用来排先后；一直保留，不会重新算
    private var saved = Date.distantPast

    init() {}
    init(from defaults: UserDefaults, now: Date = Date()) {
        recent = defaults.dictionary(forKey: "recentlyUsed") as? [String: Date] ?? [:]
        guard let at = defaults.object(forKey: "usageSaved") as? Date, now.timeIntervalSince(at) < Self.maxGap else { return }
        lastUsed = defaults.dictionary(forKey: "lastUsed") as? [String: Date] ?? [:]
    }

    mutating func touch(_ id: String, now: Date = Date()) { lastUsed[id] = now; recent[id] = now }

    /// launched：正在运行的 App 和它们的启动时间
    mutating func update(launched: [String: Date], front: String?, now: Date = Date()) {
        lastUsed = launched.reduce(into: [:]) { $0[$1.key] = max(lastUsed[$1.key] ?? now, $1.value) }
        if let front, launched[front] != nil { touch(front, now: now) }
    }

    /// 超过 days 天没用的 App，最久没用的排前面
    func idle(days: Int, excluding skip: Set<String>, now: Date = Date()) -> [String] {
        guard days > 0 else { return [] }
        return lastUsed.filter { now.timeIntervalSince($0.value) >= Double(days) * Self.day && !skip.contains($0.key) }
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map(\.key)
    }

    /// 折叠区图标里的先后：有通知的在前，数量多的更靠前；其余最近用过的在前；都一样时保持原来的顺序
    func ranked(_ ids: [String], badgeCount: (String) -> Int?) -> [(id: String, badged: Bool)] {
        var rows: [(i: Int, id: String, count: Int, used: Date)] = []
        for (i, id) in ids.enumerated() { rows.append((i, id, badgeCount(id) ?? -1, recent[id] ?? .distantPast)) }
        rows.sort { a, b in
            if a.count != b.count { return a.count > b.count }
            if a.used != b.used { return a.used > b.used }
            return a.i < b.i
        }
        return rows.map { (id: $0.id, badged: $0.count >= 0) }
    }

    func days(_ id: String, now: Date = Date()) -> Int { lastUsed[id].map { Int(now.timeIntervalSince($0) / Self.day) } ?? 0 }

    mutating func save(to defaults: UserDefaults, force: Bool = false, now: Date = Date()) {
        guard force || now.timeIntervalSince(saved) >= 60 else { return }
        saved = now
        defaults.set(lastUsed, forKey: "lastUsed")
        defaults.set(recent, forKey: "recentlyUsed")
        defaults.set(now, forKey: "usageSaved")
    }
}
