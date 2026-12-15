import AppKit
import ApplicationServices
import FinderSync
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum PrefKey {
    static let showMenuBarIcon = "showMenuBarIcon"
    static let menuBarIcon = "menuBarIcon"
}

enum MenuBarIcon: String, CaseIterable, Identifiable {
    case contextMenu = "ellipsis.circle"
    case list = "list.bullet"

    init?(rawValue: String) {
        switch rawValue {
        case Self.contextMenu.rawValue, "cursorarrow.rays", "contextualmenu.and.cursorarrow": self = .contextMenu
        case Self.list.rawValue: self = .list
        default: return nil
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .contextMenu: return "右键菜单"
        case .list: return "列表"
        }
    }
}

enum SettingsPage: String, Hashable, CaseIterable {
    case general, apps, folders, newFiles, commands, fileActions, menus

    var info: (title: String, symbol: String) {
        switch self {
        case .general: return ("通用", "gearshape")
        case .apps: return ("程序", "square.grid.2x2")
        case .folders: return ("文件夹", "folder")
        case .newFiles: return ("新建文件", "doc.badge.plus")
        case .commands: return ("命令", "apple.terminal")
        case .fileActions: return ("文件操作", "doc.on.doc")
        case .menus: return ("右键菜单", "ellipsis.circle")
        }
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = Config(apps: [], folders: [], newFiles: [], commands: [], menus: [:]) {
        didSet { if canSave { try? config.write(to: fileURL) } }
    }
    private let fileURL: URL
    private var canSave = false

    init(fileURL: URL = Config.file) { self.fileURL = fileURL }

    func reload() {
        canSave = false
        guard let loaded = try? Config.read(from: fileURL) else { return }
        config = loaded
        canSave = true
    }

    func resetToDefaults() {
        try? Config.installDefaults(overwrite: true)
        reload()
    }
}

struct SettingsView: View {
    @StateObject private var store: ConfigStore
    @State private var page: SettingsPage

    init(store: ConfigStore? = nil, initialPage: SettingsPage = .general) {
        _store = StateObject(wrappedValue: store ?? ConfigStore())
        _page = State(initialValue: initialPage)
    }

    var body: some View {
        TabView(selection: $page) {
            tab(.general) { GeneralPage(onReset: store.resetToDefaults) }
            tab(.apps) { PathsPage(config: $store.config, apps: true) }
            tab(.folders) { PathsPage(config: $store.config, apps: false) }
            tab(.newFiles) { NewFilesPage(config: $store.config) }
            tab(.commands) { CommandsPage(config: $store.config) }
            tab(.fileActions) { FileActionsPage(config: $store.config) }
            tab(.menus) { MenusPage(config: $store.config) }
        }
        .environment(\.symbolVariants, .none)
        .frame(width: 580, height: 460)
        .onAppear { store.reload() }
    }

    private func tab<Content: View>(_ item: SettingsPage, @ViewBuilder content: () -> Content) -> some View {
        let meta = item.info
        return content()
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .tabItem { Label(meta.title, systemImage: meta.symbol) }
            .tag(item)
    }
}

struct GeneralPage: View {
    var onReset: () -> Void = {}
    @AppStorage(PrefKey.showMenuBarIcon) private var showMenuBarIcon = true
    @AppStorage(PrefKey.menuBarIcon) private var menuBarIcon = MenuBarIcon.contextMenu
    @State private var launchAtLogin = false
    @State private var finderExtensionEnabled = false
    @State private var accessibilityTrusted = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var confirmingReset = false

