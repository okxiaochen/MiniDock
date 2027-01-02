import AppKit

/// 读取各个 App 在 Dock 图标上的角标（未读数）。
/// 用的是 LaunchServices 未公开的接口，不需要额外权限；接口不存在时就读不到。
enum Badges {
    private typealias CopyApps = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopyItem = @convention(c) (Int32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private static let session: Int32 = -2
    private static let functions: (apps: CopyApps, item: CopyItem)? = {
        let path = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/LaunchServices"
        guard let lib = dlopen(path, RTLD_LAZY), let apps = dlsym(lib, "_LSCopyRunningApplicationArray"),
              let item = dlsym(lib, "_LSCopyApplicationInformationItem") else { return nil }
        return (unsafeBitCast(apps, to: CopyApps.self), unsafeBitCast(item, to: CopyItem.self))
    }()

    /// “信息”等 App 的未读数只交给系统 Dock，LaunchServices 里没有，所以再用系统 Dock 上的补齐
    static func read() -> [String: String] {
        readLaunchServices().merging(readSystemDock()) { _, dock in dock }
    }

    /// 是否有辅助功能权限。没有也能用，只是少了上面说的那些 App 的角标。
    static var canReadSystemDock: Bool { AXIsProcessTrusted() }
    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// 通过辅助功能读取系统 Dock 上每个 App 的角标；系统 Dock 隐藏时也能读到
    private static func readSystemDock() -> [String: String] {
        guard canReadSystemDock, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        func children(_ e: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &value)
            return value as? [AXUIElement] ?? []
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        var result: [String: String] = [:]
        for item in children(app).flatMap(children) {
            var values: CFArray?
            AXUIElementCopyMultipleAttributeValues(item, ["AXStatusLabel", kAXURLAttribute] as CFArray, [], &values)
            guard let pair = values as? [Any], pair.count == 2, let label = pair[0] as? String, !label.isEmpty,
                  let url = pair[1] as? URL, let id = Bundle(url: url)?.bundleIdentifier else { continue }
            result[id] = label
        }
        return result
    }

    private static func readLaunchServices() -> [String: String] {
        guard let f = functions, let apps = f.apps(session)?.takeRetainedValue() as [AnyObject]? else { return [:] }
        var result: [String: String] = [:]
        for app in apps {
            guard let status = f.item(session, app, "StatusLabel" as CFString)?.takeRetainedValue() as? [String: Any],
                  let label = status["label"] as? String, !label.isEmpty,
                  let id = f.item(session, app, "CFBundleIdentifier" as CFString)?.takeRetainedValue() as? String else { continue }
            result[id] = label
        }
        return result
    }

    /// 角标上的数量；“•”这类非数字提醒算 0
    static func count(_ label: String) -> Int { Int(label.filter(\.isNumber)) ?? 0 }

    /// 折叠区的角标：数字相加；只有“•”这类非数字提醒时显示圆点
    static func total(_ labels: [String]) -> String? {
        guard !labels.isEmpty else { return nil }
        let sum = labels.map(count).reduce(0, +)
        return sum > 0 ? "\(sum)" : "•"
    }
}

/// 与原生一致的红色角标
final class BadgeView: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { needsDisplay = true }
        super.setFrameSize(size)
    }

    private static func display(_ text: String) -> String { (Int(text) ?? 0) > 999 ? "999+" : text }
    private static func string(_ text: String, _ height: CGFloat) -> NSAttributedString {
        NSAttributedString(string: display(text), attributes: [.font: NSFont.systemFont(ofSize: height * 0.66, weight: .medium), .foregroundColor: NSColor.white])
    }
    static func width(_ text: String, height: CGFloat) -> CGFloat {
        text == "•" ? height : max(height, string(text, height).size().width + height * 0.55)
    }

    override func draw(_ dirtyRect: NSRect) { Self.draw(text, in: bounds) }
    static func draw(_ text: String, in rect: NSRect) {
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        guard text != "•" else { return }
        let s = string(text, rect.height), size = s.size()
        s.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }
}
