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
    var displayName: String {
        FileManager.default.displayName(atPath: path)
    }
}

extension Config.NewFile {
    var displayName: String {
        if let title, !title.isEmpty { return title }
        return ext.isEmpty ? "未命名" : ext
    }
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
        let action = item.action
        let ref = action.app ?? action.folder ?? action.command ?? ""
        return "\(group.rawValue):\(action.type.rawValue):\(ref)"
    }
}

extension Config {
    func candidates(for group: Request.Group) -> [Item] {
        var result: [Item] = []
        func add(_ title: String, _ action: Action) {
            result.append(Item(title: title, enabled: false, action: action))
        }
        func addCommands() {
            for command in commands { add(command.displayName, Action(type: .runCommand, command: command.id)) }
        }
        for app in apps {
            add("用 \(app.displayName) 打开", Action(type: .openApp, app: app.id))
        }
        if group == .items { addCommands() }
        for folder in folders {
            let name = folder.displayName
            if group != .items { add("前往 \(name)", Action(type: .goTo, folder: folder.id)) }
            if group != .container {
                add("移动到 \(name)", Action(type: .moveTo, folder: folder.id))
                add("复制到 \(name)", Action(type: .copyTo, folder: folder.id))
            }
        }
        if group == .folders { addCommands() }
        if group == .container {
            add("新建文件", Action(type: .newFile))
            add("粘贴", Action(type: .paste))
        } else {
            add("AirDrop", Action(type: .airDrop))
            add("剪切", Action(type: .cut))
        }
        return result
    }

    func sourceLabel(for action: Action) -> String {
        switch action.type {
        case .openApp:
            let name = apps.first { $0.id == action.app }?.displayName ?? action.app ?? ""
            return "程序 · \(name)"
        case .goTo, .moveTo, .copyTo:
            let name = folders.first { $0.id == action.folder }?.displayName ?? action.folder ?? ""
            return "文件夹 · \(name)"
        case .runCommand:
            let name = commands.first { $0.id == action.command }?.displayName ?? action.command ?? ""
            return "命令 · \(name)"
        case .airDrop, .cut, .paste:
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
            var item = row.item
            item.enabled = enabled
            return item
        }
    }

    mutating func update(_ row: MenuRow, change: (inout Item) -> Void) {
        var items = menus[row.group.rawValue] ?? []
        if let index = row.itemIndex, items.indices.contains(index), items[index].action == row.item.action {
            change(&items[index])
        } else if let index = items.firstIndex(where: { $0.action == row.item.action }) {
            change(&items[index])
        } else {
            var item = row.item
            change(&item)
            items.append(item)
        }
        menus[row.group.rawValue] = items
    }

    mutating func renameRow(_ row: MenuRow, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { update(row) { $0.title = trimmed } }
    }

    mutating func moveMenuItem(in group: Request.Group, from source: Int, to destination: Int) {
        guard var items = menus[group.rawValue],
              items.indices.contains(source),
              items.indices.contains(destination),
              source != destination else { return }
        let moved = items.remove(at: source)
        items.insert(moved, at: destination)
        menus[group.rawValue] = items
    }
}

