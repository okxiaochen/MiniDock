import AppKit
import SwiftUI

/// 自动整理用的类别。先查对照表，再看 App 自带的分类，都没有就不猜。
enum Category: String, CaseIterable, Codable {
    case dev, ai, chat, web, work, design, media, games, life, tools

    var title: String {
        switch self {
        case .dev: return L("Development", "开发")
        case .ai: return "AI"
        case .chat: return L("Communication", "沟通")
        case .web: return L("Browsers", "浏览器")
        case .work: return L("Productivity", "办公")
        case .design: return L("Photos & Design", "图像与设计")
        case .media: return L("Music & Video", "影音")
        case .games: return L("Games", "游戏")
        case .life: return L("Life & Reference", "生活与阅读")
        case .tools: return L("Utilities", "工具")
        }
    }

    /// 折叠区叫这些名字时，就当成这一类，不再新建
    private var names: [String] {
        switch self {
        case .dev: return ["development", "dev", "developer", "developer tools", "code", "coding", "programming", "开发", "开发工具", "编程", "代码"]
        case .ai: return ["ai", "ai tools", "人工智能", "ai 工具", "ai工具"]
        case .chat: return ["communication", "chat", "social", "messaging", "messages", "沟通", "聊天", "社交", "通讯"]
        case .web: return ["browsers", "browser", "web", "internet", "浏览器", "上网"]
        case .work: return ["productivity", "work", "office", "办公", "效率", "工作"]
        case .design: return ["photos & design", "design", "photos", "photo", "graphics", "图像与设计", "设计", "图像", "图片", "照片"]
        case .media: return ["music & video", "media", "entertainment", "music", "video", "影音", "音乐", "视频", "娱乐", "媒体"]
        case .games: return ["games", "game", "gaming", "游戏"]
        case .life: return ["life & reference", "life", "lifestyle", "reading", "reference", "生活与阅读", "生活", "阅读", "学习"]
        case .tools: return ["utilities", "utility", "tools", "system", "工具", "实用工具", "系统"]
        }
    }

    init?(folderName: String) {
        let name = folderName.trimmingCharacters(in: .whitespaces).lowercased()
        guard let found = Self.allCases.first(where: { $0.names.contains(name) }) else { return nil }
        self = found
    }

    /// App 在 Info.plist 里声明的分类
    init?(declared: String) {
        let type = declared.replacingOccurrences(of: "public.app-category.", with: "")
        switch type {
        case "developer-tools": self = .dev
        case "social-networking": self = .chat
        case "productivity", "business": self = .work
        case "graphics-design", "photography": self = .design
        case "music", "video", "entertainment": self = .media
        case "utilities": self = .tools
        case "books", "education", "finance", "food-and-drink", "healthcare-fitness", "lifestyle", "medical", "navigation",
             "news", "reference", "shopping", "sports", "travel", "weather": self = .life
        default:
            guard type == "games" || type.hasSuffix("-games") else { return nil }
            self = .games
        }
    }

