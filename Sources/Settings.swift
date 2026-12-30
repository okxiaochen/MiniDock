import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var store: Store
    let actions: AppDelegate
    @State private var login = LoginItem.enabled

    var body: some View {
        Form {
            Section("外观") {
                Toggle("自动隐藏", isOn: $store.config.autoHide)
                LabeledContent("图标大小") { Slider(value: $store.config.iconSize, in: 32...80) }
                Toggle("鼠标经过时放大", isOn: $store.config.magnify)
                if store.config.magnify {
                    LabeledContent("放大程度") { Slider(value: $store.config.magnification, in: 1.2...2.4) }
                }
            }
            Section("系统") {
                Toggle(isOn: Binding(get: { store.config.hideSystemDock }, set: { actions.setHideSystemDock($0) })) {
                    Text("隐藏系统 Dock")
                    Text("关闭开关或退出 MiniDock 时，会恢复原来的设置")
                }
                Toggle("登录时启动", isOn: Binding(get: { login }, set: { actions.setLogin($0); login = LoginItem.enabled }))
            }
            Section {
                ForEach($store.config.folders) { $folder in FolderRow(store: store, folder: $folder) }
                Button("新建折叠区…") { actions.promptNewFolder() }
            } header: {
                Text("折叠区")
            } footer: {
                Text("App 打开后会自动出现在所属的折叠区；里面没有正在运行的 App 时，折叠区会隐藏。").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
    }
}

struct FolderRow: View {
    @ObservedObject var store: Store
    @Binding var folder: Folder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("名称", text: $folder.name).labelsHidden().textFieldStyle(.roundedBorder)
                if !folder.isDefault {
                    Button("添加 App…", action: addApps)
                    Button(role: .destructive) { store.deleteFolder(folder.id) } label: { Image(systemName: "trash") }
                        .help("删除折叠区，里面的 App 会回到“更多”")
                }
            }
            if folder.isDefault {
                Text("收留所有没有归类的 App").font(.caption).foregroundStyle(.secondary)
            } else if folder.apps.isEmpty {
                Text("还没有 App。可以在这里添加，或把图标拖进去。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(folder.apps, id: \.self) { id in
                    HStack(spacing: 6) {
                        if let icon = store.icon(id) { Image(decorative: icon, scale: 1).resizable().frame(width: 20, height: 20) }
                        Text(store.info(id)?.name ?? id)
                        Spacer()
                        Button { store.unassign(id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("移出折叠区")
                    }
                }
            }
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
