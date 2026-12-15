import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
                case "target", "icon":
                    let keyPath = colID == "target" ? \Config.App.withTarget : \Config.App.showIcon
                    return AnyView(
                        Toggle("", isOn: binding(for: app.id, keyPath: keyPath))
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
                        .padding(.horizontal, 2)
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
        store.config.apps.append(.init(id: id, path: url.path))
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

    init(existing: Config.NewFile?, onSave: @escaping (Config.NewFile) -> Void, onCancel: @escaping () -> Void) {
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

    init(existing: Config.Command?, onSave: @escaping (Config.Command) -> Void, onCancel: @escaping () -> Void) {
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
