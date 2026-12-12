import SwiftUI
import AppKit

struct NativeAppKitCSVTable: View {
    let columns: [String]
    let rows: [[String]]

    @State private var searchText: String = ""
    @State private var pageStart: Int = 0

    private let pageSize = 200

    private var visibleColumnIndices: [Int] {
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            guard !columns.isEmpty else { return [] }
            let start = min(pageStart, max(0, columns.count - 1))
            let end = min(start + pageSize, columns.count)
            return Array(start..<end)
        } else {
            return Array(
                columns.indices
                    .filter { columns[$0].localizedCaseInsensitiveContains(trimmed) }
                    .prefix(pageSize)
            )
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Filter \(columns.count) variables...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)

                if searchText.isEmpty && columns.count > pageSize {
                    Stepper(
                        "Cols \(pageStart + 1)–\(min(pageStart + pageSize, columns.count)) of \(columns.count)",
                        value: $pageStart,
                        in: 0...max(0, columns.count - pageSize),
                        step: pageSize
                    )
                    .monospacedDigit()
                }

                Spacer()

                Text("\(rows.count) rows • \(columns.count) vars")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            FastNSTableRepresentable(
                columns: columns,
                rows: rows,
                visibleColumnIndices: visibleColumnIndices
            )
        }
    }
}

private final class IndexedTableColumn: NSTableColumn {
    let dataColumnIndex: Int // -1 = row number column

    init(identifier: NSUserInterfaceItemIdentifier, dataColumnIndex: Int) {
        self.dataColumnIndex = dataColumnIndex
        super.init(identifier: identifier)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct FastNSTableRepresentable: NSViewRepresentable {
    let columns: [String]
    let rows: [[String]]
    let visibleColumnIndices: [Int]

    func makeCoordinator() -> Coordinator {
        Coordinator(columns: columns, rows: rows, visibleColumnIndices: visibleColumnIndices)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        let tableView = NSTableView()
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnResizing = true
        tableView.allowsColumnReordering = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        context.coordinator.rebuildColumns(on: tableView)
        scrollView.documentView = tableView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let tableView = scrollView.documentView as? NSTableView else { return }
        let coord = context.coordinator

        let dataChanged = coord.cachedRowCount != rows.count || coord.columns.count != columns.count
        let colsChanged = coord.visibleColumnIndices != visibleColumnIndices

        coord.columns = columns
        coord.rows = rows
        coord.cachedRowCount = rows.count
        coord.visibleColumnIndices = visibleColumnIndices

        if colsChanged || dataChanged {
            coord.rebuildColumns(on: tableView)
            tableView.reloadData()
        }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var columns: [String]
        var rows: [[String]]
        var cachedRowCount: Int
        var visibleColumnIndices: [Int]

        private let monoFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        init(columns: [String], rows: [[String]], visibleColumnIndices: [Int]) {
            self.columns = columns
            self.rows = rows
            self.cachedRowCount = rows.count
            self.visibleColumnIndices = visibleColumnIndices
        }

        private func makeFastTextCell(alignment: NSTextAlignment = .left) -> NSTextFieldCell {
            let cell = NSTextFieldCell()
            cell.font = monoFont
            cell.alignment = alignment
            cell.lineBreakMode = .byTruncatingTail
            cell.isEditable = false
            cell.isBordered = false
            cell.drawsBackground = false
            return cell
        }

        func rebuildColumns(on tableView: NSTableView) {
            while let last = tableView.tableColumns.last {
                tableView.removeTableColumn(last)
            }

            let rowCol = IndexedTableColumn(identifier: NSUserInterfaceItemIdentifier("RowNum"), dataColumnIndex: -1)
            rowCol.title = "#"
            rowCol.width = 56
            rowCol.minWidth = 44
            rowCol.maxWidth = 90
            rowCol.resizingMask = .userResizingMask
            rowCol.dataCell = makeFastTextCell(alignment: .right)
            tableView.addTableColumn(rowCol)

            for colIdx in visibleColumnIndices {
                let col = IndexedTableColumn(identifier: NSUserInterfaceItemIdentifier("\(colIdx)"), dataColumnIndex: colIdx)
                col.title = colIdx < columns.count ? columns[colIdx] : String(localized: "Column \(colIdx + 1)")
                col.width = 110
                col.minWidth = 50
                col.maxWidth = 600
                col.resizingMask = .userResizingMask
                col.dataCell = makeFastTextCell()
                tableView.addTableColumn(col)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            cachedRowCount
        }

        // Cell-based fast path: zero NSView allocations during vertical & horizontal scroll
        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
            guard let col = tableColumn as? IndexedTableColumn else { return nil }
            let idx = col.dataColumnIndex
            if idx == -1 {
                return "\(row + 1)"
            }
            let r = rows[row]
            return idx < r.count ? r[idx] : ""
        }
    }
}
