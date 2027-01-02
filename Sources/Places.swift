import AppKit
import QuickLookThumbnailing

/// Dock 右侧的访达文件夹。编号与系统 Dock 的设置一致，可以直接沿用。
struct Place: Codable, Equatable, Identifiable {
    enum View: Int, Codable, CaseIterable { case automatic = 0, fan, grid, list }
    enum Sort: Int, Codable, CaseIterable { case name = 1, added, modified, created, kind }
    var path: String
    var view = View.automatic
    var sort = Sort.added
    var asFolder = false        // 图标显示成文件夹，而不是叠放的文件
    var id: String { path }
    var title: String { FileManager.default.displayName(atPath: path) }
}

extension Place.View {
    var title: String {
        switch self {
        case .automatic: return L("Automatic", "自动")
        case .fan: return L("Fan", "扇形")
        case .grid: return L("Grid", "网格")
        case .list: return L("List", "列表")
        }
    }
}

extension Place.Sort {
    var title: String {
        switch self {
        case .name: return L("Name", "名称")
        case .added: return L("Date Added", "添加日期")
        case .modified: return L("Date Modified", "修改日期")
        case .created: return L("Date Created", "创建日期")
        case .kind: return L("Kind", "种类")
        }
    }
}

struct FileItem: Equatable {
    let path: String
    let name: String
    let modified: Date
    let browsable: Bool         // 普通文件夹，不含 App 这类打包的
    var url: URL { URL(fileURLWithPath: path) }

    /// 读取文件夹内容。第一次读“下载”等位置时 macOS 会询问用户，所以要在后台调用；读不到返回 nil。
    static func list(_ path: String, sort: Place.Sort) -> [FileItem]? {
        let keys: Set<URLResourceKey> = [.localizedNameKey, .addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey,
                                         .localizedTypeDescriptionKey, .isDirectoryKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: Array(keys),
                                                                      options: .skipsHiddenFiles) else { return nil }
        let rows = urls.map { url -> (item: FileItem, date: Date, kind: String) in
            let v = try? url.resourceValues(forKeys: keys)
            let modified = v?.contentModificationDate ?? .distantPast
            let item = FileItem(path: url.path, name: v?.localizedName ?? url.lastPathComponent, modified: modified,
                                browsable: v?.isDirectory == true && v?.isPackage != true)
            let date: Date?
            switch sort {
            case .added: date = v?.addedToDirectoryDate
            case .created: date = v?.creationDate
            default: date = modified
            }
            return (item, date ?? modified, v?.localizedTypeDescription ?? "")
        }
        return rows.sorted { a, b in
            if sort == .kind, a.kind != b.kind { return a.kind.localizedStandardCompare(b.kind) == .orderedAscending }
            if sort != .kind, sort != .name, a.date != b.date { return a.date > b.date }
            return a.item.name.localizedStandardCompare(b.item.name) == .orderedAscending
        }.map(\.item)
    }
}

/// 文件的预览图。先给出普通图标，预览生成好再换上。
final class Thumbnails {
    var onReady: (() -> Void)?
    private var previews: [String: CGImage] = [:], icons: [String: CGImage] = [:], asked: Set<String> = []
    func clearIcons() { icons = [:] }
    private func key(_ f: FileItem) -> String { f.path + "|\(f.modified.timeIntervalSince1970)" }

    func image(_ file: FileItem) -> (image: CGImage?, ready: Bool) {
        let k = key(file)
        if let image = previews[k] { return (image, true) }
        if asked.count > 800 { asked = []; previews = [:]; icons = [:] }
        if asked.insert(k).inserted {
            let request = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: 128, height: 128), scale: 2, representationTypes: .thumbnail)
            request.iconMode = true
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
                guard let image = result?.cgImage else { return }
                DispatchQueue.main.async { self?.previews[k] = image; self?.onReady?() }
            }
        }
        if let image = icons[k] { return (image, false) }
        let image = fileIcon(file.path)
        icons[k] = image
        return (image, false)
    }
}

func fileIcon(_ path: String) -> CGImage? {
    var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
    return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
}

private func drawImage(_ draw: (CGContext) -> Void) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    draw(ctx)
    return ctx.makeImage()
}

/// 叠放图标：排在最前面的文件在最前，后面的从上方露出来
func stackImage(_ images: [CGImage]) -> CGImage? {
    drawImage { ctx in
        let count = min(images.count, 3)
        for i in (0..<count).reversed() {
            let side: CGFloat = 214 - CGFloat(i) * 24
            let fit = min(side / CGFloat(images[i].width), side / CGFloat(images[i].height))
            let w = CGFloat(images[i].width) * fit, h = CGFloat(images[i].height) * fit
            let top: CGFloat = 226 + CGFloat(i) * 15 - CGFloat(count - 1) * 4
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 7, color: CGColor(gray: 0, alpha: 0.35))
            ctx.draw(images[i], in: CGRect(x: 128 - w / 2, y: max(top - h, 8), width: w, height: h))
        }
    }
}

