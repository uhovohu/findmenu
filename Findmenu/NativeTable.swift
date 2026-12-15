import AppKit
import SwiftUI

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
struct NativeTable<RowID: Equatable>: NSViewRepresentable {
    let rowIDs: [RowID]
    let columns: [NativeTableColumn]
    var showsHeader: Bool = false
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
        table.rowHeight = 24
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
