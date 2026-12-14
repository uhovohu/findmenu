import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, Hashable {
    case apps, folders, newFiles, commands, menus
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config = Config(apps: [], folders: [], newFiles: [], commands: [], menus: [:]) {
        didSet {
            if canSave { try? config.write(to: fileURL) }
        }
    }
    private let fileURL: URL
    private var canSave = false

    init(fileURL: URL = Config.file) {
        self.fileURL = fileURL
    }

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
    @Environment(\.dismiss) private var dismiss
    @State private var page: SettingsPage
    @State private var confirmingReset = false
    private let previewSelectFirst: Bool

    init(store: ConfigStore? = nil, initialPage: SettingsPage = .apps, previewSelectFirst: Bool = false) {
        _store = StateObject(wrappedValue: store ?? ConfigStore())
        _page = State(initialValue: initialPage)
        self.previewSelectFirst = previewSelectFirst
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(selection: $page) {
                    Section {
                        Text("程序").tag(SettingsPage.apps)
                        Text("文件夹").tag(SettingsPage.folders)
                        Text("新建文件").tag(SettingsPage.newFiles)
                        Text("命令").tag(SettingsPage.commands)
                    }
                    .listRowSeparator(.hidden)
                    Section {
                        Text("菜单").tag(SettingsPage.menus)
                    }
                    .listRowSeparator(.hidden)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(width: 165)

                Divider()

                Group {
                    switch page {
                    case .apps: PathsPage(config: $store.config, apps: true)
                    case .folders: PathsPage(config: $store.config, apps: false)
                    case .newFiles: NewFilesPage(config: $store.config, initialSelection: previewSelectFirst ? 0 : nil)
                    case .commands: CommandsPage(config: $store.config, initialSelection: previewSelectFirst ? store.config.commands.first?.id : nil)
                    case .menus: MenusPage(config: $store.config)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            Divider()

            HStack {
                Button("恢复默认") { confirmingReset = true }
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 640, minHeight: 520)
        .onAppear { store.reload() }
        .alert("恢复默认设置？", isPresented: $confirmingReset) {
            Button("恢复默认", role: .destructive) { store.resetToDefaults() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前配置将被替换为默认设置，此操作无法撤销。")
        }
    }
}

let cardCornerRadius: CGFloat = 10

private struct MaterialList<Content: View>: View {
    let title: String
    let isEmpty: Bool
    let canRemove: Bool
    let onAdd: () -> Void
    let onRemove: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            VStack(spacing: 0) {
                if isEmpty {
                    Text("无" + title)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    content()
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .padding(5)
                }
                Divider()
                HStack(spacing: 0) {
                    listButton("plus", action: onAdd)
                    Divider().frame(height: 14)
                    listButton("minus", action: onRemove)
                        .disabled(!canRemove)
                    Spacer()
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(.separator))
        }
    }

    private func listButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }
}

private struct PathsPage: View {
    @Binding var config: Config
    let apps: Bool
    @State private var selection: String?

    var body: some View {
        MaterialList(title: apps ? "程序" : "文件夹",
                     isEmpty: apps ? config.apps.isEmpty : config.folders.isEmpty,
                     canRemove: selection != nil, onAdd: add, onRemove: remove) {
            if apps {
                List($config.apps, selection: $selection) { $app in
                    HStack(spacing: 8) {
                        label(NSWorkspace.shared.icon(forFile: app.path), app.displayName)
                        Spacer()
                        Toggle("带上选中项", isOn: $app.withTarget).toggleStyle(.checkbox)
                        Toggle("显示图标", isOn: $app.showIcon).toggleStyle(.checkbox)
                            .padding(.leading, 4)
                    }
                    .tag(app.id)
                }
            } else {
                List(config.folders, selection: $selection) { folder in
                    HStack(spacing: 8) {
                        label(NSWorkspace.shared.icon(for: .folder), folder.displayName)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    .tag(folder.id)
                }
            }
        }
    }

    @ViewBuilder private func label(_ icon: NSImage, _ name: String) -> some View {
        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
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

private extension Binding where Value == String? {
    var text: Binding<String> {
        Binding<String>(get: { wrappedValue ?? "" }, set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

private extension String {
    var cleanedExtension: String {
        trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

private struct NewFilesPage: View {
    @Binding var config: Config
    @State private var selection: Int?

    init(config: Binding<Config>, initialSelection: Int? = nil) {
        _config = config
        _selection = State(initialValue: initialSelection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MaterialList(
                title: "新建文件",
                isEmpty: config.newFiles.isEmpty,
                canRemove: validIndex != nil,
                onAdd: addNewFile,
                onRemove: removeSelected
            ) {
                List(config.newFiles.indices, id: \.self, selection: $selection) { index in
                    let file = config.newFiles[index]
                    HStack(spacing: 8) {
                        Text(file.displayName)
                            .lineLimit(1)
                        if !file.ext.isEmpty {
                            Text(".\(file.ext)")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(file.template ?? "空文件")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .tag(index)
                }
            }

            if let index = validIndex {
                Form {
                    TextField("名称", text: $config.newFiles[index].title.text, prompt: Text(config.newFiles[index].ext.isEmpty ? "默认使用扩展名" : config.newFiles[index].ext))
                    TextField("扩展名", text: extBinding(at: index), prompt: Text("例如 txt"))
                    LabeledContent("模板") {
                        HStack {
                            Text(config.newFiles[index].template ?? "空文件")
                                .foregroundStyle(config.newFiles[index].template == nil ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("选择模板…") { chooseTemplate(at: index) }
                            if config.newFiles[index].template != nil {
                                Button("清除") { config.newFiles[index].template = nil }
                            }
                        }
                    }
                }
            }
        }
    }

    private var validIndex: Int? {
        guard let selection, config.newFiles.indices.contains(selection) else { return nil }
        return selection
    }

    private func extBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { config.newFiles[index].ext },
            set: { config.newFiles[index].ext = $0.cleanedExtension }
        )
    }

    private func addNewFile() {
        config.newFiles.append(Config.NewFile(ext: "txt", title: nil, template: nil))
        selection = config.newFiles.count - 1
    }

    private func removeSelected() {
        guard let index = validIndex else { return }
        config.newFiles.remove(at: index)
        selection = nil
    }

    private func chooseTemplate(at index: Int) {
        let panel = NSOpenPanel()
        panel.prompt = "选择"
        guard panel.runModal() == .OK, let source = panel.url else { return }
        let templatesDir = Config.templates.standardizedFileURL
        if source.deletingLastPathComponent().standardizedFileURL == templatesDir {
            config.newFiles[index].template = source.lastPathComponent
            return
        }
        try? FileManager.default.createDirectory(at: templatesDir, withIntermediateDirectories: true)
        if let copied = try? uniqueDestination(templatesDir.appending(component: source.lastPathComponent), write: { destination in
            try FileManager.default.copyItem(at: source, to: destination)
        }) {
            config.newFiles[index].template = copied.lastPathComponent
        }
    }
}

private struct CommandsPage: View {
    @Binding var config: Config
    @State private var selection: String?
    @State private var extensionsText: String

    init(config: Binding<Config>, initialSelection: String? = nil) {
        _config = config
        _selection = State(initialValue: initialSelection)
        let initialExt = initialSelection.flatMap { id in
            config.wrappedValue.commands.first { $0.id == id }?.extensions.joined(separator: ", ")
        } ?? ""
        _extensionsText = State(initialValue: initialExt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MaterialList(
                title: "命令",
                isEmpty: config.commands.isEmpty,
                canRemove: selectedIndex != nil,
                onAdd: addCommand,
                onRemove: removeSelected
            ) {
                List(config.commands, selection: $selection) { cmd in
                    HStack(spacing: 8) {
                        Text(cmd.displayName)
                            .lineLimit(1)
                        Text(cmd.command)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .tag(cmd.id)
                }
            }

            if let index = selectedIndex {
                Form {
                    TextField("名称", text: $config.commands[index].name.text, prompt: Text("命令名称"))
                    TextField("命令", text: $config.commands[index].command, prompt: Text("要执行的命令"))
                    TextField("限定扩展名", text: Binding(
                        get: { extensionsText },
                        set: { text in
                            extensionsText = text
                            let parts = text.split { $0 == "," || $0 == "，" }
                            config.commands[index].extensions = parts.map { String($0).cleanedExtension }.filter { !$0.isEmpty }
                        }
                    ), prompt: Text("逗号分隔，留空不限"))
                    LabeledContent("") {
                        HStack(spacing: 16) {
                            Toggle("运行前先问一句", isOn: $config.commands[index].confirm)
                                .toggleStyle(.checkbox)
                            Toggle("跑完发通知", isOn: $config.commands[index].notify)
                                .toggleStyle(.checkbox)
                        }
                    }
                }
            }
        }
        .onChange(of: selection) { _ in
            extensionsText = selectedIndex.map { config.commands[$0].extensions.joined(separator: ", ") } ?? ""
        }
    }

    private var selectedIndex: Int? {
        guard let selection else { return nil }
        return config.commands.firstIndex { $0.id == selection }
    }

    private func addCommand() {
        let cmd = Config.Command(id: UUID().uuidString, name: "新命令", command: "", extensions: [], confirm: false, notify: false)
        config.commands.append(cmd)
        selection = cmd.id
    }

    private func removeSelected() {
        guard let id = selection else { return }
        config.removeCommand(id: id)
        selection = nil
    }
}
