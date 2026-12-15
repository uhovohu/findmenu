import AppKit
import ApplicationServices
import FinderSync
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum PrefKey {
    static let menuBarIcon = "menuBarIcon"
    static let fileActionTitles = "fileActionTitles"
}

enum MenuBarIcon: String, CaseIterable, Identifiable {
    case bars = "findmenu.bars"
    case contextMenu = "ellipsis.circle"
    case list = "list.bullet"

    init?(rawValue: String) {
        switch rawValue {
        case Self.bars.rawValue: self = .bars
        case Self.contextMenu.rawValue, "cursorarrow.rays", "contextualmenu.and.cursorarrow": self = .contextMenu
        case Self.list.rawValue: self = .list
        default: return nil
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bars: return "Findmenu"
        case .contextMenu: return "右键菜单"
        case .list: return "列表"
        }
    }

    static var current: MenuBarIcon {
        get { read(from: .standard) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: PrefKey.menuBarIcon) }
    }

    static func read(from defaults: UserDefaults) -> MenuBarIcon {
        defaults.string(forKey: PrefKey.menuBarIcon).flatMap(MenuBarIcon.init(rawValue:)) ?? .bars
    }

    func image(symbolConfiguration: NSImage.SymbolConfiguration? = nil) -> NSImage? {
        let image: NSImage?
        if self == .bars {
            image = Self.barsImage
        } else {
            let symbol = NSImage(systemSymbolName: rawValue, accessibilityDescription: title)
            image = symbolConfiguration.flatMap { symbol?.withSymbolConfiguration($0) } ?? symbol
        }
        image?.isTemplate = true
        return image
    }

    /// 应用图标里的三条横杠：中间一条实心，上下两条半透明。
    private static let barsImage = NSImage(size: NSSize(width: 14, height: 11), flipped: false) { _ in
        for (index, alpha) in [0.5, 1, 0.5].enumerated() {
            NSColor.black.withAlphaComponent(alpha).setFill()
            let bar = NSRect(x: 0, y: CGFloat(index) * 4, width: 14, height: 3)
            NSBezierPath(roundedRect: bar, xRadius: 0.9, yRadius: 0.9).fill()
        }
        return true
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = Config(apps: [], folders: [], newFiles: [], commands: [], menus: [:]) {
        didSet { if canSave { try? config.write(to: fileURL) } }
    }
    @Published var pendingFileActionTitles: [String: String] {
        didSet {
            if pendingFileActionTitles.isEmpty {
                defaults.removeObject(forKey: PrefKey.fileActionTitles)
            } else {
                defaults.set(pendingFileActionTitles, forKey: PrefKey.fileActionTitles)
            }
        }
    }
    private let fileURL: URL
    private let defaults: UserDefaults
    private var canSave = false

    init(fileURL: URL = Config.file, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        self.pendingFileActionTitles = defaults.dictionary(forKey: PrefKey.fileActionTitles) as? [String: String] ?? [:]
    }

    func reload() {
        canSave = false
        pendingFileActionTitles = defaults.dictionary(forKey: PrefKey.fileActionTitles) as? [String: String] ?? [:]
        guard let loaded = try? Config.read(from: fileURL) else { return }
        config = loaded
        canSave = true
    }

    func resetToDefaults() {
        pendingFileActionTitles = [:]
        try? Config.installDefaults(overwrite: true)
        reload()
    }
}

struct GeneralPage: View {
    @ObservedObject var store: ConfigStore
    var onIconChange: () -> Void = {}

    @State private var menuBarIcon = MenuBarIcon.current
    @State private var launchAtLogin = false
    @State private var finderExtensionEnabled = false
    @State private var accessibilityTrusted = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var confirmingReset = false