    /// 常见 App 的对照表。末尾带 * 的按开头匹配。
    /// 只收自带分类缺失或不合适的，以及最常用的，其余靠 App 自带的分类。
    private static let table: [(Category, String)] = [
        (.dev, """
            com.microsoft.VSCode com.microsoft.VSCodeInsiders com.todesktop.230313mzl4w4u92 dev.zed.Zed com.sublimetext.* com.jetbrains.* com.google.android.studio
            com.apple.dt.* com.apple.Terminal com.googlecode.iterm2 dev.warp.* com.mitchellh.ghostty net.kovidgoyal.kitty org.alacritty com.github.wez.wezterm co.zeit.hyper
            com.github.GitHubClient com.DanPristupov.Fork com.fournova.* com.torusknot.SourceTreeNotMAS com.axosoft.gitkraken com.postmanlabs.mac com.apidog.app com.insomnia.app com.usebruno.app com.luckymarmot.Paw
            com.docker.docker dev.kdrag0n.MacVirt dev.orbstack.* com.mongodb.compass com.redis.RedisInsight com.navicat.* com.tinyapp.TablePlus net.sourceforge.sqlitebrowser com.sequel-ace.sequel-ace org.jkiss.dbeaver.*
            com.termius-dmg.mac com.proxyman.NSProxy com.charlesproxy.charles org.vim.MacVim org.gnu.Emacs com.neovide.neovide de.beyondco.herd SwitchHosts com.apple.ScriptEditor2
            """),
        (.ai, """
            com.openai.* com.anthropic.* ai.perplexity.* com.google.GeminiMacOS com.electron.ollama com.lmstudio.* ai.elementlabs.lmstudio com.quora.poe.electron com.microsoft.copilot-mac com.deepseek.*
            """),
        (.chat, """
            com.apple.MobileSMS com.apple.FaceTime com.apple.mail com.apple.mobilephone com.microsoft.Outlook com.microsoft.teams com.microsoft.teams2 com.tinyspeck.slackmacgap com.hnc.Discord us.zoom.xos
            com.tencent.xinWeChat com.tencent.qq com.tencent.WeWorkMac com.tencent.meeting com.alibaba.DingTalkMac com.larksuite.larkApp com.electron.lark com.bytedance.macos.feishu
            ru.keepcoder.Telegram org.telegram.desktop net.whatsapp.WhatsApp org.whispersystems.signal-desktop com.facebook.archon jp.naver.line.mac com.skype.skype com.readdle.smartemail-Mac com.superhuman.electron it.bloop.airmail2 org.mozilla.thunderbird com.automattic.beeper.desktop
            """),
        (.web, """
            com.apple.Safari com.apple.SafariTechnologyPreview com.google.Chrome com.google.Chrome.beta com.google.Chrome.canary org.chromium.Chromium org.mozilla.firefox org.mozilla.firefoxdeveloperedition com.microsoft.edgemac
            company.thebrowser.Browser company.thebrowser.dia com.brave.Browser com.vivaldi.Vivaldi com.operasoftware.Opera com.kagi.kagimacOS app.zen-browser.zen org.torproject.torbrowser com.quark.desktop
            """),
        (.work, """
            com.apple.iCal com.apple.Notes com.apple.reminders com.apple.freeform com.apple.iWork.* com.microsoft.Word com.microsoft.Excel com.microsoft.Powerpoint com.microsoft.onenote.mac org.libreoffice.script com.kingsoft.wpsoffice.*
            notion.id notion.mail.id com.cron.electron md.obsidian com.electron.logseq com.linear com.todoist.mac.Todoist com.culturedcode.ThingsMac com.omnigroup.* com.TickTick.task.mac com.flexibits.fantastical2.mac net.shinyfrog.bear com.evernote.Evernote com.google.drivefs.shortcuts.* com.adobe.Reader com.adobe.Acrobat.Pro
            """),
        (.design, """
            com.figma.Desktop com.bohemiancoding.sketch3 com.apple.Photos com.apple.PhotoBooth com.adobe.Photoshop com.adobe.illustrator com.adobe.LightroomClassicCC* com.adobe.lightroomCC com.adobe.InDesign com.seriflabs.* com.pixelmatorteam.* com.canva.CanvaDesktop org.blenderfoundation.blender co.bergen.Darkroom
            """),
        (.media, """
            com.apple.Music com.apple.TV com.apple.podcasts com.apple.QuickTimePlayerX com.spotify.client com.netease.163music com.tencent.QQMusicMac com.colliderli.iina org.videolan.vlc com.movist.MovistPro com.firecore.infuse tv.plex.* com.obsproject.obs-studio com.apple.FinalCut com.apple.iMovieApp com.apple.logic10 com.apple.garageband10 com.bilibili.* com.embyapp.embymediaserver
            """),
        (.games, "com.valvesoftware.steam com.epicgames.EpicGamesLauncher com.apple.games com.apple.Chess net.battle.app com.gog.galaxy com.mojang.minecraftlauncher"),
        (.life, "com.apple.iBooksX com.apple.Maps com.apple.news com.apple.stocks com.apple.weather com.apple.Home com.apple.findmy com.apple.Dictionary com.apple.journal com.amazon.Lassen com.tencent.weread"),
        (.tools, """
            com.1password.* com.bitwarden.desktop com.agilebits.* com.carriez.rustdesk com.teamviewer.TeamViewer com.microsoft.rdc.macos com.apple.ScreenSharing com.apple.ScreenContinuity com.apple.Passwords com.apple.Preview com.apple.calculator com.apple.clock com.apple.DiskUtility com.apple.AppStore com.apple.systempreferences com.apple.VoiceMemos
            com.raycast.macos com.runningwithcrayons.Alfred com.google.drivefs com.getdropbox.dropbox com.surfshark.* com.transocks.* io.github.clash-verge-rev.* com.nssurge.* org.qbittorrent.qBittorrent com.alibaba.quark.clouddrive com.alicloud.smartdrive com.baidu.BaiduNetdisk-mac com.vmware.fusion com.parallels.desktop.console com.depthpicture.PixPin com.cleanshot.* com.wulkano.kap
            """),
    ]
    private static let known: (exact: [String: Category], prefixes: [(String, Category)]) = {
        var exact: [String: Category] = [:], prefixes: [(String, Category)] = []
        for (category, text) in table {
            for id in text.split(whereSeparator: \.isWhitespace) {
                if id.hasSuffix("*") { prefixes.append((id.dropLast().lowercased(), category)) } else { exact[id.lowercased()] = category }
            }
        }
        return (exact, prefixes)
    }()

