import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var store: Store
    @ObservedObject var updater: Updater
    let actions: AppDelegate
    @State private var login = LoginItem.enabled
    @State private var fullBadges = Badges.canReadSystemDock
    private let permissionPoll = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section(L("Appearance", "外观")) {
                Toggle(L("Automatically hide and show", "自动隐藏"), isOn: $store.config.autoHide)
                if store.config.autoHide { revealSlider }
                sizeSlider(L("Icon size", "图标大小"), $store.config.iconSize, 32...80)
                Toggle(L("Enlarge icons on hover", "鼠标经过时放大图标"), isOn: $store.config.magnify)
                if store.config.magnify {
                    sizeSlider(L("Size when enlarged", "放大到多大"), $store.config.magnification, 1.2...2.4)
                }
                Toggle(L("Show a divider before folders", "在折叠区前显示分界线"), isOn: $store.config.showDivider)
            }
            Section(L("System", "系统")) {
                Toggle(isOn: Binding(get: { store.config.hideSystemDock }, set: { actions.setHideSystemDock($0) })) {
                    Text(L("Hide the system Dock", "隐藏系统 Dock"))
                    Text(L("Your original Dock settings come back when you turn this off or quit MiniDock", "关闭开关或退出 MiniDock 时，会恢复原来的设置"))
                }
                Toggle(L("Open at login", "登录时启动"), isOn: Binding(get: { login }, set: { actions.setLogin($0); login = LoginItem.enabled }))
                LabeledContent {
                    if fullBadges { Text(L("On", "已开启")) } else { Button(L("Allow…", "允许…")) { actions.explainBadgeAccess() } }
                } label: {
                    Text(L("Badges for Messages and similar apps", "显示“信息”等 App 的角标"))
                    Text(fullBadges
                        ? L("Uses Accessibility permission only to read badges from the system Dock. To stop, turn MiniDock off in System Settings → Privacy & Security → Accessibility.", "辅助功能权限只用来读取系统 Dock 上的角标。想停用，到“系统设置 → 隐私与安全性 → 辅助功能”里关掉 MiniDock。")
                        : L("Needs Accessibility permission, used only to read badges from the system Dock", "需要辅助功能权限，只用来读取系统 Dock 上的角标"))
                }
                .onReceive(permissionPoll) { _ in fullBadges = Badges.canReadSystemDock }
            }
            Section {
                Picker(L("New apps appear in", "新打开的 App 出现在"), selection: $store.config.newAppsInDock) {
                    Text(store.folder(Folder.defaultID)?.title ?? L("More", "更多")).tag(false)
                    Text("Dock").tag(true)
                }
                ForEach($store.config.folders) { $folder in FolderRow(store: store, folder: $folder) }
                HStack {
                    Button(L("New Folder…", "新建折叠区…")) { actions.promptNewFolder() }
                    Button(L("Organize Apps…", "自动整理…")) { actions.showSorter() }
                    if store.lastSort != nil { Button(L("Undo Organize", "撤销整理")) { store.undoSort() } }
                }
                Toggle(isOn: Binding(get: { store.config.autoSort }, set: { store.setAutoSort($0) })) {
                    Text(L("Sort new apps automatically", "新 App 自动归类"))
                    Text(L("Apps you open for the first time go to a folder that fits. Apps you’ve placed yourself stay put.", "第一次打开的 App 直接进对应的折叠区。你自己放好的不会动。"))
                }
            } header: {
                Text(L("Folders", "折叠区"))
            } footer: {
                Text(L("Apps appear in their folder when they open. A folder hides while none of its apps are running.", "App 打开后会自动出现在所属的折叠区；里面没有正在运行的 App 时，折叠区会隐藏。")).foregroundStyle(.secondary)
            }
            Section(L("Finder Folders and Trash", "访达文件夹和废纸篓")) {
                ForEach(store.config.places) { place in
                    HStack(spacing: 6) {
                        if let icon = store.placeIcon(place.path) { Image(decorative: icon, scale: 1).resizable().frame(width: 20, height: 20) }
                        Text(place.title)
                        Spacer()
                        Button { store.removePlace(place.path) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help(L("Remove from Dock", "从 Dock 中移除"))
                    }
                }
                Button(L("Add a Folder…", "添加文件夹…")) { actions.addPlaces() }
                Toggle(L("Show the Trash", "显示废纸篓"), isOn: $store.config.showTrash)
            }
            Section(L("Unused Apps", "很久没用的 App")) {
                Picker(selection: $store.config.idleDays) {
                    Text(L("Never", "不标记")).tag(0)
                    Text(L("1 day", "1 天")).tag(1)
                    Text(L("3 days", "3 天")).tag(3)
                    Text(L("1 week", "1 周")).tag(7)
                } label: {
                    Text(L("Mark apps not used for", "多久没用就标上月亮"))
                    Text(L("Marked apps show a moon. Nothing quits until you choose it.", "图标右下角会出现月亮，由你决定退出哪些"))
                }
                ForEach(store.config.idleIgnored, id: \.self) { id in
                    LabeledContent(L("Never mark \(store.info(id)?.name ?? id)", "不标记 \(store.info(id)?.name ?? id)")) {
                        Button { store.config.idleIgnored.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).help(L("Mark this app again", "恢复标记"))
                    }
                }
            }
            Section(L("Updates", "更新")) {
                LabeledContent {
                    if updater.available != nil {
                        Button(L("Update…", "更新…")) { actions.offerUpdate() }
                    } else {
                        Button(L("Check Now", "立即检查")) { Task { await updater.check() } }
                            .disabled(updater.state == .checking || updater.state == .installing)
                    }
                } label: {
                    Text("MiniDock \(updater.current.description)")
                    if let status { Text(status) }
                }
                Toggle(L("Check for updates automatically", "自动检查更新"), isOn: $updater.automatic)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
    }

    private var status: String? {
        switch updater.state {
        case .idle: return nil
        case .checking: return L("Checking…", "正在检查…")
        case .upToDate: return L("You have the latest version", "已经是最新版本")
        case .available(let release): return L("Version \(release.version) is available", "有新版本 \(release.version)")
        case .installing: return L("Downloading and installing…", "正在下载并安装…")
        case .failed(let reason): return reason
        }
    }

    private var revealSlider: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Image(systemName: "arrow.right.and.line.vertical.and.arrow.left").font(.system(size: 11)).foregroundStyle(.tertiary)
                Slider(value: $store.config.revealWidth, in: 0.2...1) { _ in actions.dock.previewReveal() }.labelsHidden()
                Image(systemName: "arrow.left.and.line.vertical.and.arrow.right").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .frame(width: 210)
            .onChange(of: store.config.revealWidth) { actions.dock.previewReveal() }
        } label: {
            Text(L("Area that shows the Dock", "唤出范围"))
            Text(L("Lights up as you adjust it", "调整时屏幕底边会高亮"))
        }
    }

    private func sizeSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Image(systemName: "app.fill").font(.system(size: 9)).foregroundStyle(.tertiary)
                Slider(value: value, in: range).labelsHidden()
                Image(systemName: "app.fill").font(.system(size: 16)).foregroundStyle(.tertiary)
            }
            .frame(width: 210)
        }
    }
}

