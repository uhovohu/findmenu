import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, Hashable {
    case apps, folders, newFiles, commands, menus
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: Config {
        didSet {
            if !suppressSave { try? config.write(to: fileURL) }
        }
    }

    private let fileURL: URL
    private var suppressSave = false

    init(fileURL: URL = Config.file, initial: Config? = nil) {
        self.fileURL = fileURL
        self.suppressSave = true
        self.config = initial
            ?? (try? Config.read(from: fileURL))
            ?? Config(apps: [], folders: [], newFiles: [], commands: [], menus: [:])
        self.suppressSave = false
    }

    func reload() {
        guard let loaded = try? Config.read(from: fileURL) else { return }
        suppressSave = true
        config = loaded
        suppressSave = false
    }

    func resetToDefaults() {
        try? Config.installDefaults(overwrite: true)
        reload()
    }
}

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var page: SettingsPage
    @State private var confirmingReset = false
    private let previewSelectFirst: Bool

    init(store: ConfigStore, initialPage: SettingsPage = .apps, previewSelectFirst: Bool = false) {
        self.store = store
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
                    case .apps: AppsPage(config: $store.config)
                    case .folders: FoldersPage(config: $store.config)
                    case .newFiles: NewFilesPage(config: $store.config, initialSelection: previewSelectFirst ? 0 : nil)
                    case .commands: CommandsPage(config: $store.config, initialSelection: previewSelectFirst ? store.config.commands.first?.id : nil)
                    case .menus: MenusPlaceholderPage()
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
        .frame(minWidth: 640, minHeight: 420)
        .onAppear { store.reload() }
        .alert("恢复默认设置？", isPresented: $confirmingReset) {
            Button("恢复默认", role: .destructive) { store.resetToDefaults() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前配置将被替换为默认设置，此操作无法撤销。")
        }
    }
}

private struct MaterialList<Content: View>: View {
    let title: String
    let emptyText: String
    let isEmpty: Bool
    let canRemove: Bool
    let onAdd: () -> Void
    let onRemove: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            VStack(spacing: 0) {
                if isEmpty {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                } else {
                    content()
                        .listStyle(.inset)
                }
                Divider()
                HStack(spacing: 0) {
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .frame(width: 26, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    Divider().frame(height: 14)
                    Button(action: onRemove) {
                        Image(systemName: "minus")
                            .frame(width: 26, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(!canRemove)
                    Spacer()
                }
                .background(.bar)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
        }
    }
}

private struct AppsPage: View {
    @Binding var config: Config
    @State private var selection: String?

    var body: some View {
        MaterialList(
            title: "程序",
            emptyText: "无程序",
            isEmpty: config.apps.isEmpty,
            canRemove: selection != nil,
            onAdd: addApp,
            onRemove: removeSelected
        ) {
            List($config.apps, selection: $selection) { $app in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text(displayName(for: app.path))
                        .lineLimit(1)
                    Spacer()
                    Toggle("带上选中项", isOn: $app.withTarget)
                        .toggleStyle(.checkbox)
                }
                .tag(app.id)
            }
        }
    }

    private func displayName(for path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let app = Config.App(id: UUID().uuidString, path: url.path, withTarget: true)
        config.apps.append(app)
        selection = app.id
    }

    private func removeSelected() {
        guard let id = selection else { return }
        config.removeApp(id: id)
        selection = nil
    }
}

private struct FoldersPage: View {
    @Binding var config: Config
    @State private var selection: String?

    var body: some View {
        MaterialList(
            title: "文件夹",
            emptyText: "无文件夹",
            isEmpty: config.folders.isEmpty,
            canRemove: selection != nil,
            onAdd: addFolder,
            onRemove: removeSelected
        ) {
            List(config.folders, selection: $selection) { folder in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text(FileManager.default.displayName(atPath: folder.path))
                        .lineLimit(1)
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .tag(folder.id)
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let folder = Config.Folder(id: UUID().uuidString, path: url.path)
        config.folders.append(folder)
        selection = folder.id
    }

    private func removeSelected() {
        guard let id = selection else { return }
        config.removeFolder(id: id)
        selection = nil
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
                emptyText: "无新建文件",
                isEmpty: config.newFiles.isEmpty,
                canRemove: validIndex != nil,
                onAdd: addNewFile,
                onRemove: removeSelected
            ) {
                List(Array(config.newFiles.enumerated()), id: \.offset, selection: $selection) { index, file in
                    HStack(spacing: 8) {
                        Text(rowTitle(file))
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
                    TextField("名称", text: titleBinding(at: index), prompt: Text(config.newFiles[index].ext.isEmpty ? "默认使用扩展名" : config.newFiles[index].ext))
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

    private func rowTitle(_ file: Config.NewFile) -> String {
        if let title = file.title, !title.isEmpty { return title }
        return file.ext.isEmpty ? "未命名" : file.ext
    }

    private func titleBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { config.newFiles[index].title ?? "" },
            set: { config.newFiles[index].title = $0.isEmpty ? nil : $0 }
        )
    }

    private func extBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { config.newFiles[index].ext },
            set: { config.newFiles[index].ext = $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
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
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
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
                emptyText: "无命令",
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
                    TextField("名称", text: nameBinding(at: index), prompt: Text("命令名称"))
                    TextField("命令", text: $config.commands[index].command, prompt: Text("要执行的命令"))
                    TextField("限定扩展名", text: $extensionsText, prompt: Text("逗号分隔，留空不限"))
                        .onChange(of: extensionsText) { text in
                            guard let idx = selectedIndex else { return }
                            config.commands[idx].extensions = text
                                .split { $0 == "," || $0 == "，" }
                                .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                                .filter { !$0.isEmpty }
                        }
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

    private func nameBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { config.commands[index].name ?? "" },
            set: { config.commands[index].name = $0.isEmpty ? nil : $0 }
        )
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

private struct MenusPlaceholderPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("菜单").font(.headline)
            Text("菜单设置将在后续版本中提供")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