    static func of(_ id: String, url: URL?) -> Category? {
        let key = id.lowercased()
        if let found = known.exact[key] ?? known.prefixes.first(where: { key.hasPrefix($0.0) })?.1 { return found }
        guard let url, let declared = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String else { return nil }
        return Category(declared: declared)
    }
}

/// 整理时放到哪里：已有的折叠区，或按类别新建一个
enum SortTarget: Hashable {
    case folder(String), new(Category)
    case named(String)          // AI 起的新名字
}

struct SortRow: Identifiable {
    enum Place { case loose, pinned, foldered }     // 还没归类、固定在 Dock 上、已经在自己建的折叠区里
    let id: String
    let place: Place
    var target: SortTarget?     // nil 表示判断不了
    var on: Bool
}

/// 上一次整理做了什么，用来撤销
struct SortRecord: Codable {
    var apps: [String]              // 整理前固定的 App
    var folders: [Folder]           // 整理前的折叠区
    var moved: [String: String]     // App → 放进的折叠区
    var created: [String]           // 新建的折叠区
}

extension Config {
    /// 已有的折叠区里哪个对应这个类别：先看名字，再看里面的 App 是不是多半属于这一类
    func folder(for category: Category, categoryOf: (String) -> Category?) -> String? {
        let own = folders.filter { !$0.isDefault }
        if let named = own.first(where: { Category(folderName: $0.name) == category }) { return named.id }
        return own.first { f in
            Category(folderName: f.name) == nil && f.apps.count > 1 && f.apps.filter { categoryOf($0) == category }.count * 2 > f.apps.count
        }?.id
    }

    mutating func detach(_ id: String) {
        apps.removeAll { $0 == id }
        for i in folders.indices { folders[i].apps.removeAll { $0 == id } }
    }