    private var notificationsAllowed: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
            Grid(
                alignment: .leadingFirstTextBaseline,
                horizontalSpacing: SettingsLayout.columnSpacing,
                verticalSpacing: SettingsLayout.rowSpacing
            ) {
                formRow("") {
                    Toggle("登录时启动", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                        .toggleStyle(.checkbox)
                }
                formRow("图标：") {
                    MenuBarIconPicker(selection: Binding(
                        get: { menuBarIcon },
                        set: { value in
                            menuBarIcon = value
                            MenuBarIcon.current = value
                            onIconChange()
                        }
                    ))
                    .fixedSize()
                }

                formRow("访达扩展：", topGap: true) {
                    permissionControls(granted: finderExtensionEnabled, grantedText: "已开启", deniedText: "未开启") {
                        FIFinderSyncController.showExtensionManagementInterface()
                    }
                }
                formRow("辅助功能：") {
                    permissionControls(granted: accessibilityTrusted, grantedText: "已授权", deniedText: "未授权") {
                        openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
                    }
                }
                formRow("通知：") {
                    permissionControls(granted: notificationsAllowed, grantedText: "已允许", deniedText: "未允许", action: authorizeNotifications)
                }

                formRow("配置：", topGap: true) {
                    Button("恢复默认…") { confirmingReset = true }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            PageFooter()
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
        .alert("恢复默认设置？", isPresented: $confirmingReset) {
            Button("恢复默认", action: store.resetToDefaults)
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前配置将被替换为默认设置，此操作无法撤销。")
        }
    }

    @ViewBuilder
    private func formRow<Content: View>(_ label: String, topGap: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        let gap: CGFloat = topGap ? SettingsLayout.groupSpacing - SettingsLayout.rowSpacing : 0
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .gridColumnAlignment(.trailing)
                .padding(.top, gap)
            content()
                .gridColumnAlignment(.leading)
                .padding(.top, gap)
        }
    }

    @ViewBuilder
    private func permissionControls(granted: Bool, grantedText: String, deniedText: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(granted ? grantedText : deniedText).foregroundStyle(.secondary)
            if !granted {
                Button("去授权…", action: action)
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
        menuBarIcon = MenuBarIcon.current
        launchAtLogin = SMAppService.mainApp.status == .enabled
        finderExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        accessibilityTrusted = AXIsProcessTrusted()
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task {
            notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}

private struct MenuBarIconPicker: NSViewRepresentable {
    @Binding var selection: MenuBarIcon

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .vertical)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        for icon in MenuBarIcon.allCases {
            let item = NSMenuItem(title: icon.title, action: nil, keyEquivalent: "")
            item.image = icon.image(symbolConfiguration: config)
            button.menu?.addItem(item)
        }
        select(selection, in: button)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $selection
        select(selection, in: button)
    }

    private func select(_ icon: MenuBarIcon, in button: NSPopUpButton) {
        guard let index = MenuBarIcon.allCases.firstIndex(of: icon),
              button.indexOfSelectedItem != index else { return }
        button.selectItem(at: index)
    }

    @MainActor
    final class Coordinator: NSObject {
        var selection: Binding<MenuBarIcon>
        init(selection: Binding<MenuBarIcon>) { self.selection = selection }
        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard MenuBarIcon.allCases.indices.contains(index) else { return }
            selection.wrappedValue = MenuBarIcon.allCases[index]
        }
    }
}

struct AppsPage: View {
    @ObservedObject var store: ConfigStore
    @State private var selection: String?

    private static let columns = [
        NativeTableColumn("app", title: "程序"),
        NativeTableColumn("target", title: "带上选中项", width: 84, alignment: .center),
        NativeTableColumn("icon", title: "显示图标", width: 76, alignment: .center),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: store.config.apps.map(\.id),
                columns: Self.columns,
                showsHeader: true,
                emptyText: "无程序",
                selection: $selection
            ) { row, colID in
                let app = store.config.apps[row]
                switch colID {
                case "target":
                    return AnyView(
                        Toggle("", isOn: binding(for: app.id, keyPath: \.withTarget))
                            .toggleStyle(.checkbox).labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .center)
                    )
                case "icon":
                    return AnyView(
                        Toggle("", isOn: binding(for: app.id, keyPath: \.showIcon))
                            .toggleStyle(.checkbox).labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .center)
                    )
                default:
                    return AnyView(
                        HStack(spacing: 6) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                .resizable().frame(width: 16, height: 16)
                            Text(app.displayName).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                    )
                }
            }
            .borderedFrame(height: 220)

            AddRemoveControl(canRemove: selection != nil, onAdd: add, onRemove: remove)
                .fixedSize()

            PageFooter(caption: "添加的软件会出现在「右键菜单」页，勾选后显示为「用 X 打开」。")
        }
    }

    private func binding(for id: String, keyPath: WritableKeyPath<Config.App, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.config.apps.first { $0.id == id }?[keyPath: keyPath] ?? false },
            set: { value in
                if let index = store.config.apps.firstIndex(where: { $0.id == id }) {
                    store.config.apps[index][keyPath: keyPath] = value
                }
            }
        )
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = UUID().uuidString
        store.config.apps.append(.init(id: id, path: url.path, withTarget: true))
        selection = id
    }

    private func remove() {
        guard let id = selection else { return }
        store.config.removeApp(id: id)
        selection = nil
    }
}