enum Trash {
    static let path = NSHomeDirectory() + "/.Trash"

    /// 废纸篓里有多少项。列出内容需要“完全磁盘访问权限”，但文件夹自身的信息里就有数量，不需要权限。
    static func count(_ path: String = path) -> Int {
        var s = stat()
        guard stat(path, &s) == 0 else { return 0 }
        let entries = Int(s.st_nlink) - 2
        return max(0, entries - (lstat(path + "/.DS_Store", &s) == 0 ? 1 : 0))
    }

    /// 画多少个纸团：前面涨得快，后面涨得慢
    static func balls(_ count: Int) -> Int {
        let steps: [(Int, Int)] = [(0, 0), (1, 2), (4, 5), (5, 7), (19, 13), (20, 14), (49, 23), (50, 24), (99, 31), (100, 33), (250, 38)]
        guard let next = steps.firstIndex(where: { $0.0 >= count }) else { return 38 }
        if next == 0 { return 0 }
        let (a, b) = (steps[next - 1], steps[next])
        return a.1 + (b.1 - a.1) * (count - a.0) / (b.0 - a.0)
    }

    private static var images: [String: CGImage] = [:]
    /// 系统的空桶图片有深浅两种，所以分开缓存
    static func image(_ count: Int, _ appearance: NSAppearance) -> CGImage? {
        let n = balls(count), key = "\(n)|\(appearance.bestMatch(from: [.aqua, .darkAqua])?.rawValue ?? "")"
        if let image = images[key] { return image }
        var image: CGImage?
        appearance.performAsCurrentDrawingAppearance { image = draw(n) }
        images[key] = image
        return image
    }

    private struct Random { // 固定的随机数，让每次画出来都一样
        var s: UInt64
        mutating func next(_ r: ClosedRange<CGFloat>) -> CGFloat {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return r.lowerBound + (r.upperBound - r.lowerBound) * CGFloat((s >> 33) % 10000) / 10000
        }
    }

    private static func draw(_ n: Int) -> CGImage? {
        var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
        guard let bin = NSImage(named: NSImage.trashEmptyName)?.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let full = CGRect(x: 0, y: 0, width: 256, height: 256)
        return drawImage { ctx in
            ctx.draw(bin, in: full)
            guard n > 0 else { return }
            // 桶口以下隔着桶壁看，桶口以上直接露出来
            let rim: CGFloat = 200
            let body = CGMutablePath()
            body.addLines(between: [CGPoint(x: 44, y: rim), CGPoint(x: 212, y: rim), CGPoint(x: 190, y: 34), CGPoint(x: 176, y: 24), CGPoint(x: 80, y: 24), CGPoint(x: 66, y: 34)])
            body.closeSubpath()
            ctx.saveGState()
            ctx.addPath(body); ctx.clip()
            papers(ctx, n)
            ctx.setAlpha(0.42)
            ctx.draw(bin, in: full)
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 36, y: rim, width: 184, height: 56))
            papers(ctx, n)
            ctx.restoreGState()
        }
    }

    private static func papers(_ ctx: CGContext, _ n: Int) {
        var random = Random(s: 11)
        let tints: [CGColor] = [CGColor(gray: 0.97, alpha: 1), CGColor(gray: 0.9, alpha: 1), CGColor(red: 1, green: 0.9, blue: 0.6, alpha: 1),
                                CGColor(gray: 0.94, alpha: 1), CGColor(red: 0.62, green: 0.8, blue: 0.99, alpha: 1), CGColor(gray: 1, alpha: 1), CGColor(red: 1, green: 0.78, blue: 0.7, alpha: 1)]
        for i in 0..<n {
            let row = CGFloat(i / 5), col = CGFloat((row < 7 ? [2, 0, 4, 1, 3] : [2, 1, 3, 0, 4])[i % 5])
            let half = 44 + row * 3.6 - max(0, row - 6) * 9          // 桶越往上越宽，满出来的部分堆成尖
            let c = CGPoint(x: 128 + (col / 2 - 1) * half + (Int(row) % 2 == 0 ? -4 : 5) + random.next(-6...6), y: 48 + row * 25 + random.next(-5...5))
            let r = random.next(19...24)
            let turn = random.next(0...6)
            let edge = (0..<10).map { k -> CGPoint in
                let a = turn + CGFloat(k) / 10 * 2 * .pi, d = r * random.next(0.8...1.12)
                return CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
            }
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: CGColor(gray: 0, alpha: 0.45))
            ctx.addLines(between: edge); ctx.closePath()
            ctx.setFillColor(tints[(i * 3 + i / 5) % tints.count]); ctx.fillPath()
            ctx.restoreGState()
            let fold = CGPoint(x: c.x + random.next(-6...6), y: c.y + random.next(-6...6))
            for k in 0..<10 {                                          // 折痕：每个面深浅不同
                ctx.addLines(between: [fold, edge[k], edge[(k + 1) % 10]]); ctx.closePath()
                ctx.setFillColor(CGColor(gray: 0, alpha: random.next(0...0.26))); ctx.fillPath()
            }
        }
    }

    /// 由访达清倒。先临时关掉访达自己的确认（MiniDock 已经问过），结束后恢复原来的设置。
    static let emptyScript = """
    with timeout of 3600 seconds
        tell application "Finder"
            set old to warns before emptying of trash
            try
                set warns before emptying of trash to false
                empty trash
                set warns before emptying of trash to old
            on error m number n
                set warns before emptying of trash to old
                error m number n
            end try
        end tell
    end timeout
    """

    /// 完成后在主线程返回错误信息，成功为 nil
    static func empty(_ done: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", emptyScript]
            p.standardError = pipe
            p.standardOutput = FileHandle.nullDevice
            var message: String?
            do {
                try p.run()
                let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                p.waitUntilExit()
                if p.terminationStatus != 0 { message = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            } catch { message = error.localizedDescription }
            DispatchQueue.main.async { done(message) }
        }
    }
}

