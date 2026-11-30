import SwiftUI
import AppKit

/// The dataset belongs to the caller; this view owns only its variable search.
struct CSVPreviewView: View {
    let dataset: CSVDataset
    let session: EditorSession
    var onTypeChange: ((Int, CSVArrangement.VariableFlag?) -> Void)? = nil
    var onRulesChange: ((Int, CSVArrangement.Direction?, CSVArrangement.Filter) -> Void)? = nil
    var onRename: ((Int, String) -> Void)? = nil
    @State private var variableFilter = ""


    var body: some View {
        NativeCSVTable(dataset: dataset, session: session, revision: dataset.revision,
                       variableFilter: variableFilter.trimmingCharacters(in: .whitespaces),
                       onTypeChange: onTypeChange, onRulesChange: onRulesChange, onRename: onRename)
        .ignoresSafeArea(.container, edges: .top)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(showsDivider: false) {
                TextField("Filter \(dataset.columns.count) variables…", text: $variableFilter)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 260)
                    .glassOrMaterial(in: .capsule)
                Spacer()
                Text("\(dataset.rows.count) rows • \(dataset.columns.count) vars")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

final class CustomRowTableView: NSTableView {
    var evenRowColor: NSColor = NSColor(AppTheme.shared.sidePaneBackground)
    var oddRowColor: NSColor = .clear

    override func drawRow(_ row: Int, clipRect: NSRect) {
        // Draw custom background only if the row is not selected
        if !selectedRowIndexes.contains(row) {
            let color = (row % 2 == 0) ? evenRowColor : oddRowColor
            if color != .clear {
                color.setFill()
                rect(ofRow: row).fill()
            }
        }

        super.drawRow(row, clipRect: clipRect)
    }
}


/// AppKit owns scrolling, headers, column sizing/reordering, selection and the
/// field editor. The coordinator translates table positions to dataset indices.
struct NativeCSVTable: NSViewRepresentable {
    let dataset: CSVDataset
    let session: EditorSession
    let revision: Int
    let variableFilter: String
    var onTypeChange: ((Int, CSVArrangement.VariableFlag?) -> Void)?
    var onRulesChange: ((Int, CSVArrangement.Direction?, CSVArrangement.Filter) -> Void)?
    var onRename: ((Int, String) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {

        let table = CustomRowTableView()
        table.style = .plain
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .clear

        table.allowsColumnResizing = true
        table.allowsColumnReordering = true

        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.rowHeight = 22
        table.focusRingType = .none
        table.gridStyleMask = .solidVerticalGridLineMask
        table.allowsColumnSelection = true
        table.allowsMultipleSelection = true
        table.intercellSpacing = NSSize(width: 8, height: 2)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.selectCell(_:))
        table.doubleAction = #selector(Coordinator.editCell(_:))
        table.pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDefault)


        let scroll = CSVTableScrollView()
        scroll.additionalSafeAreaInsets.top = 40
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = true
        scroll.scrollerInsets = NSEdgeInsetsZero
        scroll.drawsBackground = false
        scroll.backgroundColor = .clear

        context.coordinator.table = table
        scroll.documentView = table

        let index = CSVCaseIndexRuler(scrollView: scroll, orientation: .verticalRuler)
        index.ruleThickness = max(44, CGFloat(String(max(1, dataset.rows.count)).count) * 8 + 16)
        index.clipsToBounds = true
        index.clientView = table
        index.reservedThicknessForMarkers = 0
        index.reservedThicknessForAccessoryView = 0
        index.dataset = dataset
        scroll.verticalRulerView = index
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.addSubview(scroll.indexCorner)
        scroll.tile()
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.editBegan(_:)),
                                               name: NSControl.textDidBeginEditingNotification, object: table)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.editChanged(_:)),
                                               name: NSControl.textDidChangeNotification, object: table)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.editEnded(_:)),
                                               name: NSControl.textDidEndEditingNotification, object: table)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(self)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.commitEditing()
        coordinator.popover?.close()
        let session = coordinator.owner.session
        if session.csvDataset === coordinator.owner.dataset {
            session.commitCSVEdit = nil
            session.csvDataset = nil
            session.csvSelectedPosition = nil
            session.selectedCell = ""
            session.hasPendingCSVEdit = false
        }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var owner: NativeCSVTable
        weak var table: NSTableView?
        var popover: NSPopover?
        private var displayedRevision = -1
        private var displayedColumns: [String] = []
        private var selectedColumn = 0
        // Capture file coordinates before a sort/filter can move the edited row.
        private var editingPosition: (row: Int, column: Int)?

        init(_ owner: NativeCSVTable) { self.owner = owner }
        deinit { NotificationCenter.default.removeObserver(self) }

        private var lastVariableFilter: String? = nil
        private var lastRuleThickness: CGFloat = 0

        func update(_ owner: NativeCSVTable) {
            if self.owner.dataset !== owner.dataset {
                commitEditing()
                displayedRevision = -1
                displayedColumns = []
                lastVariableFilter = nil
            }
            self.owner = owner
            owner.session.csvDataset = owner.dataset
            owner.session.commitCSVEdit = { [weak self] in self?.commitEditing() }
            guard let table else { return }

            // 1. Update ruler thickness BEFORE touching columns or reloading data,
            //    and ONLY when it actually changes.
            if let index = table.enclosingScrollView?.verticalRulerView as? CSVCaseIndexRuler {
                index.dataset = owner.dataset
                let newThickness = max(44, CGFloat(String(max(1, owner.dataset.rows.count)).count) * 8 + 16)
                if abs(newThickness - lastRuleThickness) > 0.5 {
                    lastRuleThickness = newThickness
                    index.ruleThickness = newThickness
                    index.invalidateHashMarks()
                    table.enclosingScrollView?.tile()
                }
                index.needsDisplay = true
            }

            // 2. Rebuild columns ONLY when column names change
            if displayedColumns != owner.dataset.columns {
                commitEditing()
                popover?.close()
                for column in table.tableColumns { table.removeTableColumn(column) }
                for index in owner.dataset.columns.indices {
                    let column = NSTableColumn(identifier: .init(String(index)))
                    let title = owner.dataset.columns[index]
                    column.title = title
                    column.headerCell.attributedStringValue = NSAttributedString(
                        string: title,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                            .foregroundColor: NSColor(AppTheme.shared.foreground)
                        ]
                    )
                    column.width = 150
                    column.minWidth = 44
                    column.isEditable = true
                    let cell = NSTextFieldCell()
                    cell.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                    cell.textColor = NSColor(
                        AppTheme.shared.foreground.mix(with: AppTheme.shared.card, by: 0.25)
                    )
                    cell.isEditable = true
                    cell.isScrollable = true
                    cell.lineBreakMode = .byTruncatingTail
                    cell.alignment = .right
                    column.dataCell = cell
                    table.addTableColumn(column)
                }
                displayedColumns = owner.dataset.columns
                lastVariableFilter = nil // Re-apply filter to new columns
            }

            // 3. Toggle column.isHidden ONLY when the filter text actually changed
            if lastVariableFilter != owner.variableFilter {
                lastVariableFilter = owner.variableFilter
                for column in table.tableColumns {
                    guard let index = Int(column.identifier.rawValue), index >= 0 else { continue }
                    let shouldHide = !owner.variableFilter.isEmpty &&
                        !owner.dataset.columns[index].localizedCaseInsensitiveContains(owner.variableFilter)
                    if column.isHidden != shouldHide {
                        column.isHidden = shouldHide
                    }
                }
                // Return to the leading edge. With automatic insets the clip view runs under
                // the index ruler, so the resting origin is -inset, not 0; let the clip view
                // clamp to it rather than sliding the first column under the ruler.
                if let scroll = table.enclosingScrollView {
                    let clip = scroll.contentView
                    var leading = clip.bounds
                    leading.origin.x = -.greatestFiniteMagnitude
                    let origin = NSPoint(x: clip.constrainBoundsRect(leading).origin.x, y: clip.bounds.origin.y)
                    if origin.x != clip.bounds.origin.x {
                        clip.scroll(to: origin)
                        scroll.reflectScrolledClipView(clip)
                    }
                }
            }

            // 4. Reload rows ONLY when dataset revision changes
            if displayedRevision != owner.dataset.revision {
                displayedRevision = owner.dataset.revision
                table.reloadData()
                if table.selectedRow < 0 && table.numberOfRows > 0 {
                    table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                }
            }

            publishSelection()
        }

        func numberOfRows(in tableView: NSTableView) -> Int { owner.dataset.arrangement.rowCount }

        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
            guard let column = tableColumn.flatMap({ Int($0.identifier.rawValue) }),
                  let source = owner.dataset.arrangement.storageRow(row) else { return nil }
            return owner.dataset.value(row: source, column: column)
        }

        @objc func editBegan(_ notification: Notification) {
            guard let table, table.editedColumn >= 0,
                  let column = Int(table.tableColumns[table.editedColumn].identifier.rawValue),
                  let source = owner.dataset.arrangement.storageRow(table.editedRow) else { return }
            editingPosition = (source, column)
            selectedColumn = column
            publishSelection()
        }

        func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
            guard let column = tableColumn.flatMap({ Int($0.identifier.rawValue) }), column >= 0,
                  let source = editingPosition?.row ?? owner.dataset.arrangement.storageRow(row) else { return }
            editingPosition = nil
            owner.session.hasPendingCSVEdit = false
            owner.dataset.setValue(object as? String ?? "", row: source, column: column)
            // AppKit already updates this cell. Reloading here would tear down
            // the next field editor opened by native Tab/Return navigation.
            if !owner.dataset.arrangement.affectsArrangement(column: column) {
                displayedRevision = owner.dataset.revision
            }
        }

        func commitEditing() {
            guard let table, table.editedRow >= 0 else { return }
            table.window?.makeFirstResponder(table)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            table?.abortEditing()
            editingPosition = nil
            owner.session.hasPendingCSVEdit = false
            if let table { table.window?.makeFirstResponder(table) }
            return true
        }

        @objc func editChanged(_ notification: Notification) {
            guard let position = editingPosition, let editor = table?.currentEditor() else { return }
            owner.session.hasPendingCSVEdit = editor.string != owner.dataset.value(row: position.row, column: position.column)
        }

        @objc func editEnded(_ notification: Notification) {
            editingPosition = nil
            owner.session.hasPendingCSVEdit = false
            publishSelection()
        }

        @objc func editCell(_ sender: NSTableView) {
            guard sender.clickedRow >= 0, sender.clickedColumn >= 0,
                  sender.tableColumns[sender.clickedColumn].isEditable else { return }
            sender.editColumn(sender.clickedColumn, row: sender.clickedRow, with: nil, select: true)
        }

        @objc func selectCell(_ sender: NSTableView) {
            if sender.clickedColumn >= 0,
               let column = Int(sender.tableColumns[sender.clickedColumn].identifier.rawValue), column >= 0 {
                selectedColumn = column
            }
            publishSelection()
        }

        func tableViewSelectionDidChange(_ notification: Notification) { publishSelection() }

        private func publishSelection() {
            guard let table else { return }
            let column = min(selectedColumn, max(0, owner.dataset.columns.count - 1))
            owner.session.csvSelectedPosition = (owner.dataset.arrangement.storageRow(table.selectedRow), column)
            owner.session.selectedCell = table.selectedRow >= 0 ? "\(table.selectedRow), \(column)" : ""
        }

        func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            guard let column = Int(tableColumn.identifier.rawValue), column >= 0,
                  let header = tableView.headerView else { return }
            commitEditing()
            popover?.close()
            let dataset = owner.dataset
            let menu = CSVColumnArrangementMenu(columnName: dataset.columns[column],
                direction: dataset.rules.direction(for: column), filter: dataset.rules.filter(for: column),
                variableType: dataset.columnTypes[column], inferredType: dataset.inferredTypes[column],
                onTypeChange: { [weak self] type in
                    dataset.columnTypes[column] = type
                    self?.owner.onTypeChange?(column, type)
                }, canRename: owner.onRename != nil,
                onRename: { [weak self] name in self?.owner.onRename?(column, name) }
            ) { [weak self] direction, filter in
                var rules = dataset.rules
                rules.set(column: column, direction: direction, filter: filter)
                dataset.apply(rules)
                self?.owner.onRulesChange?(column, direction, filter)
            }
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = NSHostingController(rootView: menu)
            self.popover = popover
            let position = tableView.tableColumns.firstIndex(of: tableColumn)!
            popover.show(relativeTo: header.headerRect(ofColumn: position), of: header, preferredEdge: .maxY)
        }
    }
}