    /// 把 App 放进对应的折叠区，需要时新建
    mutating func sort(_ moves: [(id: String, target: SortTarget)]) -> SortRecord {
        var record = SortRecord(apps: apps, folders: folders, moved: [:], created: [])
        var made: [String: String] = [:]
        for (id, target) in moves {
            let folderID: String
            switch target {
            case .folder(let existing): folderID = existing
            case .new, .named:
                let name: String
                if case .new(let category) = target { name = category.title } else if case .named(let given) = target { name = given } else { continue }
                if let ready = made[name.lowercased()] { folderID = ready } else {
                    folderID = UUID().uuidString
                    made[name.lowercased()] = folderID
                    record.created.append(folderID)
                    folders.insert(Folder(id: folderID, name: name, apps: []), at: folders.firstIndex { $0.isDefault } ?? folders.count)
                }
            }
            guard folders.contains(where: { $0.id == folderID }) else { continue }
            detach(id)
            if let i = folders.firstIndex(where: { $0.id == folderID }) { folders[i].apps.append(id) }
            record.moved[id] = folderID
        }
        return record
    }

    /// 撤销整理。整理之后又手动移动过的 App 不动。
    mutating func undo(_ record: SortRecord) {
        let mine = Set(record.moved.filter { id, folder in folders.first { $0.id == folder }?.apps.contains(id) ?? false }.keys)
        for id in mine { detach(id) }
        for (i, id) in record.apps.enumerated() where mine.contains(id) {       // 放回原来的前一个 App 后面
            let before = record.apps[..<i].last { apps.contains($0) }
            apps.insert(id, at: before.flatMap { b in apps.firstIndex(of: b) }.map { $0 + 1 } ?? 0)
        }
        for old in record.folders {
            guard let i = folders.firstIndex(where: { $0.id == old.id }) else { continue }
            folders[i].apps += old.apps.filter { mine.contains($0) }
        }
        let placed = Set(apps + folders.flatMap(\.apps))
        keepUnsorted += mine.filter { !placed.contains($0) && !keepUnsorted.contains($0) }.sorted()
        folders.removeAll { record.created.contains($0.id) && $0.apps.isEmpty }
    }
}

// MARK: 确认窗口

struct SortView: View {
    @ObservedObject var store: Store
    @State var rows: [SortRow]
    @State private var byAI = false
    @State private var other: [SortRow] = []     // 没显示的那一种推荐，切换回来时还在
    @State private var auto: Bool
    @State private var wish = ""
    @State private var note: (text: String, bad: Bool)?
    @State private var asking: ClaudeCode?
    private let tool = ClaudeCode.find()
    static var pasteboard = NSPasteboard.general        // 测试时可替换
    let close: () -> Void

    init(store: Store, close: @escaping () -> Void) {
        self.store = store
        self.close = close
        _rows = State(initialValue: store.sortSuggestions())
        _auto = State(initialValue: store.config.autoSort)
    }