struct FoldersPage: View {
    @ObservedObject var store: ConfigStore
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: store.config.folders.map(\.id),
                columns: [NativeTableColumn("folder")],
                emptyText: "无文件夹",
                selection: $selection
            ) { row, _ in
                let folder = store.config.folders[row]
                return AnyView(
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                            .resizable().frame(width: 16, height: 16)
                        Text(folder.displayName).lineLimit(1)
                        Spacer(minLength: 12)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    .padding(.horizontal, 8)
                )
            }
            .borderedFrame(height: 220)

            AddRemoveControl(canRemove: selection != nil, onAdd: add, onRemove: remove)
                .fixedSize()

            PageFooter(caption: "添加的文件夹可用于「前往」「移动到」「复制到」。")
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = UUID().uuidString
        store.config.folders.append(.init(id: id, path: url.path))
        selection = id
    }

    private func remove() {
        guard let id = selection else { return }
        store.config.removeFolder(id: id)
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
    let confirmLabel: String
    let canConfirm: Bool
    let onCancel, onConfirm: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(
                alignment: .leadingFirstTextBaseline,
                horizontalSpacing: SettingsLayout.columnSpacing,
                verticalSpacing: SettingsLayout.rowSpacing
            ) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(confirmLabel, action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
        }
        .padding(SettingsLayout.padding)
        .frame(width: 440)
    }
}