final class TintedMaterialView: NSVisualEffectView {
    private let tintOverlay = NSView()

    init(tintColor: NSColor, alpha: CGFloat = 0.6) {
        super.init(frame: .zero)
        material = .hudWindow // Closest AppKit equivalent to SwiftUI .ultraThinMaterial
        blendingMode = .withinWindow
        state = .active

        tintOverlay.wantsLayer = true
        tintOverlay.layer?.backgroundColor = tintColor.withAlphaComponent(alpha).cgColor
        tintOverlay.autoresizingMask = [.width, .height]
        addSubview(tintOverlay)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateTint(_ color: NSColor, alpha: CGFloat = 0.6) {
        tintOverlay.layer?.backgroundColor = color.withAlphaComponent(alpha).cgColor
    }
}

/// Presentation-only case numbers. NSScrollView pins and scrolls its ruler;
/// coordinates come from the native table, never from a second row layout.
final class CSVCaseIndexRuler: NSRulerView {
    weak var dataset: CSVDataset?
    private let numberCell: NSTextFieldCell = {
        let cell = NSTextFieldCell()
        cell.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        cell.alignment = .right
        cell.textColor = NSColor(AppTheme.shared.foreground)
        return cell
    }()

    override var requiredThickness: CGFloat {
        return ruleThickness
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let table = clientView as? NSTableView, let dataset else { return }
        NSColor(AppTheme.shared.sidePaneBackground).setFill()
        bounds.fill()
        let visible = table.rows(in: table.visibleRect)
        if visible.location != NSNotFound {
            for row in visible.location..<NSMaxRange(visible) {
                guard let source = dataset.arrangement.storageRow(row) else { continue }
                let frame = convert(table.rect(ofRow: row), from: table)
                if row % 2 == 1 {
                    NSColor(AppTheme.shared.paneBackground).setFill()
                    NSRect(x: 0, y: frame.minY, width: frame.width, height: frame.height).fill()
                }
                let cellFrame = frame.insetBy(dx: 0, dy: table.intercellSpacing.height / 2)
                numberCell.stringValue = String(source + 1)
                numberCell.draw(withFrame: NSRect(x: 4, y: cellFrame.minY,
                                                  width: bounds.width - 12, height: cellFrame.height), in: self)
            }
        }

    }
}




/// Keep scrolled variable headers out of the blank ruler corner.
final class CSVTableScrollView: NSScrollView {
    let indexCorner: TintedMaterialView = {
        let corner = TintedMaterialView(tintColor: NSColor(AppTheme.shared.paneBackground))
        return corner
    }()