    private var chosen: [(id: String, target: SortTarget)] { rows.compactMap { r in r.on ? r.target.map { (r.id, $0) } : nil } }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker(L("Suggestions from", "推荐方式"), selection: Binding(get: { byAI }, set: { if $0 != byAI { byAI = $0; swap(&rows, &other) } })) {
                        Text(L("Built In", "内置推荐")).tag(false)
                        Text(L("AI", "AI 推荐")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    if !byAI {
                        Text(L("Based on what each app is for. Worked out on your Mac, with nothing sent anywhere.", "按 App 的用途来分，在本机完成，不发送任何内容。")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if byAI { aiSection }
                if rows.isEmpty && !byAI {
                    Text(L("Everything is already in a folder.", "所有 App 都已经归类了。")).foregroundStyle(.secondary)
                }
                section(.loose, L("Not in a folder yet", "还没归类的"), nil)
                section(.foldered, L("Move to another folder", "换一个折叠区"), nil)
                section(.pinned, L("Kept in the Dock", "固定在 Dock 上的"),
                        L("Apps in a folder show only while they’re running. Select the ones you don’t need in the Dock all the time.", "放进折叠区的 App，只在运行时才显示。勾选不需要一直放在 Dock 上的就行。"))
                Section {
                    Toggle(isOn: $auto) {
                        Text(L("Sort new apps automatically", "新 App 自动归类"))
                        Text(L("When you open an app for the first time, it goes to its folder. Apps you’ve placed yourself stay put.", "第一次打开的 App 直接进对应的折叠区。你自己放好的不会动。"))
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(asking != nil)
            HStack {
                Spacer()
                Button(L("Cancel", "取消"), action: close).keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? L("Done", "完成") : L("Organize \(chosen.count)", "整理 \(chosen.count) 个")) {
                    store.sort(chosen, declined: rows.filter { !$0.on && $0.place == .loose }.map(\.id))
                    if auto != store.config.autoSort { store.setAutoSort(auto) }
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(asking != nil)
            }
            .overlay(alignment: .leading) {
                if let asking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("Asking Claude Code…", "正在问 Claude Code…")).foregroundStyle(.secondary)
                        Button(L("Stop", "停止")) { asking.cancel() }.buttonStyle(.link)
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 480, height: 620)
        .onDisappear { asking?.cancel() }
    }

    // MARK: AI 建议

    private var aiSection: some View {
        Section {
            TextField("", text: $wish, prompt: Text(L("Your request (optional), e.g. split work and personal", "你的要求（可以不写），例如：按工作和个人分")))
                .labelsHidden().textFieldStyle(.roundedBorder)
                .accessibilityLabel(L("Your request", "你的要求"))
            HStack {
                if let tool { Button(L("Ask Claude Code", "问 Claude Code")) { ask(tool) } }
                Button(L("Copy for AI", "复制给 AI"), action: copy)
                Button(L("Paste Answer", "粘贴 AI 的回答"), action: paste)
            }
            if let note { Text(note.text).font(.callout).foregroundStyle(note.bad ? Color.red : Color.secondary).textSelection(.enabled) }
        } footer: {
            Text(L("Copy for AI works with any AI app or website: paste it there, copy the answer, then come back and click Paste Answer.", "“复制给 AI”适用于任何 AI 客户端或网页：粘贴过去发送，拷贝它的回答，再回来点“粘贴 AI 的回答”。"))
                .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var prompt: String {
        AISort.prompt(store.appsForAI(), folders: store.config.folders.filter { !$0.isDefault }.map(\.title), wish: wish)
    }

    private func copy() {
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(prompt, forType: .string)
        note = (L("Copied, including the names of your apps and folders. Paste it into your AI.", "已拷贝，里面有你的 App 和折叠区名称。粘贴到你用的 AI 里发送。"), false)
    }

    private func paste() {
        guard let text = Self.pasteboard.string(forType: .string) else {
            note = (L("The clipboard has no text. Copy the AI’s answer first.", "剪贴板里没有文字，先拷贝 AI 的回答。"), true)
            return
        }
        apply(text)
    }

    private func ask(_ tool: URL) {
        let key = "claudeCodeConsent"
        if !UserDefaults.standard.bool(forKey: key) {
            let alert = NSAlert()
            alert.messageText = L("Send your app list to Claude?", "把 App 名单发给 Claude？")
            alert.informativeText = L("MiniDock runs Claude Code on this Mac with your account. It sends the names and IDs of the apps in your Dock, your folder names and your request to Anthropic, or to the provider you set up. It counts toward your usage.\n\nClaude Code can only answer here. It can’t read files or run commands.", "MiniDock 会用你的账号运行这台 Mac 上的 Claude Code，把 Dock 里 App 的名称和标识、折叠区名称和你写的要求发给 Anthropic（或你设置的服务商），会占用你的用量。\n\n这里只让 Claude Code 回答问题，它不能读取文件，也不能运行命令。")
            alert.addButton(withTitle: L("Send", "发送"))
            alert.addButton(withTitle: L("Cancel", "取消"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            UserDefaults.standard.set(true, forKey: key)
        }
        note = nil
        let claude = ClaudeCode()
        asking = claude
        claude.ask(prompt, tool: tool) { result in
            asking = nil
            switch result {
            case .success(let text): apply(text)
            case .failure(.cancelled): break
            case .failure(.login): note = (L("Claude Code isn’t signed in. Open Terminal, run claude, sign in, then try again.", "Claude Code 没有登录，或登录已过期。打开终端，运行 claude 登录后再试。"), true)
            case .failure(.timeout): note = (L("Claude Code took too long. Try again, or use Copy for AI.", "Claude Code 太久没有回应。可以再试一次，或用“复制给 AI”。"), true)
            case .failure(.other(let why)): note = (why, true)
            }
        }
    }

    private func apply(_ text: String) {
        guard let (new, count) = store.sortRows(answer: text, asked: !wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) else {
            note = (L("No suggestions found in that text. Copy the AI’s whole answer and try again.", "没有从里面找到建议。把 AI 的回答完整拷贝一次再试。"), true)
            return
        }
        rows = new
        let moves = new.filter { $0.target != nil }.count, settled = max(count - moves, 0)
        if moves == 0 { note = (L("No changes suggested. The AI would leave your apps where they are.", "没有要改的，AI 认为现在这样放就很合适。"), false) }
        else if settled == 0 { note = (L("Suggestions for \(moves) apps. Check them below.", "有 \(moves) 个 App 的建议，在下面看看对不对。"), false) }
        else { note = (L("Suggestions for \(moves) apps. Another \(settled) can stay where they are.", "有 \(moves) 个 App 的建议，在下面看看对不对。另外 \(settled) 个不用动。"), false) }
    }

    // MARK: 列表

    @ViewBuilder private func section(_ place: SortRow.Place, _ title: String, _ note: String?) -> some View {
        let some = rows.filter { $0.place == place }
        if !some.isEmpty {
            let usable = some.filter { $0.target != nil }
            let all = !usable.isEmpty && usable.allSatisfy(\.on)
            Section {
                ForEach($rows) { $row in if row.place == place { line($row) } }
            } header: {
                HStack {
                    Text(title)
                    Spacer()
                    Button(all ? L("Select None", "全不选") : L("Select All", "全选")) {
                        for i in rows.indices where rows[i].place == place && rows[i].target != nil { rows[i].on = !all }
                    }
                    .buttonStyle(.link).font(.callout)
                }
            } footer: {
                if let note { Text(note).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }

    /// AI 起的新名字，去掉重复的
    private var newNames: [String] {
        var seen: Set<String> = []
        return rows.compactMap { if case .named(let n)? = $0.target { return n } else { return nil } }.filter { seen.insert($0).inserted }
    }

    private func line(_ row: Binding<SortRow>) -> some View {
        let id = row.wrappedValue.id, name = store.info(id)?.name ?? id
        return HStack(spacing: 8) {
            Toggle(name, isOn: row.on).toggleStyle(.checkbox).labelsHidden().disabled(row.wrappedValue.target == nil)
            if let icon = store.icon(id) { Image(decorative: icon, scale: 1).resizable().frame(width: 22, height: 22) }
            Text(name).lineLimit(1)
            Spacer()
            Picker(L("Folder", "折叠区"), selection: Binding(get: { row.wrappedValue.target }, set: { row.wrappedValue.target = $0; row.wrappedValue.on = $0 != nil })) {
                if row.wrappedValue.target == nil { Text(L("Choose…", "选择…")).tag(SortTarget?.none) }
                ForEach(store.config.folders.filter { !$0.isDefault }) { Text($0.title).tag(SortTarget?.some(.folder($0.id))) }
                Divider()
                ForEach(newNames, id: \.self) { Text(L("New: \($0)", "新建：\($0)")).tag(SortTarget?.some(.named($0))) }
                ForEach(store.newCategories, id: \.self) { Text(L("New: \($0.title)", "新建：\($0.title)")).tag(SortTarget?.some(.new($0))) }
            }
            .labelsHidden().fixedSize()
        }
    }
}