/// 在设置里拖动 App 时用的类型。不用文本，免得拖进名称输入框或别的 App 里变成一串字
extension UTType { static let dockApp = UTType(exportedAs: "io.github.okxiaochen.minidock.app-id") }

struct FolderRow: View {
    @ObservedObject var store: Store
    @Binding var folder: Folder
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                if folder.isDefault {
                    Text(folder.title).fontWeight(.semibold)
                    Spacer()
                } else {
                    TextField(L("Name", "名称"), text: $folder.name).labelsHidden().textFieldStyle(.plain).fontWeight(.semibold)
                        .help(L("Click to rename", "点击改名"))
                }
                if !folder.isDefault || store.config.newAppsInDock {
                    Button(action: addApps) { Image(systemName: "plus") }.help(L("Add apps", "添加 App"))
                }
                if !folder.isDefault {
                    Button { store.deleteFolder(folder.id) } label: { Image(systemName: "trash") }
                        .help(L("Delete this folder. Its apps go back to More.", "删除折叠区，里面的 App 会回到“更多”"))
                }
            }
            .buttonStyle(.borderless)
            if folder.isDefault && !store.config.newAppsInDock {
                Text(L("Holds every running app that isn’t in another folder", "收留所有没有归类的 App")).font(.caption).foregroundStyle(.secondary)
            } else if folder.apps.isEmpty {
                Text(L("No apps yet. Add them here, or drag icons into the folder.", "还没有 App。可以在这里添加，或把图标拖进去。")).font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(folder.apps, id: \.self) { id in
                    HStack(spacing: 6) {
                        if let icon = store.icon(id) { Image(decorative: icon, scale: 1).resizable().frame(width: 20, height: 20) }
                        Text(store.info(id)?.name ?? id)
                        Spacer()
                        Button { store.unassign(id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help(L("Remove from folder", "移出折叠区"))
                    }
                    .contentShape(Rectangle())
                    .help(L("Drag to another folder", "拖到别的折叠区"))
                    .onDrag {
                        let item = NSItemProvider()
                        item.registerDataRepresentation(forTypeIdentifier: UTType.dockApp.identifier, visibility: .ownProcess) { $0(Data(id.utf8), nil); return nil }
                        return item
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(targeted ? 0.18 : 0)).padding(-6))
        .onDrop(of: [.dockApp], isTargeted: $targeted) { items in
            for item in items {
                _ = item.loadDataRepresentation(forTypeIdentifier: UTType.dockApp.identifier) { data, _ in
                    guard let id = data.map({ String(decoding: $0, as: UTF8.self) }) else { return }
                    DispatchQueue.main.async {
                        if !folder.apps.contains(id) { store.assign(id, to: folder.id) }
                    }
                }
            }
            return true
        }
    }

    private func addApps() {
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        guard open.runModal() == .OK else { return }
        for url in open.urls { if let id = Bundle(url: url)?.bundleIdentifier { store.assign(id, to: folder.id) } }
    }
}