    private var lastLeadingInset: CGFloat = 0

    /// The clip view runs under the index ruler, which arrives as a leading content
    /// inset during tiling. AppKit shifts the origin for the top (header) inset but not
    /// this one, leaving the first column under the ruler; carry the delta ourselves.
    override func tile() {
        super.tile()
        let inset = contentView.contentInsets.left
        guard inset != lastLeadingInset else { return }
        let delta = inset - lastLeadingInset
        lastLeadingInset = inset
        var origin = contentView.bounds.origin
        origin.x -= delta
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        guard clipView === contentView, let ruler = verticalRulerView else { return }

        // The header's clip view carries the same leading inset but isn't moved
        // with the body when that inset changes; keep the variable names aligned.
        if let headerClip = (documentView as? NSTableView)?.headerView?.superview as? NSClipView,
           headerClip.bounds.origin.x != contentView.bounds.origin.x {
            headerClip.scroll(to: NSPoint(x: contentView.bounds.origin.x, y: headerClip.bounds.origin.y))
        }
        
        // Ruler tick caching cannot reuse pixels for case labels. Repaint the
        // whole viewport at the table's current offset, including live scroll.
        ruler.needsDisplay = false
        ruler.displayIfNeeded()
    }

    override func layout() {
        super.layout()
        guard let ruler = verticalRulerView, let header = (documentView as? NSTableView)?.headerView else { return }
        let band = convert(header.bounds, from: header)
        indexCorner.frame = NSRect(x: ruler.frame.minX, y: band.minY,
                                  width: ruler.frame.width, height: band.height)
    }
}

struct CSVColumnArrangementMenu: View {
    private let onChange: (CSVArrangement.Direction?, CSVArrangement.Filter) -> Void
    private let onTypeChange: (CSVArrangement.VariableFlag?) -> Void
    private let onRename: (String) -> Void

