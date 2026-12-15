import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Config.App {
    var displayName: String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

extension Config.Folder {
    var displayName: String { FileManager.default.displayName(atPath: path) }
}

extension Config.NewFile {
    var displayName: String { (title?.isEmpty == false ? title : nil) ?? (ext.isEmpty ? "未命名" : ext) }
}

extension Request.Group {
    var displayName: String {
        switch self {
        case .container: return "访达（空白处）"
        case .items: return "文件"
        case .folders: return "文件夹"
        }
    }
}

struct MenuRow: Identifiable {
    let group: Request.Group
    let itemIndex: Int?
    let item: Config.Item

    var id: String {
        let ref = item.action.app ?? item.action.folder ?? item.action.command ?? ""
        return "\(group.rawValue):\(item.action.type.rawValue):\(ref)"
    }
}

struct FileActionEntry: Identifiable {
    let title: String
    let items: [(title: String, kind: Config.Action.Kind)]
    let groups: [Request.Group]

    var id: String { title }
    var locationText: String {
        groups.map { group in
            switch group {
            case .items: return "文件"
            case .folders: return "文件夹"
            case .container: return "空白处"
            }
        }.joined(separator: "、")
    }

    static let all: [FileActionEntry] = [
        .init(title: "剪切", items: [("剪切", .cut)], groups: [.items, .folders]),
        .init(title: "拷贝路径", items: [("拷贝路径", .copyPath)], groups: [.items, .folders, .container]),
        .init(title: "拷贝文件名", items: [("拷贝文件名", .copyName)], groups: [.items, .folders]),
        .init(title: "彻底删除", items: [("彻底删除", .deletePermanently)], groups: [.items, .folders]),
        .init(title: "隐藏 / 取消隐藏", items: [("隐藏", .hide), ("取消隐藏", .unhide)], groups: [.items, .folders]),
        .init(title: "显示隐藏文件", items: [("显示隐藏文件", .toggleHiddenFiles)], groups: [.container]),
        .init(title: "新建文件夹", items: [("新建文件夹", .newFolder)], groups: [.folders, .container]),
        .init(title: "AirDrop", items: [("AirDrop", .airDrop)], groups: [.items, .folders]),
    ]
}

extension Config {
    func candidates(for group: Request.Group) -> [Item] {
        var result: [Item] = []
        func add(_ title: String, _ action: Action) { result.append(Item(title: title, enabled: false, action: action)) }
        func addCommands() {
            for command in commands { add(command.displayName, Action(type: .runCommand, command: command.id)) }
        }
        for app in apps { add("用 \(app.displayName) 打开", Action(type: .openApp, app: app.id)) }
        if group == .items { addCommands() }
        if group != .items {
            for folder in folders { add("前往 \(folder.displayName)", Action(type: .goTo, folder: folder.id)) }
        }
        if group != .container {
            for folder in folders {
                add("移动到 \(folder.displayName)", Action(type: .moveTo, folder: folder.id))
                add("复制到 \(folder.displayName)", Action(type: .copyTo, folder: folder.id))
            }
        }
        if group == .folders { addCommands() }
        if group == .container { add("新建文件", Action(type: .newFile)) }
        return result
    }

    func fileActionState(for entry: FileActionEntry) -> NSControl.StateValue {
        let states = entry.groups.flatMap { group in
            let list = menus[group.rawValue] ?? []
            return entry.items.map { spec in
                list.contains { $0.action.type == spec.kind && $0.enabled }
            }
        }
        guard states.contains(true) else { return .off }
        return states.allSatisfy { $0 } ? .on : .mixed
    }

    mutating func setFileAction(_ entry: FileActionEntry, enabled: Bool) {
        let kinds = Set(entry.items.map(\.kind))
        for group in entry.groups {
            var list = menus[group.rawValue] ?? []
            if enabled {
                for spec in entry.items {
                    if let index = list.firstIndex(where: { $0.action.type == spec.kind }) {
                        list[index].enabled = true
                    } else {
                        list.append(Item(title: spec.title, enabled: true, action: Action(type: spec.kind)))
                    }
                }
            } else {
                list.removeAll { kinds.contains($0.action.type) }
            }
            menus[group.rawValue] = list
        }
    }

    func sourceLabel(for action: Action) -> String {
        switch action.type {
        case .openApp:
            return "程序 · \(apps.first { $0.id == action.app }?.displayName ?? action.app ?? "")"
        case .goTo, .moveTo, .copyTo:
            let source = action.type == .goTo ? "文件夹" : "文件操作"
            return "\(source) · \(folders.first { $0.id == action.folder }?.displayName ?? action.folder ?? "")"
        case .cut, .paste, .copyPath, .copyName, .deletePermanently, .hide, .unhide, .toggleHiddenFiles, .newFolder:
            return "文件操作"
        case .runCommand:
            return "命令 · \(commands.first { $0.id == action.command }?.displayName ?? action.command ?? "")"
        case .airDrop:
            return "内置"
        case .newFile:
            return "新建文件 ›"
        }
    }

    func menuRows(for group: Request.Group) -> [MenuRow] {
        let existing = menus[group.rawValue] ?? []
        let actions = Set(existing.map(\.action))
        let missing = candidates(for: group).filter { !actions.contains($0.action) }
        return (existing + missing).enumerated().map { index, item in
            MenuRow(group: group, itemIndex: index < existing.count ? index : nil, item: item)
        }
    }

    static func groupState(_ rows: [MenuRow]) -> NSControl.StateValue {
        guard rows.contains(where: { $0.item.enabled }) else { return .off }
        return rows.allSatisfy { $0.item.enabled } ? .on : .mixed
    }

    mutating func setGroupEnabled(_ enabled: Bool, for group: Request.Group) {
        menus[group.rawValue] = menuRows(for: group).compactMap { row in
            guard enabled || row.itemIndex != nil else { return nil }
            var item = row.item; item.enabled = enabled; return item
        }
    }

    mutating func update(_ row: MenuRow, change: (inout Item) -> Void) {
        var items = menus[row.group.rawValue] ?? []
        if let index = row.itemIndex, items.indices.contains(index), items[index].action == row.item.action {
            change(&items[index])
        } else if let index = items.firstIndex(where: { $0.action == row.item.action }) {
            change(&items[index])
        } else {
            var item = row.item; change(&item); items.append(item)
        }
        menus[row.group.rawValue] = items
    }

    mutating func renameRow(_ row: MenuRow, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { update(row) { $0.title = trimmed } }
    }

    mutating func moveMenuItem(in group: Request.Group, from source: Int, to destination: Int) {
        guard var items = menus[group.rawValue],
              items.indices.contains(source), items.indices.contains(destination), source != destination else { return }
        items.insert(items.remove(at: source), at: destination)
        menus[group.rawValue] = items
    }
}

private enum TreeEntry: Identifiable {
    case group(Request.Group, NSControl.StateValue)
    case item(MenuRow)

    var id: String {
        switch self {
        case .group(let g, _): return "group:\(g.rawValue)"
        case .item(let row): return row.id
        }
    }
}

struct FileActionsPage: View {
    @Binding var config: Config

    var body: some View {
        GroupedBox {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(FileActionEntry.all.enumerated()), id: \.element.id) { index, entry in
                        HStack(spacing: 8) {
                            TriStateCheckbox(state: config.fileActionState(for: entry)) { enabled in
                                config.setFileAction(entry, enabled: enabled)
                            }
                            Text(entry.title).lineLimit(1)
                            Spacer(minLength: 12)
                            Text(entry.locationText).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 30)
                        .background(zebraBackground(index: index))
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

struct MenusPage: View {
    @Binding var config: Config
    @State private var expanded = Set(Request.Group.allCases)
    @State private var editingRowID: String?
    @State private var editingTitle = ""
    @State private var draggingRow: MenuRow?
    @FocusState private var focusedRowID: String?

    private var visibleEntries: [TreeEntry] {
        Request.Group.allCases.flatMap { group -> [TreeEntry] in
            let rows = config.menuRows(for: group)
            return [.group(group, Config.groupState(rows))] + (expanded.contains(group) ? rows.map(TreeEntry.item) : [])
        }
    }

    var body: some View {
        GroupedBox(description: "勾选要出现在右键菜单里的项，双击可改名，拖动可排序。") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { index, entry in
                        let stripe = zebraBackground(index: index)
                        switch entry {
                        case .group(let group, let state): groupHeader(for: group, state: state).background(stripe)
                        case .item(let row): itemRow(row).background(stripe)
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func groupHeader(for group: Request.Group, state: NSControl.StateValue) -> some View {
        let isExpanded = expanded.contains(group)
        return HStack(spacing: 8) {
            Button {
                if isExpanded { expanded.remove(group) } else { expanded.insert(group) }
            } label: {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 12, height: 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            TriStateCheckbox(state: state) { checked in config.setGroupEnabled(checked, for: group) }
            Text(group.displayName).fontWeight(.medium).lineLimit(1)
            Spacer()
        }
        .padding(.leading, 12).padding(.trailing, 14).frame(minHeight: 26)
    }

    @ViewBuilder
    private func itemRow(_ row: MenuRow) -> some View {
        let content = HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { row.item.enabled },
                set: { checked in config.update(row) { $0.enabled = checked } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            if editingRowID == row.id {
                TextField("", text: $editingTitle)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .focused($focusedRowID, equals: row.id)
                    .onSubmit { commitRename(row) }
                    .onExitCommand { cancelRename() }
                    .onChange(of: focusedRowID) { _, focused in
                        if focused != row.id, editingRowID == row.id { commitRename(row) }
                    }
            } else {
                Text(row.item.title)
                    .foregroundStyle(row.item.enabled ? .primary : .secondary)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        editingTitle = row.item.title
                        editingRowID = row.id; focusedRowID = row.id
                    }
            }

            Spacer(minLength: 8)
            Text(config.sourceLabel(for: row.item.action)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.leading, 44).padding(.trailing, 14).frame(minHeight: 26)

        if row.itemIndex != nil {
            content
                .onDrag { draggingRow = row; return NSItemProvider(object: row.id as NSString) }
                .onDrop(of: [.text], delegate: MenuRowDropDelegate(target: row, config: $config, dragging: $draggingRow))
        } else {
            content
        }
    }

    private func commitRename(_ row: MenuRow) { config.renameRow(row, to: editingTitle); cancelRename() }
    private func cancelRename() { editingRowID = nil; focusedRowID = nil }
}

private struct MenuRowDropDelegate: DropDelegate {
    let target: MenuRow
    @Binding var config: Config
    @Binding var dragging: MenuRow?

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging.group == target.group, dragging.item.action != target.item.action,
              let items = config.menus[target.group.rawValue],
              let fromIndex = items.firstIndex(where: { $0.action == dragging.item.action }),
              let toIndex = items.firstIndex(where: { $0.action == target.item.action }) else { return }
        config.moveMenuItem(in: target.group, from: fromIndex, to: toIndex)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: dragging?.group == target.group ? .move : .forbidden)
    }

    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

private struct TriStateCheckbox: NSViewRepresentable {
    let state: NSControl.StateValue
    let onToggle: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToggle: onToggle) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(checkboxWithTitle: "", target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.onToggle = onToggle
        context.coordinator.currentState = state
        button.allowsMixedState = (state == .mixed)
        button.state = state
    }

    final class Coordinator: NSObject {
        var onToggle: (Bool) -> Void
        var currentState: NSControl.StateValue = .off
        init(onToggle: @escaping (Bool) -> Void) { self.onToggle = onToggle }
        @objc func clicked(_ sender: NSButton) { onToggle(currentState != .on) }
    }
}
