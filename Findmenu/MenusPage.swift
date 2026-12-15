import AppKit
import SwiftUI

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
        if group != .items { addCommands() }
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

    func fileActionTitle(for spec: (title: String, kind: Config.Action.Kind),
                         in groups: [Request.Group],
                         pending: [String: String] = [:]) -> String {
        for group in groups {
            if let item = menus[group.rawValue]?.first(where: { $0.action.type == spec.kind }) {
                return item.title
            }
        }
        return pending[spec.kind.rawValue] ?? spec.title
    }

    func fileActionDisplayTitle(for entry: FileActionEntry, pending: [String: String] = [:]) -> String {
        entry.items.map { fileActionTitle(for: $0, in: entry.groups, pending: pending) }.joined(separator: " / ")
    }

    mutating func setFileAction(_ entry: FileActionEntry, enabled: Bool, pending: inout [String: String]) {
        let kinds = Set(entry.items.map(\.kind))
        let resolvedTitles = enabled ? Dictionary(uniqueKeysWithValues: entry.items.map {
            ($0.kind, fileActionTitle(for: $0, in: entry.groups, pending: pending))
        }) : [:]
        for group in entry.groups {
            var list = menus[group.rawValue] ?? []
            if enabled {
                for spec in entry.items {
                    if let index = list.firstIndex(where: { $0.action.type == spec.kind }) {
                        list[index].enabled = true
                    } else {
                        list.append(Item(title: resolvedTitles[spec.kind] ?? spec.title, enabled: true, action: Action(type: spec.kind)))
                    }
                }
            } else {
                list.removeAll { kinds.contains($0.action.type) }
            }
            menus[group.rawValue] = list
        }
        if enabled {
            for spec in entry.items { pending.removeValue(forKey: spec.kind.rawValue) }
        }
    }

    mutating func renameFileAction(_ entry: FileActionEntry, to titles: [String], pending: inout [String: String]) {
        for (spec, rawTitle) in zip(entry.items, titles) {
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            var found = false
            for group in entry.groups {
                guard var list = menus[group.rawValue] else { continue }
                var changed = false
                for index in list.indices where list[index].action.type == spec.kind {
                    list[index].title = title
                    changed = true
                    found = true
                }
                if changed { menus[group.rawValue] = list }
            }
            if found {
                pending.removeValue(forKey: spec.kind.rawValue)
            } else {
                pending[spec.kind.rawValue] = title
            }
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

    static func reorder(_ entries: [TreeEntry], config: Binding<Config>) -> (Int) -> NativeRowMove? {
        { source in
            guard case .item(let row) = entries[source], let index = row.itemIndex else { return nil }
            let first = source - index
            // 组末的插入线与下一组标题上方是同一条线，算作本组末尾
            let last = first + (config.wrappedValue.menus[row.group.rawValue]?.count ?? 0)
            return NativeRowMove(insertionRows: first...last) { destination in
                config.wrappedValue.moveMenuItem(in: row.group, from: index, to: destination - first)
            }
        }
    }
}

struct FileActionsPage: View {
    @ObservedObject var store: ConfigStore
    @State private var selection: String?
    @State private var editingEntry: FileActionEntry?

    private static let columns = [
        NativeTableColumn("enabled", title: "启用", width: 48, alignment: .center),
        NativeTableColumn("action", title: "操作"),
        NativeTableColumn("location", title: "位置", width: 150),
    ]

    var body: some View {
        let selectedEntry = selection.flatMap { id in FileActionEntry.all.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: FileActionEntry.all.map(\.id),
                columns: Self.columns,
                showsHeader: true,
                selection: $selection
            ) { row, colID in
                let entry = FileActionEntry.all[row]
                switch colID {
                case "enabled":
                    return AnyView(
                        TriStateCheckbox(state: store.config.fileActionState(for: entry)) { enabled in
                            store.config.setFileAction(entry, enabled: enabled, pending: &store.pendingFileActionTitles)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    )
                case "location":
                    return AnyView(
                        Text(entry.locationText).foregroundStyle(.secondary).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                    )
                default:
                    return AnyView(
                        Text(store.config.fileActionDisplayTitle(for: entry, pending: store.pendingFileActionTitles)).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                    )
                }
            }
            .borderedFrame(height: 236)

            Button("编辑…") {
                editingEntry = selectedEntry
            }
            .disabled(selectedEntry == nil)

            PageFooter()
        }
        .sheet(item: $editingEntry) { entry in
            let fields: [RenameSheet.Field] = entry.items.count == 1
                ? [.init(label: "名称：", initialValue: store.config.fileActionTitle(for: entry.items[0], in: entry.groups, pending: store.pendingFileActionTitles))]
                : entry.items.map { .init(label: "\($0.title)：", initialValue: store.config.fileActionTitle(for: $0, in: entry.groups, pending: store.pendingFileActionTitles)) }
            RenameSheet(
                fields: fields,
                onSave: { titles in
                    store.config.renameFileAction(entry, to: titles, pending: &store.pendingFileActionTitles)
                    editingEntry = nil
                },
                onCancel: { editingEntry = nil }
            )
        }
    }
}

struct MenusPage: View {
    @ObservedObject var store: ConfigStore
    @State private var expanded = Set(Request.Group.allCases)
    @State private var selection: String?
    @State private var editingRow: MenuRow?

    private var visibleEntries: [TreeEntry] {
        Request.Group.allCases.flatMap { group -> [TreeEntry] in
            let rows = store.config.menuRows(for: group)
            return [.group(group, Config.groupState(rows))] + (expanded.contains(group) ? rows.map(TreeEntry.item) : [])
        }
    }

    var body: some View {
        let entries = visibleEntries
        let selectedMenuRow: MenuRow? = entries.lazy.compactMap { entry -> MenuRow? in
            guard case .item(let row) = entry, row.id == selection else { return nil }
            return row
        }.first
        VStack(alignment: .leading, spacing: 8) {
            NativeTable(
                rowIDs: entries.map(\.id),
                columns: [NativeTableColumn("menu")],
                selection: $selection,
                reorder: TreeEntry.reorder(entries, config: $store.config)
            ) { row, _ in
                switch entries[row] {
                case .group(let group, let state): return AnyView(groupHeader(for: group, state: state).padding(.horizontal, 8))
                case .item(let item): return AnyView(itemRow(item).padding(.horizontal, 8))
                }
            }
            .borderedFrame(height: 320)

            Button("编辑…") {
                editingRow = selectedMenuRow
            }
            .disabled(selectedMenuRow == nil)

            PageFooter(caption: "勾选要出现在右键菜单里的项，拖动可排序；选中后点「编辑…」可改名。")
        }
        .sheet(item: $editingRow) { row in
            RenameSheet(
                fields: [.init(label: "名称：", initialValue: row.item.title)],
                onSave: { titles in
                    if let title = titles.first { store.config.renameRow(row, to: title) }
                    editingRow = nil
                },
                onCancel: { editingRow = nil }
            )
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
            TriStateCheckbox(state: state) { checked in store.config.setGroupEnabled(checked, for: group) }
            Text(group.displayName).lineLimit(1)
            Spacer()
        }
    }

    private func itemRow(_ row: MenuRow) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { row.item.enabled },
                set: { checked in store.config.update(row) { $0.enabled = checked } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            Text(row.item.title)
                .foregroundStyle(row.item.enabled ? .primary : .secondary)
                .lineLimit(1)

            Spacer(minLength: 8)
            Text(store.config.sourceLabel(for: row.item.action)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.leading, 42)
    }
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