    private var notificationsAllowed: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("启动") {
                    row("登录时打开 Findmenu") {
                        Toggle("", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }
                }

                section("菜单栏") {
                    row("在菜单栏显示图标") {
                        Toggle("", isOn: $showMenuBarIcon)
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }
                    Divider().padding(.leading, 14)
                    row("图标") {
                        Picker("", selection: $menuBarIcon) {
                            ForEach(MenuBarIcon.allCases) { icon in
                                Label(icon.title, systemImage: icon.rawValue).tag(icon)
                            }
                        }
                        .pickerStyle(.menu).labelsHidden().fixedSize()
                    }
                }

                section("权限") {
                    permissionRow("访达扩展", granted: finderExtensionEnabled, grantedText: "已开启", deniedText: "未开启") {
                        FIFinderSyncController.showExtensionManagementInterface()
                    }
                    Divider().padding(.leading, 14)
                    permissionRow("辅助功能", granted: accessibilityTrusted, grantedText: "已授权", deniedText: "未授权") {
                        openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
                    }
                    Divider().padding(.leading, 14)
                    permissionRow("通知", granted: notificationsAllowed, grantedText: "已允许", deniedText: "未允许", action: authorizeNotifications)
                }

                Button("恢复默认") { confirmingReset = true }
            }
        }
        .scrollContentBackground(.hidden)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
        .alert("恢复默认设置？", isPresented: $confirmingReset) {
            Button("恢复默认", role: .destructive, action: onReset)
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前配置将被替换为默认设置，此操作无法撤销。")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 4)
            VStack(spacing: 0, content: content)
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.85), lineWidth: 0.75))
        }
    }

    private func row<Accessory: View>(_ title: String, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 12)
            accessory()
        }
        .padding(.horizontal, 14).frame(minHeight: 38)
    }

    private func permissionRow(_ title: String, granted: Bool, grantedText: String, deniedText: String, action: @escaping () -> Void) -> some View {
        row(title) {
            Text(granted ? grantedText : deniedText).foregroundStyle(.secondary)
            if !granted {
                Button("去授权…", action: action).controlSize(.small)
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {}
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func authorizeNotifications() {
        if notificationStatus == .notDetermined {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                refresh()
            }
        } else {
            openSystemSettings("com.apple.Notifications-Settings.extension")
        }
    }

    private func openSystemSettings(_ target: String) {
        if let url = URL(string: "x-apple.systempreferences:\(target)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refresh() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        finderExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        accessibilityTrusted = AXIsProcessTrusted()
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task {
            notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}

func zebraBackground(index: Int, selected: Bool = false) -> Color {
    selected ? Color.accentColor.opacity(0.24) : (index.isMultiple(of: 2) ? .clear : Color.primary.opacity(0.045))
}

private extension View {
    func listRowStyle(index: Int, selected: Bool, onSelect: @escaping () -> Void, onDoubleTap: (() -> Void)? = nil) -> some View {
        let base = self.padding(.horizontal, 14).frame(minHeight: 30)
            .background(zebraBackground(index: index, selected: selected)).contentShape(Rectangle())
        return Group {
            if let onDoubleTap { base.onTapGesture(count: 2, perform: onDoubleTap).onTapGesture(perform: onSelect) }
            else { base.onTapGesture(perform: onSelect) }
        }
    }
}

struct GroupedBox<Content: View, Footer: View>: View {
    let description: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 0) {
            if let description {
                Text(description).font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(Color.primary.opacity(0.025))
                Divider()
            }
            content()
            footer()
        }
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.85), lineWidth: 0.75))
    }
}

extension GroupedBox where Footer == EmptyView {
    init(description: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(description: description, content: content, footer: { EmptyView() })
    }
}

private struct MaterialList<Content: View>: View {
    let description, emptyText: String
    let isEmpty, canRemove: Bool
    let onAdd, onRemove: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GroupedBox(description: description) {
            if isEmpty {
                Text(emptyText).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, content: content)
                }
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } footer: {
            Divider()
            HStack(spacing: 0) {
                barButton("plus", action: onAdd)
                Divider().frame(height: 14)
                barButton("minus", action: onRemove).disabled(!canRemove)
                Spacer()
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color.primary.opacity(0.025))
        }
    }

    private func barButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 26, height: 22).contentShape(Rectangle())
        }.buttonStyle(.borderless)
    }
}

private struct PathsPage: View {
    @Binding var config: Config
    let apps: Bool
    @State private var selection: String?