struct MenusPage: View {
    @Binding var config: Config
    @State private var expanded = Set(Request.Group.allCases)
    @State private var activeGroup = Request.Group.container
    @State private var editingRowID: String?
    @State private var editingTitle = ""
    @State private var draggingRow: MenuRow?
    @FocusState private var focusedRowID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("菜单").font(.headline)
            HStack(alignment: .top, spacing: 14) {
                treeView
                MenuPreview(config: config, group: activeGroup)
                    .frame(width: 192)
            }
        }
    }

    private var treeView: some View {
        let shape = RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Request.Group.allCases, id: \.self) { group in
                    let rows = config.menuRows(for: group)
                    groupHeader(for: group, state: Config.groupState(rows))
                    if expanded.contains(group) {
                        ForEach(rows) { row in
                            itemRow(row)
                        }
                    }
                    if group != Request.Group.allCases.last {
                        Divider().padding(.horizontal, 8).padding(.vertical, 4)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollContentBackground(.hidden)
        .padding(5)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(.separator))
    }

    private func groupHeader(for group: Request.Group, state: NSControl.StateValue) -> some View {
        let isExpanded = expanded.contains(group)
        let isActive = activeGroup == group
        return HStack(spacing: 6) {
            Button {
                activeGroup = group
                if isExpanded { expanded.remove(group) } else { expanded.insert(group) }
            } label: {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12, height: 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TriStateCheckbox(state: state) { checked in
                activeGroup = group
                config.setGroupEnabled(checked, for: group)
            }

            Text(group.displayName)
                .fontWeight(.medium)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: cardCornerRadius - 4, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            activeGroup = group
        }
    }

    @ViewBuilder
    private func itemRow(_ row: MenuRow) -> some View {
        let content = HStack(spacing: 6) {
            Toggle("", isOn: Binding(
                get: { row.item.enabled },
                set: { checked in
                    activeGroup = row.group
                    config.update(row) { $0.enabled = checked }
                }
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
                    .onChange(of: focusedRowID) { focused in
                        if focused != row.id, editingRowID == row.id {
                            commitRename(row)
                        }
                    }
            } else {
                Text(row.item.title)
                    .foregroundStyle(row.item.enabled ? .primary : .secondary)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        activeGroup = row.group
                        editingTitle = row.item.title
                        editingRowID = row.id
                        focusedRowID = row.id
                    }
            }

            Spacer(minLength: 8)

            Text(config.sourceLabel(for: row.item.action))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 30)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            activeGroup = row.group
        }

        if row.itemIndex != nil {
            content
                .onDrag {
                    activeGroup = row.group
                    draggingRow = row
                    return NSItemProvider(object: row.id as NSString)
                }
                .onDrop(of: [.text], delegate: MenuRowDropDelegate(
                    target: row,
                    config: $config,
                    dragging: $draggingRow
                ))
        } else {
            content
        }
    }

    private func commitRename(_ row: MenuRow) {
        config.renameRow(row, to: editingTitle)
        cancelRename()
    }

    private func cancelRename() {
        editingRowID = nil
        focusedRowID = nil
    }
}

private struct MenuRowDropDelegate: DropDelegate {
    let target: MenuRow
    @Binding var config: Config
    @Binding var dragging: MenuRow?

    func dropEntered(info: DropInfo) {
        guard let dragging,
              dragging.group == target.group,
              dragging.item.action != target.item.action,
              let items = config.menus[target.group.rawValue],
              let fromIndex = items.firstIndex(where: { $0.action == dragging.item.action }),
              let toIndex = items.firstIndex(where: { $0.action == target.item.action }) else { return }
        config.moveMenuItem(in: target.group, from: fromIndex, to: toIndex)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let dragging, dragging.group == target.group else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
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

        init(onToggle: @escaping (Bool) -> Void) {
            self.onToggle = onToggle
        }

        @objc func clicked(_ sender: NSButton) {
            onToggle(currentState != .on)
        }
    }
}

private struct MenuPreview: View {
    let config: Config
    let group: Request.Group

    var body: some View {
        let enabledItems = (config.menus[group.rawValue] ?? []).filter(\.enabled)
        let icons = enabledItems.map { icon(for: $0.action) }
        let hasAnyIcon = icons.contains { $0 != nil }
        VStack(alignment: .leading, spacing: 8) {
            Text("预览 · \(group.displayName)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    menuCard {
                        if enabledItems.isEmpty {
                            Text("无启用的菜单项")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 3)
                        } else {
                            ForEach(enabledItems.indices, id: \.self) { index in
                                let item = enabledItems[index]
                                HStack(spacing: 6) {
                                    if hasAnyIcon {
                                        if let img = icons[index] {
                                            Image(nsImage: img)
                                                .resizable()
                                                .frame(width: 16, height: 16)
                                        } else {
                                            Color.clear.frame(width: 16, height: 16)
                                        }
                                    }
                                    Text(item.title)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    if item.action.type == .newFile {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if enabledItems.contains(where: { $0.action.type == .newFile }) {
                        menuCard {
                            if config.newFiles.isEmpty {
                                Text("无新建文件")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 3)
                            } else {
                                ForEach(config.newFiles.indices, id: \.self) { index in
                                    Text(config.newFiles[index].displayName)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 3)
                                }
                            }
                        }
                        .padding(.leading, 16)
                    }
                }
                .padding(6)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func menuCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 1) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(.separator))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }

    private func icon(for action: Config.Action) -> NSImage? {
        switch action.type {
        case .openApp:
            return config.apps.first { $0.id == action.app && $0.showIcon }.map { NSWorkspace.shared.icon(forFile: $0.path) }
        case .goTo, .moveTo, .copyTo:
            return NSWorkspace.shared.icon(for: .folder)
        default:
            return nil
        }
    }
}