@ViewBuilder
private func sheetRow<Content: View>(_ label: String? = nil, @ViewBuilder content: () -> Content) -> some View {
    GridRow(alignment: .firstTextBaseline) {
        if let label {
            Text(label).gridColumnAlignment(.trailing)
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridColumnAlignment(.leading)
    }
}

struct RenameSheet: View {
    struct Field {
        let label: String
        let initialValue: String
    }

    let fields: [Field]
    let onSave: ([String]) -> Void
    let onCancel: () -> Void

    @State private var values: [String]

    init(fields: [Field], onSave: @escaping ([String]) -> Void, onCancel: @escaping () -> Void) {
        self.fields = fields
        self.onSave = onSave
        self.onCancel = onCancel
        _values = State(initialValue: fields.map(\.initialValue))
    }

    var body: some View {
        let trimmed = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        SheetChrome(
            confirmLabel: "完成",
            canConfirm: trimmed.allSatisfy { !$0.isEmpty },
            onCancel: onCancel,
            onConfirm: { onSave(trimmed) }
        ) {
            ForEach(fields.indices, id: \.self) { index in
                sheetRow(fields[index].label) {
                    TextField("", text: $values[index])
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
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
            confirmLabel: existing == nil ? "添加" : "完成",
            canConfirm: !cleanedExt.isEmpty,
            onCancel: onCancel,
            onConfirm: save
        ) {
            sheetRow("名称：") {
                TextField("", text: $title, prompt: Text(cleanedExt.isEmpty ? "默认使用扩展名" : cleanedExt))
                    .textFieldStyle(.roundedBorder)
            }
            sheetRow("扩展名：") {
                TextField("", text: $ext, prompt: Text("例如 txt"))
                    .textFieldStyle(.roundedBorder)
            }
            sheetRow("模板：") {
                HStack(spacing: 8) {
                    Text(pendingTemplateURL?.lastPathComponent ?? templateName ?? "空文件")
                        .foregroundStyle(hasTemplate ? .primary : .secondary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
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

struct NewFilesPage: View {
    @ObservedObject var store: ConfigStore
    @State private var selection: Int?
    @State private var editing: EditTarget<Int>?

    var body: some View {
        let validIndex = selection.flatMap { store.config.newFiles.indices.contains($0) ? $0 : nil }
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: Array(store.config.newFiles.indices),
                columns: [NativeTableColumn("file")],
                emptyText: "无文件类型",
                selection: $selection
            ) { row, _ in
                let file = store.config.newFiles[row]
                return AnyView(
                    HStack(spacing: 8) {
                        Text(file.displayName).lineLimit(1)
                        if !file.ext.isEmpty && !file.displayName.localizedCaseInsensitiveContains(".\(file.ext)") {
                            Text(".\(file.ext)").foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Text(file.template ?? "空文件").foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                )
            }
            .borderedFrame(height: 220)

            HStack(spacing: 8) {
                AddRemoveControl(
                    canRemove: validIndex != nil,
                    onAdd: { editing = EditTarget(value: nil) },
                    onRemove: {
                        guard let index = validIndex else { return }
                        store.config.newFiles.remove(at: index)
                        selection = nil
                    }
                )
                .fixedSize()
                Button("编辑…") {
                    if let index = validIndex { editing = EditTarget(value: index) }
                }
                .disabled(validIndex == nil)
            }

            PageFooter(caption: "这里的类型就是右键「新建文件 ›」里的内容。")
        }
        .sheet(item: $editing) { target in
            let existing = target.value.flatMap { store.config.newFiles.indices.contains($0) ? store.config.newFiles[$0] : nil }
            NewFileSheet(existing: existing, onSave: { updated in
                if let idx = target.value, store.config.newFiles.indices.contains(idx) {
                    store.config.newFiles[idx] = updated; selection = idx
                } else {
                    store.config.newFiles.append(updated); selection = store.config.newFiles.count - 1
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
            confirmLabel: existing == nil ? "添加" : "完成",
            canConfirm: !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            onCancel: onCancel,
            onConfirm: save
        ) {
            sheetRow("名称：") {
                TextField("", text: $name, prompt: Text("命令名称"))
                    .textFieldStyle(.roundedBorder)
            }
            sheetRow("命令：") {
                TextField("", text: $command, prompt: Text("要执行的命令"))
                    .textFieldStyle(.roundedBorder)
            }
            sheetRow("只对这些扩展名：") {
                TextField("", text: $extensionsText, prompt: Text("逗号分隔，留空不限"))
                    .textFieldStyle(.roundedBorder)
            }
            sheetRow {
                Toggle("运行前先问一句", isOn: $confirm).toggleStyle(.checkbox)
            }
            sheetRow {
                Toggle("跑完发通知", isOn: $notify).toggleStyle(.checkbox)
            }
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

struct CommandsPage: View {
    @ObservedObject var store: ConfigStore
    @State private var selection: String?
    @State private var editing: EditTarget<String>?

    var body: some View {
        let validSelection = selection.flatMap { id in store.config.commands.contains { $0.id == id } ? id : nil }
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: store.config.commands.map(\.id),
                columns: [NativeTableColumn("command")],
                emptyText: "无命令",
                selection: $selection
            ) { row, _ in
                let cmd = store.config.commands[row]
                return AnyView(
                    HStack(spacing: 8) {
                        Text(cmd.displayName).lineLimit(1)
                        Spacer(minLength: 12)
                        Text(cmd.command).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    }
                    .padding(.horizontal, 8)
                )
            }
            .borderedFrame(height: 220)

            HStack(spacing: 8) {
                AddRemoveControl(
                    canRemove: validSelection != nil,
                    onAdd: { editing = EditTarget(value: nil) },
                    onRemove: {
                        guard let id = validSelection else { return }
                        store.config.removeCommand(id: id)
                        selection = nil
                    }
                )
                .fixedSize()
                Button("编辑…") {
                    if let id = validSelection { editing = EditTarget(value: id) }
                }
                .disabled(validSelection == nil)
            }

            PageFooter(caption: "选中的文件或文件夹会作为参数交给命令；在空白处使用时，交给命令的是当前文件夹。")
        }
        .sheet(item: $editing) { target in
            let existing = target.value.flatMap { id in store.config.commands.first { $0.id == id } }
            CommandSheet(existing: existing, onSave: { updated in
                if let idx = store.config.commands.firstIndex(where: { $0.id == updated.id }) {
                    store.config.commands[idx] = updated
                } else {
                    store.config.commands.append(updated)
                }
                selection = updated.id
                editing = nil
            }, onCancel: { editing = nil })
        }
    }
}