    @State private var columnName: String
    @State private var direction: CSVArrangement.Direction?
    @State private var filter: CSVArrangement.Filter
    @State private var variableType: CSVArrangement.VariableFlag?
    private let inferredType: CSVArrangement.VariableFlag?
    @FocusState private var nameFocused: Bool
    let canRename: Bool

    init(columnName: String,
         direction: CSVArrangement.Direction?,
         filter: CSVArrangement.Filter,
         variableType: CSVArrangement.VariableFlag? = nil,
         inferredType: CSVArrangement.VariableFlag? = nil,
         onTypeChange: @escaping (CSVArrangement.VariableFlag?) -> Void = { _ in },
         canRename: Bool,
         onRename: @escaping (String) -> Void = { _ in },
         onChange: @escaping (CSVArrangement.Direction?, CSVArrangement.Filter) -> Void) {
        self.onChange = onChange
        self.onTypeChange = onTypeChange
        self.onRename = onRename
        _columnName = State(initialValue: columnName)
        _direction = State(initialValue: direction)
        _filter = State(initialValue: filter)
        _variableType = State(initialValue: variableType)
        self.inferredType = inferredType
        self.canRename = canRename
    }

    private var hasRules: Bool { direction != nil || filter.isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !canRename {
                HStack {
                    Text(columnName)
                        .font(.headline)
                        .foregroundStyle(Color.foreground)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    TextField("Untitled Column", text: $columnName)
                        .textFieldStyle(.plain)
                        .font(.headline)
                        .lineLimit(1)
                        .foregroundStyle(Color.foreground)
                        .focused($nameFocused)
                        .onSubmit { onRename(columnName) }
                        .onChange(of: nameFocused) { if !nameFocused { onRename(columnName) } }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()

            Picker("Variable type", selection: $variableType) {
                Text(inferredType.map { String(localized: "Automatic (\($0.displayName))", comment: "%@ is the variable type read from the cells.") } ?? String(localized: "Automatic")).tag(nil as CSVArrangement.VariableFlag?)
                ForEach(CSVArrangement.VariableFlag.allCases) { type in
                    Text(type.displayName).tag(Optional(type))
                }
            }
            .help("Automatic reads the type from the cells. A type set here is saved with the notebook; the CSV itself is never converted.")

            Text("Sort")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Sort", selection: $direction) {
                Text("None").tag(nil as CSVArrangement.Direction?)
                Text("A→Z").tag(CSVArrangement.Direction.ascending)
                Text("Z→A").tag(CSVArrangement.Direction.descending)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider()

            Text("Filter")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Condition", selection: $filter.condition) {
                ForEach(CSVArrangement.Condition.allCases) { condition in
                    Text(condition.displayName).tag(condition)
                }
            }
            .labelsHidden()

            if filter.condition.needsValue {
                TextField("Value", text: $filter.value)
                    .textFieldStyle(.plain)
            }

            Divider()

            Button("Clear Column Rules") {
                direction = nil
                filter = CSVArrangement.Filter()
            }
            .disabled(!hasRules)
        }
        .focusEffectDisabled()
        .padding(12)
        .frame(width: 230)
        .tint(Color.accentColor)
        .onDisappear { onRename(columnName) }
        .onChange(of: variableType) { _, value in onTypeChange(value) }
        .onChange(of: direction) { _, newValue in onChange(newValue, filter) }
        .onChange(of: filter) { _, newValue in onChange(direction, newValue) }
    }
}
