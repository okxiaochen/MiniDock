import AppKit
import CryptoKit

/// 1.2.3 形式的版本号。看不懂的一律当作无效，不会触发更新。
struct Version: Comparable, CustomStringConvertible {
    let parts: [Int]
    init?(_ raw: String) {
        let numbers = raw.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard numbers.count == 3, !numbers.contains(nil) else { return nil }
        parts = numbers.compactMap { $0 }
    }
    static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    var description: String { parts.map(String.init).joined(separator: ".") }
}

struct Release: Equatable {
    let version: Version
    let notes: String
    let zip: URL
    let signature: URL
}

/// 检查并安装新版本。更新信息和安装包都来自 GitHub release。
/// 安装包必须带有发布私钥的签名；替换时先把旧版挪到一边，失败就放回去。
final class Updater: ObservableObject {
    enum State: Equatable { case idle, checking, upToDate, available(Release), installing, failed(String) }

    /// Ed25519 公钥。私钥在维护者电脑的 ~/.config/minidock/release-key，不进仓库。
    /// 要更换密钥时，先发布一个同时信任新旧两把的版本。
    static let trustedKeys = ["b1YsWAsvPV7lguaOxtpysS82pbtF9tlBvoRwmuXAXOA="]
    /// 用固定文件名的下载地址，不用 api.github.com：后者按网络地址限制每小时 60 次
    private static let feed = ProcessInfo.processInfo.environment["MINIDOCK_UPDATE_FEED"].flatMap(URL.init(string:))
        ?? URL(string: "https://github.com/okxiaochen/MiniDock/releases/latest/download/release.json")!

    @Published private(set) var state: State = .idle { didSet { if state != oldValue { onChange?() } } }
    @Published var automatic: Bool { didSet { defaults.set(automatic, forKey: "checksForUpdates") } }
    var onChange: (() -> Void)?
    private let defaults = UserDefaults.standard

    let current = Version(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") ?? Version("0.0.0")!
    var available: Release? { if case .available(let release) = state { return release } else { return nil } }
    private var busy: Bool { state == .checking || state == .installing }

    init() { automatic = defaults.object(forKey: "checksForUpdates") as? Bool ?? true }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ en: String, _ zh: String) { errorDescription = L(en, zh) }
    }

    // MARK: 检查

    /// 最多每 6 小时查一次；失败后隔 30 分钟再试。没有新版或出错都不打扰。
    @MainActor func checkInBackground() async {
        let now = Date()
        func recent(_ key: String, _ hours: Double) -> Bool {
            (defaults.object(forKey: key) as? Date).map { now.timeIntervalSince($0) < hours * 3600 } ?? false
        }
        guard automatic, available == nil, !recent("lastUpdateCheck", 6), !recent("lastUpdateAttempt", 0.5) else { return }
        await check(quiet: true)
    }

    @MainActor func check(quiet: Bool = false) async {
        guard !busy else { return }
        state = .checking
        defaults.set(Date(), forKey: "lastUpdateAttempt")
        do {
            let release = try Self.parse(await Self.fetch(Self.feed))
            defaults.set(Date(), forKey: "lastUpdateCheck")
            if release.version <= current { state = quiet ? .idle : .upToDate }
            else if quiet, defaults.string(forKey: "skippedVersion") == release.version.description { state = .idle }
            else { state = .available(release) }
        } catch {
            state = quiet ? .idle : .failed(error.localizedDescription)
        }
    }

    func skip(_ release: Release) {
        defaults.set(release.version.description, forKey: "skippedVersion")
        state = .idle
    }

    static func parse(_ data: Data) throws -> Release {
        let unreadable = Failure("The release information could not be read.", "无法读取版本信息。")
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = (json["tag_name"] as? String).flatMap(Version.init),
              json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let assets = json["assets"] as? [[String: Any]] else { throw unreadable }
        func url(_ name: String) -> URL? {
            guard let raw = assets.first(where: { $0["name"] as? String == name })?["browser_download_url"] as? String,
                  let url = URL(string: raw), url.scheme == "https" || (feed.isFileURL && url.isFileURL) else { return nil }
            return url
        }
        let name = "MiniDock-\(version)-macOS.zip"
        guard let zip = url(name), let signature = url(name + ".sig") else { throw unreadable }
        return Release(version: version, notes: json["body"] as? String ?? "", zip: zip, signature: signature)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("MiniDock", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure("GitHub answered \(status). Try again later.", "GitHub 返回了 \(status)，请稍后再试。") }
        return data
    }

    // MARK: 安装

    @MainActor func install(_ release: Release) async {
        guard !busy else { return }
        state = .installing
        do {
            let target = Bundle.main.bundleURL
            guard target.pathExtension == "app", !target.path.contains("/AppTranslocation/"),
                  FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
                throw Failure("Move MiniDock to your Applications folder, open it from there, then update.",
                              "请先把 MiniDock 移到“应用程序”文件夹，从那里打开后再更新。")
            }
            let zip = try await Self.fetch(release.zip), signature = try await Self.fetch(release.signature)
            guard Self.verify(zip, signature: signature) else {
                throw Failure("The download isn’t signed by MiniDock’s release key, so it was discarded. Nothing has changed.",
                              "下载的文件没有 MiniDock 的发布签名，已经丢弃，没有做任何改动。")
            }
            let staged = try await Task.detached { try Self.unpack(zip) }.value
            let bundle = Bundle(url: staged)
            guard bundle?.bundleIdentifier == Bundle.main.bundleIdentifier,
                  (bundle?.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init) == release.version,
                  release.version > current else {
                throw Failure("The download isn’t the version it claims to be. Nothing has changed.", "下载的内容与版本不符，没有做任何改动。")
            }
            try Self.swap(staged, into: target)
            NSApp.terminate(nil)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    static func verify(_ payload: Data, signature: Data) -> Bool {
        guard let text = String(data: signature, encoding: .utf8),
              let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return trustedKeys.contains { key in
            Data(base64Encoded: key).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }?
                .isValidSignature(raw, for: payload) ?? false
        }
    }

    private static func unpack(_ zip: Data) throws -> URL {
        let failure = Failure("The download could not be unpacked.", "下载的文件无法解压。")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("minidock-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("update.zip")
        try zip.write(to: file)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", file.path, folder.path]
        try ditto.run()
        ditto.waitUntilExit()
        let app = folder.appendingPathComponent("MiniDock.app")
        guard ditto.terminationStatus == 0, FileManager.default.fileExists(atPath: app.path) else { throw failure }
        return app
    }

    /// 交给一个独立脚本：等本进程退出，换上新版，再打开
    private static func swap(_ staged: URL, into target: URL) throws {
        let script = """
        NEW=$1; TARGET=$2; PID=$3; ASIDE="$TARGET.old-$$"
        for _ in $(seq 1 300); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
        kill -0 "$PID" 2>/dev/null && exit 1
        if /bin/mv "$TARGET" "$ASIDE"; then
          if /usr/bin/ditto "$NEW" "$TARGET"; then
            /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
            /bin/rm -rf "$ASIDE"
          else
            /bin/rm -rf "$TARGET"; /bin/mv "$ASIDE" "$TARGET"
          fi
        fi
        /bin/rm -rf "$(dirname "$NEW")"
        /usr/bin/open "$TARGET"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", script, "minidock-update", staged.path, target.path, String(ProcessInfo.processInfo.processIdentifier)]
        try process.run()
    }
}
