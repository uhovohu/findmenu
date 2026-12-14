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

struct MenuRow: Identifiable, Equatable {
    let group: Request.Group
    let itemIndex: Int?
    let title: String
    let enabled: Bool
    let action: Config.Action
    let sourceLabel: String

    var id: String {
        let ref = action.app ?? action.folder ?? action.command ?? ""
        return "\(group.rawValue):\(action.type.rawValue):\(ref)"
    }
}

enum TriState: Equatable {
    case off, mixed, on
}

extension Config {
    func candidates(for group: Request.Group) -> [(title: String, action: Action)] {
        var result: [(String, Action)] = []
        switch group {
        case .container:
            for app in apps {
                result.append(("用 \(app.displayName) 打开", Action(type: .openApp, app: app.id)))
            }
            for folder in folders {
                result.append(("前往 \(folder.displayName)", Action(type: .goTo, folder: folder.id)))
            }
            result.append(("新建文件", Action(type: .newFile)))
            result.append(("粘贴", Action(type: .paste)))
        case .items:
            for app in apps {
                result.append(("用 \(app.displayName) 打开", Action(type: .openApp, app: app.id)))
            }
            for cmd in commands {
                result.append((cmd.displayName, Action(type: .runCommand, command: cmd.id)))
            }
            for folder in folders {
                result.append(("移动到 \(folder.displayName)", Action(type: .moveTo, folder: folder.id)))
                result.append(("复制到 \(folder.displayName)", Action(type: .copyTo, folder: folder.id)))
            }
            result.append(("AirDrop", Action(type: .airDrop)))
            result.append(("剪切", Action(type: .cut)))
        case .folders:
            for app in apps {
                result.append(("用 \(app.displayName) 打开", Action(type: .openApp, app: app.id)))
            }
            for folder in folders {
                result.append(("前往 \(folder.displayName)", Action(type: .goTo, folder: folder.id)))
                result.append(("移动到 \(folder.displayName)", Action(type: .moveTo, folder: folder.id)))
                result.append(("复制到 \(folder.displayName)", Action(type: .copyTo, folder: folder.id)))
            }
            for cmd in commands {
                result.append((cmd.displayName, Action(type: .runCommand, command: cmd.id)))
            }
            result.append(("AirDrop", Action(type: .airDrop)))
            result.append(("剪切", Action(type: .cut)))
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
        var rows = existing.enumerated().map { index, item in
            MenuRow(
                group: group,
                itemIndex: index,
                title: item.title,
                enabled: item.enabled,
                action: item.action,
                sourceLabel: sourceLabel(for: item.action)
            )
        }
        for candidate in candidates(for: group) where !existing.contains(where: { $0.action == candidate.action }) {
            rows.append(MenuRow(
                group: group,
                itemIndex: nil,
                title: candidate.title,
                enabled: false,
                action: candidate.action,
                sourceLabel: sourceLabel(for: candidate.action)
            ))
        }
        return rows
    }

    func groupState(for group: Request.Group) -> TriState {
        let rows = menuRows(for: group)
        let enabledCount = rows.filter(\.enabled).count
        if enabledCount == 0 { return .off }
        if enabledCount == rows.count { return .on }
        return .mixed
    }

    mutating func setGroupEnabled(_ enabled: Bool, for group: Request.Group) {
        var items = menus[group.rawValue] ?? []
        for index in items.indices {
            items[index].enabled = enabled
        }
        if enabled {
            for candidate in candidates(for: group) where !items.contains(where: { $0.action == candidate.action }) {
                items.append(Item(title: candidate.title, enabled: true, action: candidate.action))
            }
        }
        menus[group.rawValue] = items
    }

    mutating func setRowEnabled(_ enabled: Bool, row: MenuRow) {
        var items = menus[row.group.rawValue] ?? []
        if let index = row.itemIndex, items.indices.contains(index) {
            items[index].enabled = enabled
        } else if enabled {
            items.append(Item(title: row.title, enabled: true, action: row.action))
        }
        menus[row.group.rawValue] = items
    }

    mutating func renameRow(_ row: MenuRow, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var items = menus[row.group.rawValue] ?? []
        if let index = row.itemIndex, items.indices.contains(index) {
            items[index].title = trimmed
        } else {
            items.append(Item(title: trimmed, enabled: false, action: row.action))
        }
        menus[row.group.rawValue] = items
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
    @State private var expanded: Set<Request.Group>
    @State private var activeGroup: Request.Group
    @State private var editingRowID: String?
    @State private var editingTitle = ""
    @State private var draggingRow: MenuRow?
    @FocusState private var focusedRowID: String?

    init(
        config: Binding<Config>,
        initialExpanded: Set<Request.Group> = Set(Request.Group.allCases),
        initialGroup: Request.Group = .container
    ) {
        _config = config
        _expanded = State(initialValue: initialExpanded)
        _activeGroup = State(initialValue: initialGroup)
    }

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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Request.Group.allCases, id: \.self) { group in
                    groupHeader(for: group)
                    if expanded.contains(group) {
                        ForEach(config.menuRows(for: group)) { row in
                            itemRow(row)
                        }
                    }
                    if group != Request.Group.allCases.last {
                        Divider().padding(.vertical, 4)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }

    private func groupHeader(for group: Request.Group) -> some View {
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

            TriStateCheckbox(state: config.groupState(for: group)) { checked in
                activeGroup = group
                config.setGroupEnabled(checked, for: group)
            }

            Text(group.displayName)
                .fontWeight(.medium)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isActive ? Color.accentColor.opacity(0.1) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            activeGroup = group
        }
    }

    @ViewBuilder
    private func itemRow(_ row: MenuRow) -> some View {
        let content = HStack(spacing: 6) {
            Toggle("", isOn: Binding(
                get: { row.enabled },
                set: { checked in
                    activeGroup = row.group
                    config.setRowEnabled(checked, row: row)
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
                Text(row.title)
                    .foregroundStyle(row.enabled ? .primary : .secondary)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        activeGroup = row.group
                        editingTitle = row.title
                        editingRowID = row.id
                        focusedRowID = row.id
                    }
            }

            Spacer(minLength: 8)

            Text(row.sourceLabel)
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
        editingRowID = nil
        focusedRowID = nil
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
              dragging.action != target.action,
              let items = config.menus[target.group.rawValue],
              let fromIndex = items.firstIndex(where: { $0.action == dragging.action }),
              let toIndex = items.firstIndex(where: { $0.action == target.action }) else { return }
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
    let state: TriState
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
        switch state {
        case .off: button.state = .off
        case .mixed: button.state = .mixed
        case .on: button.state = .on
        }
    }

    final class Coordinator: NSObject {
        var onToggle: (Bool) -> Void
        var currentState: TriState = .off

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

    private var enabledItems: [Config.Item] {
        (config.menus[group.rawValue] ?? []).filter(\.enabled)
    }

    private var hasAnyIcon: Bool {
        enabledItems.contains { icon(for: $0.action) != nil }
    }

    private var hasNewFile: Bool {
        enabledItems.contains { $0.action.type == .newFile }
    }

    var body: some View {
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
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(Array(enabledItems.enumerated()), id: \.offset) { _, item in
                                HStack(spacing: 6) {
                                    if hasAnyIcon {
                                        if let img = icon(for: item.action) {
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
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                            }
                        }
                    }

                    if hasNewFile {
                        menuCard {
                            if config.newFiles.isEmpty {
                                Text("无新建文件")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                            } else {
                                ForEach(Array(config.newFiles.enumerated()), id: \.offset) { _, file in
                                    Text(file.displayName)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 3)
                                }
                            }
                        }
                        .padding(.leading, 16)
                    }
                }
                .padding(2)
            }
        }
    }

    private func menuCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            content()
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }

    private func icon(for action: Config.Action) -> NSImage? {
        switch action.type {
        case .openApp:
            return config.apps.first { $0.id == action.app }.map { NSWorkspace.shared.icon(forFile: $0.path) }
        case .goTo, .moveTo, .copyTo:
            return NSWorkspace.shared.icon(for: .folder)
        default:
            return nil
        }
    }
}
