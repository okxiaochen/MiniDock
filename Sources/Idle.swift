import Foundation

/// 记录每个正在运行的 App 上次使用（切到前台）的时间，用来找出很久没用的 App。
/// 只知道 MiniDock 运行期间的情况：第一次见到的 App 从那时算起，MiniDock 关掉过一阵子就全部重新算。
struct Usage {
    static let day: TimeInterval = 86400
    private static let maxGap: TimeInterval = 300       // 更新重启之类的短暂中断不算
    private(set) var lastUsed: [String: Date] = [:]
    private var saved = Date.distantPast

    init() {}
    init(from defaults: UserDefaults, now: Date = Date()) {
        guard let at = defaults.object(forKey: "usageSaved") as? Date, now.timeIntervalSince(at) < Self.maxGap else { return }
        lastUsed = defaults.dictionary(forKey: "lastUsed") as? [String: Date] ?? [:]
    }

    mutating func touch(_ id: String, now: Date = Date()) { lastUsed[id] = now }

    /// launched：正在运行的 App 和它们的启动时间
    mutating func update(launched: [String: Date], front: String?, now: Date = Date()) {
        lastUsed = launched.reduce(into: [:]) { $0[$1.key] = max(lastUsed[$1.key] ?? now, $1.value) }
        if let front, launched[front] != nil { lastUsed[front] = now }
    }

    /// 超过 days 天没用的 App，最久没用的排前面
    func idle(days: Int, excluding skip: Set<String>, now: Date = Date()) -> [String] {
        guard days > 0 else { return [] }
        return lastUsed.filter { now.timeIntervalSince($0.value) >= Double(days) * Self.day && !skip.contains($0.key) }
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map(\.key)
    }

    func days(_ id: String, now: Date = Date()) -> Int { lastUsed[id].map { Int(now.timeIntervalSince($0) / Self.day) } ?? 0 }

    mutating func save(to defaults: UserDefaults, force: Bool = false, now: Date = Date()) {
        guard force || now.timeIntervalSince(saved) >= 60 else { return }
        saved = now
        defaults.set(lastUsed, forKey: "lastUsed")
        defaults.set(now, forKey: "usageSaved")
    }
}
