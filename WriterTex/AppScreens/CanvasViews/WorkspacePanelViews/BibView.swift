//
//  BibView.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/3/26.
//

import SwiftUI
import AppKit
import Foundation

struct BibliographyCanvas: View {
    @ObservedObject var library: BibLibrary
    /// Owned by the window so its toolbar search field filters this table.
    let browser: BibliographyBrowserModel

    /// Non-nil while the edit sheet is up; `.sheet(item:)` keys it to the entry.
    @State private var editingRow: BibliographyBrowserModel.Row?
    @State private var removingRow: BibliographyBrowserModel.Row?
    @State private var citationSearch = ""
    @State private var showsInspector = true
    let styleID: String



    var body: some View {
        BibliographyTable(rows: browser.rows) { browser.sort(by: $0, ascending: $1)
        } onSelect: { selectedRow in
            editingRow = selectedRow // Opens sheet exclusively on double-click
        }
        onDelete: { row in
            removingRow = row
        }
        onCopyCiteKey: { row in
            let ids = browser.selection.contains(row.id) ? browser.selection : [row.id]
            browser.copy(ids: ids, in: library)
        } onCopyFormattedCitation: { row in
            let ids = browser.selection.contains(row.id) ? browser.selection : [row.id]
            browser.copyFormattedCitation(ids: ids, in: library)
        }
        .ignoresSafeArea(edges: .top)
        .onReceive(library.$document) { browser.load($0) }
        .confirmationDialog("Delete this citation?", isPresented: Binding(
            get: { removingRow != nil }, set: { if !$0 { removingRow = nil } }
        )) {
            Button("Delete Citation", role: .destructive) {
                if let row = removingRow { library.delete(ids: [row.id]) }
                removingRow = nil
            }
            Button("Cancel", role: .cancel) { removingRow = nil }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = library.lastMessage {
                HStack {
                    Text(message).font(.callout)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { library.lastMessage = nil }
                        .labelStyle(.iconOnly)
                }
                .padding(8)
                .background(AppTheme.shared.paneBackground)
            }
        }
        .sheet(item: $editingRow) { row in
            if let entry = library.entries.first(where: { $0.id == row.id }) {
                ReferenceAuthoringSheet(entry: entry, library: library)
                    .presentationBackground(AppTheme.shared.paneBackground)
                    .presentationSizing(.form)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Edits one entry's raw BibTeX fields. The values are the LaTeX as written,
/// not `Citation`'s decoded display strings, so saving rewrites only what the
/// user changed and every other field survives byte-for-byte.
struct ReferenceDetailSheet: View {
    struct Field: Identifiable {
        let id = UUID()
        let name: String
        var value: String
    }

    let library: BibLibrary
    private let entryID: String
    /// The entry's source when the sheet opened. Saving is refused if the file
    /// no longer holds it, rather than overwriting a change made elsewhere.
    private let original: String
    /// Not editable yet: renaming a key would break every manuscript citing it.
    private let key: String
    /// The parser's known types, plus the entry's own when it is one the parser
    /// doesn't map (a biblatex `@dataset`, say), so opening the sheet never
    /// silently changes it.
    private let types: [String]
    @State private var type: String
    @State private var fields: [Field]

    @Environment(\.dismiss) private var dismiss

    init(entry: BibEntry, library: BibLibrary) {
        self.library = library
        entryID = entry.id
        key = entry.key
        original = library.document?.source(of: entry) ?? ""
        let raw = library.document?.rawEntry(entry)
        let type = (raw?.type ?? entry.entryType).lowercased()
        types = BibTeXParser.entryTypes.contains(type)
            ? BibTeXParser.entryTypes
        : (BibTeXParser.entryTypes + [type]).sorted()
        _type = State(initialValue: type)
        _fields = State(initialValue: (raw?.fieldOrder ?? []).map {
            Field(name: $0, value: raw?.fields[$0] ?? "")
        })
    }

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: $type) {
                    ForEach(types, id: \.self) { Text($0).tag($0) }
                }
            }
            Section("Fields") {
                ForEach($fields) { $field in
                    TextField(field.name, text: $field.value, axis: .vertical)
                        .lineLimit(1...6)
                        .focusEffectDisabled()
                        .foregroundStyle(Self.isBalanced(field.value) ? .primary : Color.red)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .toolbarBackground(AppTheme.shared.paneBackground, for: .windowToolbar)
        .toolbarBackgroundVisibility(.hidden)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(edge: .top, showsDivider: false) {
                Button("Cancel", systemImage: "xmark") { dismiss() }
                    .buttonStyle(.glassButton)
                Spacer()
                Button("Save", systemImage: "checkmark") {
                    library.replace(
                        id: entryID,
                        original: original,
                        with: BibDocument.source(
                            type: type,
                            key: key,
                            fields: fields.map {
                                ($0.name, $0.value)
                            }
                        )
                    )
                    dismiss()
                }
                .buttonStyle(.glassButton)
                .disabled(!canSave)
            }
        }
        .frame(minWidth: 480, minHeight: 600)
    }

    private var canSave: Bool {
        fields.allSatisfy { Self.isBalanced($0.value) }
    }

    /// Values are written inside `{…}`; an unbalanced brace would swallow the
    /// rest of the file. `\{` and `\}` are literal and don't count.
    static func isBalanced(_ value: String) -> Bool {
        var depth = 0
        var escaped = false
        for character in value {
            if escaped { escaped = false; continue }
            switch character {
            case "\\": escaped = true
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth < 0 { return false }
            default: break
            }
        }
        return depth == 0
    }
}

/// A Zotero/EndNote-style form over one entry: every field the entry's type
/// uses is shown under a type-specific label, filled or not, and switching the
/// type reshapes the form. Values are the LaTeX as written, keyed by BibTeX
/// field name, so changing type never loses data — a field the new type doesn't
/// use moves to "Other Fields" and is still saved.
struct ReferenceAuthoringSheet: View {
    let library: BibLibrary
    private let entryID: String
    /// The entry's source when the sheet opened. Saving is refused if the file
    /// no longer holds it, rather than overwriting a change made elsewhere.
    private let original: String
    /// Not editable yet: renaming a key would break every manuscript citing it.
    private let key: String
    /// The parser's known types, plus the entry's own when it is one the parser
    /// doesn't map (a biblatex `@dataset`, say), so opening the sheet never
    /// silently changes it.
    private let types: [String]
    /// The entry's fields as they were, in file order, so saving rewrites them
    /// where they stood and appends only what the form newly filled in.
    private let originalOrder: [String]
    private let originalValues: [String: String]
    @State private var type: String
    @State private var values: [String: String]

    @Environment(\.dismiss) private var dismiss

    init(entry: BibEntry, library: BibLibrary) {
        self.library = library
        entryID = entry.id
        key = entry.key
        original = library.document?.source(of: entry) ?? ""
        let raw = library.document?.rawEntry(entry)
        let type = (raw?.type ?? entry.entryType).lowercased()
        types = BibTeXParser.entryTypes.contains(type)
            ? BibTeXParser.entryTypes
            : (BibTeXParser.entryTypes + [type]).sorted()
        originalOrder = raw?.fieldOrder ?? []
        originalValues = raw?.fields ?? [:]
        _type = State(initialValue: type)
        _values = State(initialValue: raw?.fields ?? [:])
    }

    var body: some View {
        Form {
            Section {
                Picker("Item Type", selection: $type) {
                    ForEach(types, id: \.self) { Text(BibFieldSchema.label(forType: $0)).tag($0) }
                }
                LabeledContent("Citation Key", value: key)
            }
            Section("Info") {
                ForEach(schemaFields, id: \.name) { field in
                    fieldRow(label: field.label, name: field.name, required: field.required)
                }
            }
            if !otherFields.isEmpty {
                Section("Other Fields") {
                    ForEach(otherFields, id: \.self) { name in
                        fieldRow(label: name, name: name, required: false)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .toolbarBackgroundVisibility(.hidden)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(edge: .top, showsDivider: false) {
                Button("Cancel", systemImage: "xmark") { dismiss() }
                    .buttonStyle(.glassButton)
                Spacer()
                Button("Save", systemImage: "checkmark") {
                    library.replace(
                        id: entryID,
                        original: original,
                        with: BibDocument.source(
                            type: type,
                            key: key,
                            fields: savedFields
                        )
                    )
                    dismiss()
                }
                .buttonStyle(.glassButton)
                .disabled(!canSave)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
        .hardScrollEdge(for: .all)
        .frame(minWidth: 520, minHeight: 640)
    }

    private func fieldRow(label: String, name: String, required: Bool) -> some View {
        let value = binding(for: name)
        return TextField(text: value, prompt: required ? Text("Required") : nil, axis: .vertical) {
            Text(label)
        }
        .lineLimit(name == "abstract" ? 3...10 : 1...6)
        .focusEffectDisabled()
        .foregroundStyle(ReferenceDetailSheet.isBalanced(value.wrappedValue) ? .primary : Color.red)
    }

    private func binding(for name: String) -> Binding<String> {
        Binding { values[name] ?? "" } set: { values[name] = $0 }
    }

    private var schemaFields: [BibFieldSchema.Field] {
        BibFieldSchema.fields(for: type)
    }

    /// Fields the entry carries that the current type doesn't show — custom
    /// fields like `file`, or ones left behind by a type change. Only those
    /// holding a value; blanking one here drops it on save.
    private var otherFields: [String] {
        let shown = Set(schemaFields.map(\.name))
        let extras = originalOrder + values.keys.filter { !originalOrder.contains($0) }.sorted()
        return extras.filter { !shown.contains($0) && (originalValues[$0] != nil || values[$0]?.isEmpty == false) }
    }

    /// Original fields in file order, then newly filled ones in form order. A
    /// field is dropped when the user emptied it; one that was already empty
    /// in the file and left alone is kept, so untouched entries round-trip.
    private var savedFields: [(name: String, value: String)] {
        let keep: (String) -> Bool = { name in
            let value = values[name] ?? ""
            return !value.isEmpty || originalValues[name] == value
        }
        let existing = originalOrder.filter(keep)
        let added = (schemaFields.map(\.name) + otherFields)
            .filter { !originalOrder.contains($0) && keep($0) }
        return (existing + added).map { ($0, values[$0] ?? "") }
    }

    private var canSave: Bool {
        values.values.allSatisfy { ReferenceDetailSheet.isBalanced($0) }
    }
}

final class AlternatingTableView: NSTableView {
    var evenRowColor: NSColor = NSColor(AppTheme.shared.sidePaneBackground)
    var oddRowColor: NSColor = .clear

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged {
            tile()
            needsDisplay = true
            headerView?.needsDisplay = true
        }
    }

    override func drawBackground(inClipRect clipRect: NSRect) {
        oddRowColor.setFill()
        clipRect.fill()

        let step = rowHeight + intercellSpacing.height
        guard step > 0, !clipRect.isEmpty else { return }

        let firstRow = max(0, Int(floor(clipRect.minY / step)))
        let lastRow = Int(ceil(clipRect.maxY / step))
        guard firstRow <= lastRow else { return }

        evenRowColor.setFill()
        for row in firstRow...lastRow where row % 2 == 0 {
            let rowRect = NSRect(
                x: clipRect.minX,
                y: CGFloat(row) * step,
                width: clipRect.width,
                height: rowHeight
            )
            rowRect.intersection(clipRect).fill()
        }
    }
}

final class FittingScrollView: NSScrollView {
    private var lastWidth: CGFloat = 0

    override func layout() {
        super.layout()
        let currentWidth = contentView.bounds.width
        guard currentWidth > 0, currentWidth != lastWidth else { return }
        lastWidth = currentWidth

        if let table = documentView as? NSTableView {
            table.setFrameSize(NSSize(width: currentWidth, height: table.frame.height))
            table.sizeLastColumnToFit()
            table.tile()
            table.needsDisplay = true
            table.headerView?.needsDisplay = true
        }
    }
}



/// An `NSTableView` rather than SwiftUI's `Table`: rows are reused label views
/// over precomputed strings, and column resizing, reordering, header sorting
/// and remembered widths are native.
struct BibliographyTable: NSViewRepresentable {
    typealias Column = BibliographyBrowserModel.Column
    typealias Row = BibliographyBrowserModel.Row

    let rows: [Row]
    let onSort: (Column, Bool) -> Void

    let onSelect: (Row?) -> Void

    let onDelete: (Row) -> Void

    let onCopyCiteKey: (Row) -> Void
    let onCopyFormattedCitation: (Row) -> Void


    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSort: onSort,
            onSelect: onSelect,
            onDelete: onDelete,
            onCopyCiteKey: onCopyCiteKey,
            onCopyFormattedCitation: onCopyFormattedCitation
        )
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = AlternatingTableView()
        table.style = .fullWidth
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.allowsColumnResizing = true
        table.backgroundColor = .clear
        table.focusRingType = .none



        // 1. Tell AppKit to resize the LAST column or spread space naturally
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.autoresizingMask = [.width, .height]

        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(column.rawValue)))
            tableColumn.title = column.title
            tableColumn.headerCell.attributedStringValue = NSAttributedString(
                string: column.title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .bold),
                    .foregroundColor: NSColor(AppTheme.shared.foreground)
                ]
            )
            tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: String(column.rawValue), ascending: true)
            tableColumn.resizingMask = [.autoresizingMask, .userResizingMask]
            tableColumn.minWidth = 60
            table.addTableColumn(tableColumn)
        }
        // Both menus are AppKit menus filled in `menuNeedsUpdate(_:)`. A SwiftUI
        // `.contextMenu` on this view would claim right-clicks over the header
        // too, so the column menu would never open.
        let headerMenu = NSMenu(title: String(localized: "Columns"))
        headerMenu.autoenablesItems = false
        headerMenu.delegate = context.coordinator
        table.headerView?.menu = headerMenu

        let rowMenu = NSMenu()
        rowMenu.delegate = context.coordinator
        table.menu = rowMenu
        context.coordinator.tableView = table
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        // MARK: - THE HARDWARE INPUT FIX
        table.target = context.coordinator

        // 2. Double-clicks route straight to your onSelect sheet presentation pipeline
        table.doubleAction = #selector(Coordinator.handleNativeDoubleTap(_:))
        table.autosaveName = "BibliographyTable"
        table.autosaveTableColumns = true


        // 3. Force AppKit to calculate the natural boundaries across all flexible column masks

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false


        return scrollView
    }



    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        if let table = scrollView.documentView as? AlternatingTableView {
            table.evenRowColor = NSColor(AppTheme.shared.sidePaneBackground)
            table.oddRowColor = .clear
            table.needsDisplay = true
        }
        let coordinator = context.coordinator
        coordinator.onSort = onSort
        guard let table = scrollView.documentView as? NSTableView else { return }
        // Array == short-circuits on shared storage, so an update that didn't
        // touch the rows costs nothing here.
        guard coordinator.rows != rows else { return }
        // Keep the selection on the same entries when a sort moves them.
        let selected = Set(table.selectedRowIndexes.map { coordinator.rows[$0].id })
        coordinator.rows = rows
        table.reloadData()
        table.selectRowIndexes(IndexSet(rows.indices.filter { selected.contains(rows[$0].id) }),
                               byExtendingSelection: false)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var rows: [Row] = []
        var onSort: (Column, Bool) -> Void
        let onSelect: (BibliographyBrowserModel.Row?) -> Void
        let onDelete: (BibliographyBrowserModel.Row) -> Void
        let onCopyCiteKey: (BibliographyBrowserModel.Row) -> Void
        let onCopyFormattedCitation: (BibliographyBrowserModel.Row) -> Void
        weak var tableView: NSTableView?
        private static let cellID = NSUserInterfaceItemIdentifier("BibliographyCell")


        init(onSort: @escaping (BibliographyBrowserModel.Column, Bool) -> Void,
             onSelect: @escaping (BibliographyBrowserModel.Row?) -> Void,
             onDelete: @escaping (BibliographyBrowserModel.Row) -> Void,
             onCopyCiteKey: @escaping (BibliographyBrowserModel.Row) -> Void,
             onCopyFormattedCitation: @escaping (BibliographyBrowserModel.Row) -> Void) {
                 self.onSort = onSort
                 self.onSelect = onSelect
                 self.onDelete = onDelete
                 self.onCopyCiteKey = onCopyCiteKey
                 self.onCopyFormattedCitation = onCopyFormattedCitation
                 super.init()
             }
        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let index = tableColumn.flatMap({ Int($0.identifier.rawValue) }) else { return nil }
            // The table stretches the returned view to the full row height and a
            // bare text field draws its text at the top, so the label sits in a
            // cell view that centers it vertically.
            let cell = tableView.makeView(withIdentifier: Self.cellID, owner: nil) as? NSTableCellView ?? {
                let cell = NSTableCellView()
                cell.identifier = Self.cellID

                let label = NSTextField(labelWithString: "")
                label.usesSingleLineMode = true
                label.font = .systemFont(ofSize: 13)
                label.lineBreakMode = .byTruncatingTail
                label.translatesAutoresizingMaskIntoConstraints = false
                label.focusRingType = .none

                // Hovering a truncated title shows it in full.
                label.allowsExpansionToolTips = true

                cell.addSubview(label)
                cell.textField = label
                NSLayoutConstraint.activate([
                    label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                    label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
                return cell
            }()
            cell.textField?.stringValue = rows[row].cells[index]
            cell.textField?.font = .systemFont(ofSize: 13)
            cell.textField?.textColor = NSColor(AppTheme.shared.foreground)
            cell.textField?.focusRingType = NSFocusRingType.none
            return cell
        }

        // MARK: - Menus

        /// Rebuilt on every open, so check marks reflect the column state the
        /// autosave restored (it runs after `makeNSView` builds the menu) and the
        /// row items act on the row actually right-clicked.
        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let tableView else { return }
            menu.removeAllItems()
            if menu === tableView.headerView?.menu {
                let visibleCount = tableView.tableColumns.filter { !$0.isHidden }.count
                for column in tableView.tableColumns {
                    let item = NSMenuItem(title: column.title,
                                          action: #selector(toggleColumnVisibility(_:)),
                                          keyEquivalent: "")
                    item.target = self
                    item.representedObject = column
                    item.state = column.isHidden ? .off : .on
                    // The last visible column can't be hidden.
                    item.isEnabled = column.isHidden || visibleCount > 1
                    menu.addItem(item)
                }
            } else {
                let row = tableView.clickedRow
                guard row >= 0, row < rows.count else { return }
                let edit = NSMenuItem(title: String(localized: "Edit Citation"),
                                      action: #selector(editClickedRow(_:)), keyEquivalent: "")
                edit.target = self
                edit.representedObject = row
                menu.addItem(edit)
                menu.addItem(.separator())

                let delete = NSMenuItem(title: String(localized: "Delete Citation"),
                                        action: #selector(deleteClickedRow(_:)), keyEquivalent: "")
                delete.target = self
                delete.representedObject = row
                menu.addItem(delete)

                let copyCiteKey = NSMenuItem(
                    title: String(localized: "Copy Citation Key"),
                    action: #selector(copyCitationKey(_:)),
                    keyEquivalent: ""
                )
                copyCiteKey.target = self
                copyCiteKey.representedObject = row
                menu.addItem(copyCiteKey)

                let copyFormatted = NSMenuItem(
                    title: String(localized: "Copy Formatted Citation"),
                    action: #selector(copyFormattedCitation(_:)),
                    keyEquivalent: ""
                )
                copyFormatted.target = self
                copyFormatted.representedObject = row
                menu.addItem(copyFormatted)
            }
        }

        @objc func toggleColumnVisibility(_ sender: NSMenuItem) {
            guard let column = sender.representedObject as? NSTableColumn,
                  let tableView = column.tableView else { return }
            column.isHidden.toggle()
            tableView.sizeLastColumnToFit()
            tableView.tile()
        }

        @objc private func editClickedRow(_ sender: NSMenuItem) {
            guard let row = sender.representedObject as? Int, row < rows.count else { return }
            onSelect(rows[row])
        }

        @objc private func deleteClickedRow(_ sender: NSMenuItem) {
            guard let row = sender.representedObject as? Int, row < rows.count else { return }
            onDelete(rows[row])
        }


        // MARK: - Action Interface Routers


        @objc func handleNativeDoubleTap(_ sender: NSTableView) {
            let clickedRow = sender.clickedRow
            if clickedRow >= 0 && clickedRow < rows.count {
                // 🚀 EXCLUSIVE DOUBLE-CLICK TRIGGER: Launches your sheet view instantly
                onSelect(rows[clickedRow])
            }
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let descriptor = tableView.sortDescriptors.first,
                  let column = descriptor.key.flatMap(Int.init).flatMap(Column.init) else { return }
            onSort(column, descriptor.ascending)
        }

        @objc private func copyCitationKey(_ sender: NSMenuItem) {
            guard let row = sender.representedObject as? Int,
                  row >= 0, row < rows.count else { return }
            onCopyCiteKey(rows[row])
        }

        @objc private func copyFormattedCitation(_ sender: NSMenuItem) {
            guard let row = sender.representedObject as? Int,
                  row >= 0, row < rows.count else { return }
            onCopyFormattedCitation(rows[row])
        }
    }
}
