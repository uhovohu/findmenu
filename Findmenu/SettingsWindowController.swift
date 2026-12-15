import AppKit
import SwiftUI

enum SettingsLayout {
    static let windowWidth: CGFloat = 580
    static let padding: CGFloat = 20
    static let columnSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 10
    static let groupSpacing: CGFloat = 18
}

enum SettingsPage: String, CaseIterable {
    case general, apps, folders, newFiles, commands, fileActions, menus

    var title: String {
        switch self {
        case .general: return "通用"
        case .apps: return "程序"
        case .folders: return "文件夹"
        case .newFiles: return "新建文件"
        case .commands: return "命令"
        case .fileActions: return "文件操作"
        case .menus: return "右键菜单"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .apps: return "square.grid.2x2"
        case .folders: return "folder"
        case .newFiles: return "doc.badge.plus"
        case .commands: return "apple.terminal"
        case .fileActions: return "doc.on.doc"
        case .menus: return "ellipsis.circle"
        }
    }

    /// 各图标在画布上的缩放与左下角相对画布中心的偏移（基于 20 号常规符号量出）。
    /// 圆形和竖长的图标高 24，方形的高约 21.8；「新建文件」以文件本体为准对齐，加号挂在左下。
    private var toolbarPlacement: (scale: CGFloat, dx: CGFloat, dy: CGFloat) {
        switch self {
        case .general: return (1.2, -14.1, -14.1)
        case .apps: return (1.2706, -14.61, -13.02)
        case .folders: return (1.2809, -17.45, -13.13)
        case .newFiles: return (1.1294, -15.53, -17.37)
        case .commands: return (1.2824, -17.95, -13.14)
        case .fileActions: return (1.0105, -12.63, -13.77)
        case .menus: return (1.2632, -14.21, -14.21)
        }
    }

    var toolbarImage: NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(config) else { return nil }
        let canvas: CGFloat = 32
        let placement = toolbarPlacement
        let drawSize = NSSize(width: symbol.size.width * placement.scale, height: symbol.size.height * placement.scale)
        let origin = NSPoint(x: canvas / 2 + placement.dx, y: canvas / 2 + placement.dy)
        let image = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
            symbol.draw(in: NSRect(origin: origin, size: drawSize))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = title
        return image
    }
}

@MainActor
final class SettingsWindowController {
    private let store = ConfigStore()
    private let onIconChange: () -> Void
    private var window: NSWindow?
    private var tabController: SettingsTabController?

    init(onIconChange: @escaping () -> Void) {
        self.onIconChange = onIconChange
    }

    func show() {
        store.reload()
        if window == nil {
            let controller = SettingsTabController(store: store, onIconChange: onIconChange)
            let win = NSWindow(contentViewController: controller)
            win.styleMask = [.titled, .closable]
            win.isReleasedWhenClosed = false
            win.title = SettingsPage.general.title
            win.center()
            tabController = controller
            window = win
        } else if window?.isVisible == false {
            tabController?.selectedTabViewItemIndex = 0
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
private final class SettingsTabController: NSTabViewController {
    private var hasAppeared = false

    init(store: ConfigStore, onIconChange: @escaping () -> Void) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        transitionOptions = []

        for page in SettingsPage.allCases {
            let root = AnyView(SettingsPageContainer {
                Self.content(for: page, store: store, onIconChange: onIconChange)
            })
            let host = NSHostingController(rootView: root)
            host.sizingOptions = [.preferredContentSize]
            host.title = page.title

            let item = NSTabViewItem(viewController: host)
            item.identifier = page.rawValue
            item.label = page.title
            item.image = page.toolbarImage
            addTabViewItem(item)
        }
        selectedTabViewItemIndex = 0
    }

    required init?(coder: NSCoder) { nil }

    override func viewWillAppear() {
        super.viewWillAppear()
        view.window?.toolbarStyle = .preference
        view.window?.toolbar?.displayMode = .iconAndLabel
        if let item = tabViewItems[safe: selectedTabViewItemIndex],
           let vc = item.viewController {
            view.window?.title = item.label
            resizeWindow(for: vc, animated: false)
        }
        hasAppeared = true
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard isViewLoaded, let item = tabViewItem, let vc = item.viewController else { return }
        view.window?.title = item.label
        resizeWindow(for: vc, animated: hasAppeared)
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        guard hasAppeared,
              tabViewItems[safe: selectedTabViewItemIndex]?.viewController === viewController else { return }
        resizeWindow(for: viewController, animated: false)
    }

    private func resizeWindow(for controller: NSViewController, animated: Bool) {
        guard let window = view.window else { return }
        let preferred = controller.preferredContentSize
        let fitted = preferred.height > 1 ? preferred : controller.view.fittingSize
        guard fitted.height > 1 else { return }

        let screenMax = (window.screen ?? NSScreen.main).map { floor($0.visibleFrame.height - 120) } ?? 760
        let contentSize = NSSize(
            width: SettingsLayout.windowWidth,
            height: min(screenMax, ceil(fitted.height))
        )
        var targetFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize))
        targetFrame.origin.x = window.frame.origin.x
        targetFrame.origin.y = window.frame.maxY - targetFrame.height
        guard abs(window.frame.width - targetFrame.width) > 0.5
            || abs(window.frame.height - targetFrame.height) > 0.5 else { return }
        window.setFrame(targetFrame, display: true, animate: animated)
    }