    var body: some View {
        MaterialList(
            description: apps
                ? "添加的软件会出现在「右键菜单」页，勾选后显示为「用 X 打开」。"
                : "添加的文件夹可用于「前往」「移动到」「复制到」。",
            emptyText: apps ? "无程序" : "无文件夹",
            isEmpty: apps ? config.apps.isEmpty : config.folders.isEmpty,
            canRemove: selection != nil,
            onAdd: add,
            onRemove: remove
        ) {
            if apps {
                ForEach(Array(config.apps.indices), id: \.self) { index in
                    let app = config.apps[index]
                    HStack(spacing: 8) {
                        rowLabel(NSWorkspace.shared.icon(forFile: app.path), app.displayName)
                        Spacer()
                        Toggle("带上选中项", isOn: $config.apps[index].withTarget).toggleStyle(.checkbox)
                        Toggle("显示图标", isOn: $config.apps[index].showIcon).toggleStyle(.checkbox).padding(.leading, 6)
                    }
                    .listRowStyle(index: index, selected: selection == app.id) { selection = app.id }
                }
            } else {
                ForEach(Array(config.folders.enumerated()), id: \.element.id) { index, folder in
                    HStack(spacing: 8) {
                        rowLabel(NSWorkspace.shared.icon(for: .folder), folder.displayName)
                        Spacer(minLength: 12)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    .listRowStyle(index: index, selected: selection == folder.id) { selection = folder.id }
                }
            }
        }
    }

    @ViewBuilder private func rowLabel(_ icon: NSImage, _ name: String) -> some View {
        Image(nsImage: icon).resizable().frame(width: 18, height: 18)
        Text(name).lineLimit(1)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = apps
        panel.canChooseDirectories = !apps
        if apps {
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = UUID().uuidString
        if apps { config.apps.append(.init(id: id, path: url.path, withTarget: true)) }
        else { config.folders.append(.init(id: id, path: url.path)) }
        selection = id
    }

    private func remove() {
        guard let id = selection else { return }
        if apps { config.removeApp(id: id) } else { config.removeFolder(id: id) }
        selection = nil
    }
}

private struct EditTarget<Value>: Identifiable {
    let id = UUID()
    let value: Value?
}

private extension String {
    var cleanedExtension: String {
        trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

private struct SheetChrome<Content: View>: View {
    let title, confirmLabel: String
    let canConfirm: Bool
    let onCancel, onConfirm: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 2)
            Form(content: content).formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
            Divider()
            HStack {
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button(confirmLabel, action: onConfirm)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canConfirm)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct NewFileSheet: View {
    let existing: Config.NewFile?
    let onSave: (Config.NewFile) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var ext: String
    @State private var templateName: String?
    @State private var pendingTemplateURL: URL?

    init(existing: Config.NewFile? = nil, onSave: @escaping (Config.NewFile) -> Void, onCancel: @escaping () -> Void) {
        self.existing = existing; self.onSave = onSave; self.onCancel = onCancel
        _title = State(initialValue: existing?.title ?? "")
        _ext = State(initialValue: existing?.ext ?? "")
        _templateName = State(initialValue: existing?.template)
    }

    var body: some View {
        let cleanedExt = ext.cleanedExtension
        let hasTemplate = templateName != nil || pendingTemplateURL != nil
        SheetChrome(
            title: existing == nil ? "添加新建文件类型" : "编辑新建文件类型",
            confirmLabel: existing == nil ? "添加" : "完成",
            canConfirm: !cleanedExt.isEmpty,
            onCancel: onCancel,
            onConfirm: save
        ) {
            TextField("名称", text: $title, prompt: Text(cleanedExt.isEmpty ? "默认使用扩展名" : cleanedExt))
            TextField("扩展名", text: $ext, prompt: Text("例如 txt"))
            LabeledContent("模板") {
                HStack(spacing: 8) {
                    Text(pendingTemplateURL?.lastPathComponent ?? templateName ?? "空文件")
                        .foregroundStyle(hasTemplate ? .primary : .secondary).lineLimit(1).truncationMode(.middle)
                    if hasTemplate { Button("清除") { templateName = nil; pendingTemplateURL = nil } }
                    Button("选择…", action: chooseTemplate)
                }
            }
        }
    }

    private func chooseTemplate() {
        let panel = NSOpenPanel()
        panel.prompt = "选择"
        if panel.runModal() == .OK, let source = panel.url { pendingTemplateURL = source }
    }

    private func save() {
        var resolved = templateName
        if let source = pendingTemplateURL {
            let dir = Config.templates.standardizedFileURL
            if source.deletingLastPathComponent().standardizedFileURL == dir {
                resolved = source.lastPathComponent
            } else {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                resolved = (try? uniqueDestination(dir.appending(component: source.lastPathComponent)) {
                    try FileManager.default.copyItem(at: source, to: $0)
                })?.lastPathComponent ?? resolved
            }
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(Config.NewFile(ext: ext.cleanedExtension, title: trimmed.isEmpty ? nil : trimmed, template: resolved))
    }
}

private struct NewFilesPage: View {
    @Binding var config: Config
    @State private var selection: Int?
    @State private var editing: EditTarget<Int>?

    var body: some View {
        let validIndex = selection.flatMap { config.newFiles.indices.contains($0) ? $0 : nil }
        MaterialList(
            description: "这里的类型就是右键「新建文件 ›」里的内容。",
            emptyText: "无新建文件",
            isEmpty: config.newFiles.isEmpty,
            canRemove: validIndex != nil,
            onAdd: { editing = EditTarget(value: nil) },
            onRemove: {
                guard let index = validIndex else { return }
                config.newFiles.remove(at: index)
                selection = nil
            }
        ) {
            ForEach(config.newFiles.indices, id: \.self) { index in
                let file = config.newFiles[index]
                HStack(spacing: 8) {
                    Text(file.displayName).lineLimit(1)
                    if !file.ext.isEmpty && !file.displayName.localizedCaseInsensitiveContains(".\(file.ext)") {
                        Text(".\(file.ext)").foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Text(file.template ?? "空文件").foregroundStyle(.secondary).lineLimit(1)
                }
                .listRowStyle(index: index, selected: selection == index, onSelect: { selection = index }) {
                    selection = index; editing = EditTarget(value: index)
                }
            }
        }
        .sheet(item: $editing) { target in
            let existing = target.value.flatMap { config.newFiles.indices.contains($0) ? config.newFiles[$0] : nil }
            NewFileSheet(existing: existing, onSave: { updated in
                if let idx = target.value, config.newFiles.indices.contains(idx) {
                    config.newFiles[idx] = updated; selection = idx
                } else {
                    config.newFiles.append(updated); selection = config.newFiles.count - 1
                }
                editing = nil
            }, onCancel: { editing = nil })
        }
    }
}

struct CommandSheet: View {
    let existing: Config.Command?
    let onSave: (Config.Command) -> Void
    let onCancel: () -> Void

    @State private var name: String
    @State private var command: String
    @State private var extensionsText: String
    @State private var confirm: Bool
    @State private var notify: Bool

    init(existing: Config.Command? = nil, onSave: @escaping (Config.Command) -> Void, onCancel: @escaping () -> Void) {
        self.existing = existing; self.onSave = onSave; self.onCancel = onCancel
        _name = State(initialValue: existing?.name ?? "")
        _command = State(initialValue: existing?.command ?? "")
        _extensionsText = State(initialValue: existing?.extensions.joined(separator: ", ") ?? "")
        _confirm = State(initialValue: existing?.confirm ?? false)
        _notify = State(initialValue: existing?.notify ?? false)
    }

    var body: some View {
        SheetChrome(
            title: existing == nil ? "添加命令" : "编辑命令",
            confirmLabel: existing == nil ? "添加" : "完成",
            canConfirm: !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            onCancel: onCancel,
            onConfirm: save
        ) {
            TextField("名称", text: $name, prompt: Text("命令名称"))
            TextField("命令", text: $command, prompt: Text("要执行的命令"))
            TextField("只对这些扩展名", text: $extensionsText, prompt: Text("逗号分隔，留空不限"))
            Toggle("运行前先问一句", isOn: $confirm).toggleStyle(.checkbox)
            Toggle("跑完发通知", isOn: $notify).toggleStyle(.checkbox)
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let exts = extensionsText.split { $0 == "," || $0 == "，" }.map { String($0).cleanedExtension }.filter { !$0.isEmpty }
        onSave(Config.Command(
            id: existing?.id ?? UUID().uuidString, name: trimmed.isEmpty ? nil : trimmed,
            command: command, extensions: exts, confirm: confirm, notify: notify
        ))
    }
}

private struct CommandsPage: View {
    @Binding var config: Config
    @State private var selection: String?
    @State private var editing: EditTarget<String>?

    var body: some View {
        MaterialList(
            description: "选中的文件会作为参数交给命令。",
            emptyText: "无命令",
            isEmpty: config.commands.isEmpty,
            canRemove: selection != nil,
            onAdd: { editing = EditTarget(value: nil) },
            onRemove: {
                guard let id = selection else { return }
                config.removeCommand(id: id)
                selection = nil
            }
        ) {
            ForEach(Array(config.commands.enumerated()), id: \.element.id) { index, cmd in
                HStack(spacing: 8) {
                    Text(cmd.displayName).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(cmd.command).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                .listRowStyle(index: index, selected: selection == cmd.id, onSelect: { selection = cmd.id }) {
                    selection = cmd.id; editing = EditTarget(value: cmd.id)
                }
            }
        }
        .sheet(item: $editing) { target in
            let existing = target.value.flatMap { id in config.commands.first { $0.id == id } }
            CommandSheet(existing: existing, onSave: { updated in
                if let idx = config.commands.firstIndex(where: { $0.id == updated.id }) {
                    config.commands[idx] = updated
                } else {
                    config.commands.append(updated)
                }
                selection = updated.id
                editing = nil
            }, onCancel: { editing = nil })
        }
    }
}
