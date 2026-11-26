import AppKit
import SwiftUI
@testable import WriterTex

@main
struct CSVIntegrationChecks {
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        let original = CSVTable(columns: ["Name", "Notes"], rows: [
            ["quoted \"name\"", "comma, newline\nnext"], ["", "line\r\nbreak"], ["", ""]
        ])
        let roundTrip = CSVEngine.parse(CSVEngine.generate(from: original))
        check(roundTrip.columns == original.columns && roundTrip.rows == original.rows,
              "CSV serialization preserves quotes, delimiters, newlines and empty cells")
        check(CSVEngine.parse("A\n\"\"").rows == [[""]], "Quoted empty final records survive parsing")

        let session = EditorSession()
        var published: CSVTable?
        let dataset = CSVDataset(CSVTable(columns: ["Name", "Value"], rows: [["old", "1"], ["next", "2"]]))
        dataset.onEdit = { published = $0 }
        let host = NSHostingView(rootView: CSVPreviewView(dataset: dataset, session: session).frame(width: 800, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        for _ in 0..<20 {
            host.layoutSubtreeIfNeeded()
            if nativeTable(in: host) != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard let grid = nativeTable(in: host) else { fatalError("Grid did not mount") }
        window.makeFirstResponder(grid)
        NSApplication.shared.activate()
        session.commitCSVEdit?()
        grid.editColumn(0, row: 0, with: nil, select: true)
        try await Task.sleep(for: .milliseconds(50))
        guard let editor = window.firstResponder as? NSTextView else { fatalError("Native editing did not open the field editor") }
        editor.insertText("edited \"name\"", replacementRange: editor.selectedRange())
        check(session.hasPendingCSVEdit && published == nil, "Typing marks a pending edit before the cell is committed")
        editor.insertNewline(nil)
        check(published?.rows[0][0] == "edited \"name\"" && !session.hasPendingCSVEdit,
              "Return commits the field editor and publishes its latest text")
        published = nil
        session.commitCSVEdit?()
        grid.editColumn(0, row: 0, with: nil, select: true)
        let cancelEditor = window.firstResponder as! NSTextView
        cancelEditor.insertText("discard", replacementRange: cancelEditor.selectedRange())
        cancelEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        check(!session.hasPendingCSVEdit && published == nil,
              "Escape discards the draft without publishing it")
        session.commitCSVEdit?()
        grid.editColumn(0, row: 0, with: nil, select: true)
        let tabEditor = window.firstResponder as! NSTextView
        tabEditor.insertText("tabbed", replacementRange: tabEditor.selectedRange())
        tabEditor.insertTab(nil)
        try await Task.sleep(for: .milliseconds(50))
        check(window.firstResponder is NSTextView, "Tab commits and opens the next cell")
        check(published?.rows[0][0] == "tabbed", "Tab publishes the edited table to the model")
        _ = grid.abortEditing()
        session.commitCSVEdit?()
        grid.editColumn(0, row: 0, with: nil, select: true)
        let pending = window.firstResponder as! NSTextView
        pending.insertText("analysis edit", replacementRange: pending.selectedRange())
        let live = try session.csvAnalysisSnapshot()
        check(live.table.rows[0][0] == "analysis edit" && !session.hasPendingCSVEdit,
              "Analysis snapshot commits the active cell before reading data")

        dataset.replace(with: CSVTable(columns: ["Renamed", "Value"], rows: [["fresh", "9"], ["other", "3"]]))
        try await Task.sleep(for: .milliseconds(50))
        check(grid.tableColumns[0].title == "Renamed" &&
              grid.dataSource?.tableView?(grid, objectValueFor: grid.tableColumns[0], row: 0) as? String == "fresh",
              "Same-size external replacements refresh headers and values")
        grid.moveColumn(1, toColumn: 0)
        grid.editColumn(0, row: 0, with: nil, select: true)
        let reorderedEditor = window.firstResponder as! NSTextView
        reorderedEditor.insertText("12", replacementRange: reorderedEditor.selectedRange())
        _ = try session.csvAnalysisSnapshot()
        check(dataset.rows[0] == ["fresh", "12"], "Editing a reordered column writes its dataset index")
        var sortedRules = CSVArrangement.Rules()
        sortedRules.set(column: 1, direction: .ascending, filter: .init())
        dataset.apply(sortedRules)
        try await Task.sleep(for: .milliseconds(50))
        grid.editColumn(0, row: 0, with: nil, select: true)
        let sortedEditor = window.firstResponder as! NSTextView
        sortedEditor.insertText("20", replacementRange: sortedEditor.selectedRange())
        _ = try session.csvAnalysisSnapshot()
        check(dataset.rows[1][1] == "20" && dataset.arrangement.visibleRows == [0, 1],
              "Editing a sorted row targets its original record before re-sorting")
        let revision = dataset.revision
        window.setContentSize(NSSize(width: 600, height: 350))
        grid.scrollRowToVisible(1)
        try await Task.sleep(for: .milliseconds(50))
        check(dataset.revision == revision, "Resizing and scrolling do not mutate or rearrange the dataset")

        dataset.replace(with: CSVTable(columns: (0..<12).map { "Variable \($0)" },
                                       rows: (0..<100).map { row in (0..<12).map { "\(row)-\($0)" } }))
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        let scroll = grid.enclosingScrollView!
        let index = scroll.verticalRulerView as! CSVCaseIndexRuler
        check(grid.tableColumns.count == dataset.columns.count && grid.tableColumns.allSatisfy { $0.identifier.rawValue != "-1" },
              "Case numbers are outside the data table")
        let pinnedX = index.convert(index.bounds, to: host).minX
        grid.scrollColumnToVisible(11)
        grid.scrollRowToVisible(80)
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        check(scroll.contentView.bounds.minX > 0 && scroll.contentView.bounds.minY > 0 &&
              index.convert(index.bounds, to: host).minX == pinnedX,
              "The case index stays pinned during horizontal and vertical scrolling")
        let headerFrame = index.convert(grid.headerView!.bounds, from: grid.headerView!)
        check(index.bounds.intersects(headerFrame), "The blank ruler corner occupies the native header band")
        check(index.dataset === dataset && dataset.analysisSnapshot().table.columns.count == 12,
              "Index numbers never enter analysis or serialized data")
        // Compare live backing pixels with a complete redraw after fractional
        // scrolls in both directions: stale ruler labels must not accumulate.
        index.wantsLayer = true
        for offset: CGFloat in [600.5, 613, 637.5, 650, 626.5, 602, 0, 713.5] {
            scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await Task.sleep(for: .milliseconds(20))
            let livePixels = backingPixels(index)
            index.needsDisplay = true
            index.displayIfNeeded()
            check(livePixels == backingPixels(index), "Live ruler matches a clean redraw at scroll offset \(offset)")
        }

        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/writertex-case-index.png"))

        let analysisSession = EditorSession()
        let independent = CSVDataset(CSVTable(columns: ["value", "value"], rows: [
            ["1", "10"], ["", "20"], ["bad", "30"], ["Inf"], ["5", "50"]
        ]))
        independent.columnTypes[0] = .numeric
        analysisSession.csvDataset = independent
        var rules = CSVArrangement.Rules()
        rules.set(column: 0, direction: nil, filter: CSVArrangement.Filter(condition: .doesNotContain, value: "bad"))
        independent.apply(rules)
        let all = try analysisSession.csvAnalysisSnapshot()
        let visible = try analysisSession.csvAnalysisSnapshot(scope: .visibleRows)
        check(all.sourceRows == [0, 1, 2, 3, 4] && visible.sourceRows == [0, 1, 3, 4],
              "All-row snapshots preserve file order; filtered snapshots preserve record identity")
        let numeric = try visible.numericColumn(at: 0)
        check(numeric.values == [1, nil, nil, 5] && numeric.missingRows == [1] && numeric.invalidRows == [3],
              "Numeric inputs retain row alignment and distinguish blanks from non-finite values")
        let second = try visible.numericColumn(at: 1)
        check(second.values == [10, 20, nil, 50] && second.missingRows == [3],
              "Duplicate headers use column indices and short rows become missing values")
        check(visible.columnTypes[0] == .numeric, "Column type hints reach analysis snapshots")
        independent.setValue("999", row: 0, column: 0)
        check(visible.table.rows[0][0] == "1", "Later edits do not mutate an analysis snapshot")
        rules.set(column: 1, direction: .descending, filter: CSVArrangement.Filter())
        independent.apply(rules)
        let sorted = try analysisSession.csvAnalysisSnapshot(scope: .visibleRows)
        check(sorted.sourceRows == [4, 1, 0, 3], "Analysis follows sorted display order without losing original row indices")
        let exported = CSVEngine.parse(visible.csvText)
        check(exported.rows == visible.table.rows, "Analysis CSV serializes exactly the captured rows")
        do {
            _ = try visible.numericColumn(at: 99)
            preconditionFailure("Invalid column should fail")
        } catch CSVAnalysisError.invalidColumn { }
        analysisSession.csvDataset = nil
        do {
            _ = try analysisSession.csvAnalysisSnapshot()
            preconditionFailure("Closed CSV should not remain available for analysis")
        } catch CSVAnalysisError.noTable { }
        print("All CSV integration checks passed")
    }

    @MainActor static func nativeTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { nativeTable(in: $0) }.first
    }

    @MainActor static func backingPixels(_ view: NSView) -> Data {
        let scale = view.window!.backingScaleFactor
        let width = Int(ceil(view.bounds.width * scale)), height = Int(ceil(view.bounds.height * scale))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        view.layer!.render(in: context)
        return Data(bytes: context.data!, count: width * height * 4)
    }

    static func check(_ value: Bool, _ description: String) {
        precondition(value, description)
        print("PASS: \(description)")
    }
}