    @ViewBuilder
    private static func content(for page: SettingsPage, store: ConfigStore, onIconChange: @escaping () -> Void) -> some View {
        switch page {
        case .general: GeneralPage(store: store, onIconChange: onIconChange)
        case .apps: AppsPage(store: store)
        case .folders: FoldersPage(store: store)
        case .newFiles: NewFilesPage(store: store)
        case .commands: CommandsPage(store: store)
        case .fileActions: FileActionsPage(store: store)
        case .menus: MenusPage(store: store)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

struct SettingsPageContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(SettingsLayout.padding)
        .frame(width: SettingsLayout.windowWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsHelpButton: NSViewRepresentable {
    let destination: URL

    init(destination: URL = AppDelegate.repositoryURL) {
        self.destination = destination
    }

    final class HelpButton: NSButton {
        var destination: URL?
        @objc func openHelp() {
            if let destination { NSWorkspace.shared.open(destination) }
        }
    }

    func makeNSView(context: Context) -> HelpButton {
        let button = HelpButton()
        button.bezelStyle = .helpButton
        button.title = ""
        button.target = button
        button.action = #selector(HelpButton.openHelp)
        button.setAccessibilityLabel("帮助")
        return button
    }

    func updateNSView(_ button: HelpButton, context: Context) {
        button.destination = destination
    }
}

struct AddRemoveControl: NSViewRepresentable {
    let canRemove: Bool
    let onAdd: () -> Void
    let onRemove: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onAdd: onAdd, onRemove: onRemove) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        let plus = NSImage(systemSymbolName: "plus", accessibilityDescription: "添加")?
            .withSymbolConfiguration(config) ?? NSImage()
        let minus = NSImage(systemSymbolName: "minus", accessibilityDescription: "删除")?
            .withSymbolConfiguration(config) ?? NSImage()
        let control = NSSegmentedControl(
            images: [plus, minus],
            trackingMode: .momentary,
            target: context.coordinator,
            action: #selector(Coordinator.clicked(_:))
        )
        control.segmentStyle = .automatic
        control.setWidth(28, forSegment: 0)
        control.setWidth(28, forSegment: 1)
        control.setToolTip("添加", forSegment: 0)
        control.setToolTip("删除", forSegment: 1)
        control.setEnabled(canRemove, forSegment: 1)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentHuggingPriority(.required, for: .vertical)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.onAdd = onAdd
        context.coordinator.onRemove = onRemove
        control.setEnabled(canRemove, forSegment: 1)
    }

    @MainActor
    final class Coordinator: NSObject {
        var onAdd: () -> Void
        var onRemove: () -> Void
        init(onAdd: @escaping () -> Void, onRemove: @escaping () -> Void) {
            self.onAdd = onAdd; self.onRemove = onRemove
        }
        @objc func clicked(_ sender: NSSegmentedControl) {
            if sender.selectedSegment == 0 { onAdd() }
            else if sender.selectedSegment == 1 { onRemove() }
        }
    }
}

struct PageFooter: View {
    var caption: String? = nil

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if let caption {
                Text(caption)
                    .font(.system(size: NSFont.smallSystemFontSize))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            SettingsHelpButton().fixedSize()
        }
    }
}

struct NativeTableColumn {
    let id: String
    let title: String
    let width: CGFloat?
    let alignment: NSTextAlignment