/// 把文件拖到文件夹上时的移动和拷贝。任何情况下都不直接覆盖或删除已有的文件。
enum FileOps {
    enum Conflict { case keepBoth, replace, skip }
    private(set) static var active = 0          // 正在进行的操作数，退出前要等它们完成
    static var onFinish: (() -> Void)?

    private static func real(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
    private static func parent(_ url: URL) -> String { real(url.deletingLastPathComponent()) }
    private static func contains(_ folder: String, _ path: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }
    private static func exists(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        func volume(_ u: URL) -> NSObject? { (try? u.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject }
        guard let x = volume(a), let y = volume(b) else { return false }
        return x.isEqual(y)
    }

    /// 和访达一样：同一磁盘移动，不同磁盘拷贝。按住 ⌥ 或 ⌘ 时系统会缩小 mask，只剩拷贝或移动。
    static func copies(_ mask: NSDragOperation, _ urls: [URL], to folder: URL) -> Bool? {
        let canMove = !mask.isDisjoint(with: [.move, .generic]), canCopy = mask.contains(.copy)
        if !canMove { return canCopy ? true : nil }
        return canCopy ? !urls.allSatisfy { sameVolume($0, folder) } : false
    }

    /// 目标里有同名文件、需要问用户的
    static func conflicts(_ urls: [URL], in folder: URL) -> [String] {
        urls.filter { parent($0) != real(folder) && exists(folder.appendingPathComponent($0.lastPathComponent)) }.map(\.lastPathComponent)
    }

    static func freeName(_ name: String, in folder: URL, isFolder: Bool) -> URL {
        let ext = isFolder ? "" : (name as NSString).pathExtension, base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let url = folder.appendingPathComponent("\(base) \(n)" + (ext.isEmpty ? "" : ".\(ext)"))
            if !exists(url) { return url }
            n += 1
        }
    }

    /// 返回失败的说明
    static func run(_ urls: [URL], to folder: URL, copy: Bool, conflict: Conflict) -> [String] {
        let fm = FileManager.default, dest = real(folder)
        var errors: [String] = []
        for url in urls {
            let name = url.lastPathComponent, here = parent(url) == dest
            if here && !copy { continue }
            if contains(real(url), dest) {
                errors.append(L("“\(name)” can’t be put inside itself.", "不能把“\(name)”放进它自己里面。")); continue
            }
            var target = folder.appendingPathComponent(name), replaced: NSURL?
            do {
                if exists(target) {
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    // 同名的那个正好包含要移动的文件时，替换会连它一起拿走，所以只能都保留
                    if here || conflict == .keepBoth || contains(real(target), real(url)) {
                        target = freeName(name, in: folder, isFolder: values?.isDirectory == true && values?.isPackage != true)
                    } else if conflict == .skip { continue }
                    else { try fm.trashItem(at: target, resultingItemURL: &replaced) }     // 被替换的放进废纸篓，还能找回
                }
                do { copy ? try fm.copyItem(at: url, to: target) : try fm.moveItem(at: url, to: target) } catch {
                    if let old = replaced as URL?, !exists(target) { try? fm.moveItem(at: old, to: target) }
                    throw error
                }
            } catch { errors.append(error.localizedDescription) }
        }
        return errors
    }

    static func start(_ urls: [URL], to folder: URL, copy: Bool, conflict: Conflict, done: @escaping ([String]) -> Void) {
        active += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let errors = run(urls, to: folder, copy: copy, conflict: conflict)
            DispatchQueue.main.async { active -= 1; done(errors); if active == 0 { onFinish?() } }
        }
    }

    /// 能不能扔进废纸篓：磁盘和个人文件夹不行
    static func canTrash(_ urls: [URL]) -> Bool {
        !urls.isEmpty && urls.allSatisfy { real($0) != NSHomeDirectory() && (try? $0.resourceValues(forKeys: [.isVolumeKey]))?.isVolume != true }
    }
}