    init(_ id: String, title: String = "", width: CGFloat? = nil, alignment: NSTextAlignment = .left) {
        self.id = id; self.title = title; self.width = width; self.alignment = alignment
    }
}

private let tableRowType = NSPasteboard.PasteboardType("com.uhovohu.findmenu.table-row")

struct NativeRowMove {
    let insertionRows: ClosedRange<Int>
    let move: (Int) -> Void
}

/// Bordered AppKit NSTableView with native headers, alternating rows, and selection.
struct NativeTable<RowID: Hashable>: NSViewRepresentable {
    let rowIDs: [RowID]
    let columns: [NativeTableColumn]
    var showsHeader: Bool = false
    var rowHeight: CGFloat = 26
    var emptyText: String? = nil
    @Binding var selection: RowID?
    var reorder: ((Int) -> NativeRowMove?)? = nil
    let cell: (Int, String) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor

        let table = NSTableView()
        table.style = .plain
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = rowHeight
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.selectionHighlightStyle = .regular
        table.headerView = showsHeader ? NSTableHeaderView() : nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        if reorder != nil {
            table.registerForDraggedTypes([tableRowType])
            table.setDraggingSourceOperationMask(.move, forLocal: true)
            table.draggingDestinationFeedbackStyle = .regular
        }

        for spec in columns {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(spec.id))
            col.title = spec.title
            col.headerCell.alignment = spec.alignment
            col.isEditable = false
            if let w = spec.width {
                col.width = w
                col.minWidth = w
                col.maxWidth = w
                col.resizingMask = []
            } else {
                col.minWidth = 120
                col.resizingMask = .autoresizingMask
            }
            table.addTableColumn(col)
        }

        scroll.documentView = table
        table.sizeLastColumnToFit()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        let oldIDs = context.coordinator.parent.rowIDs
        context.coordinator.parent = self
        if oldIDs != rowIDs {
            table.reloadData()
        } else {
            for row in 0..<table.numberOfRows {
                for (colIdx, col) in table.tableColumns.enumerated() {
                    if let host = table.view(atColumn: colIdx, row: row, makeIfNecessary: false) as? NSHostingView<AnyView> {
                        host.rootView = cell(row, col.identifier.rawValue)
                    }
                }
            }
        }
        syncSelection(in: table)
    }

    private func syncSelection(in table: NSTableView) {
        let targetRow = selection.flatMap { rowIDs.firstIndex(of: $0) }
        if let targetRow {
            if table.selectedRow != targetRow {
                table.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
            }
        } else if table.selectedRow != -1 {
            table.deselectAll(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: NativeTable

        init(parent: NativeTable) { self.parent = parent }

        func numberOfRows(in tableView: NSTableView) -> Int { parent.rowIDs.count }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard parent.reorder?(row) != nil else { return nil }
            let item = NSPasteboardItem()
            item.setString(String(row), forType: tableRowType)
            return item
        }

        private func drop(in table: NSTableView, info: NSDraggingInfo, row: Int,
                          operation: NSTableView.DropOperation) -> (() -> Void)? {
            guard operation == .above, info.draggingSource as? NSTableView === table,
                  let value = info.draggingPasteboard.string(forType: tableRowType),
                  let source = Int(value), parent.rowIDs.indices.contains(source),
                  let reorder = parent.reorder?(source), reorder.insertionRows.contains(row),
                  row != source, row != source + 1 else { return nil }
            let id = parent.rowIDs[source]
            return {
                reorder.move(row > source ? row - 1 : row)
                self.parent.selection = id
            }
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                       proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
            drop(in: tableView, info: info, row: row, operation: operation) == nil ? [] : .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                       dropOperation operation: NSTableView.DropOperation) -> Bool {
            guard let move = drop(in: tableView, info: info, row: row, operation: operation) else { return false }
            move()
            return true
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let colID = tableColumn?.identifier.rawValue, parent.rowIDs.indices.contains(row) else { return nil }
            let id = NSUserInterfaceItemIdentifier("cell:\(colID)")
            let view = parent.cell(row, colID)
            if let existing = tableView.makeView(withIdentifier: id, owner: nil) as? NSHostingView<AnyView> {
                existing.rootView = view
                return existing
            }
            let host = NSHostingView(rootView: view)
            host.identifier = id
            return host
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table = notification.object as? NSTableView else { return }
            let row = table.selectedRow
            let newID: RowID? = parent.rowIDs.indices.contains(row) ? parent.rowIDs[row] : nil
            if parent.selection != newID {
                DispatchQueue.main.async { self.parent.selection = newID }
            }
        }
    }
}

extension NativeTable {
    func borderedFrame(height: CGFloat) -> some View {
        self
            .frame(height: height)
            .overlay {
                if rowIDs.isEmpty, let emptyText {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .padding(.top, showsHeader ? 24 : 0)
                }
            }
            .overlay {
                Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
    }
}
