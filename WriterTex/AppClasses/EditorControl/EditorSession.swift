import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The UI bridge belongs to one editor, so toolbar actions never reach
/// another window through the application-wide responder chain.
@Observable final class EditorSession {
    @ObservationIgnored var csvDataset: CSVDataset?
    @ObservationIgnored var commitCSVEdit: (() -> Void)?
    @ObservationIgnored var csvSelectedPosition: (row: Int?, column: Int)?
    /// The open manuscript's finder; nil while a table or preview is showing.
    var finder: TextFinder?
    var findTextView: NSTextView? { finder?.textView }
    var hasPendingCSVEdit = false
    /// The grid's selected cell, pushed in by the grid: an AppKit view's
    /// state can't be observed, so reading the native table would never re-render.
    var selectedCell = ""
    var selectedInlineStyle: MarkdownInlineStyle = []
    var selectedHighlightColor: String?
    var preferredHighlightColor: String?
    /// The selection's chosen font family; nil is the style's own.
    var selectedCapitalization: ManuscriptStyle.Capitalization? = .asTyped
    var selectedFontSize: CGFloat? = 14
    var selectedFontFamily: String?
    var selectionMixesFonts = false
    /// The selection's chosen text color as a `#RRGGBBAA` code; nil is its role's own.
    var selectedTextColor: String?
    var selectionMixesColors = false
    /// The selection's paragraph style; nil when it spans several.
    var selectedStyle: ParagraphStyleKey? = .body
    /// Whether the selection overrides its style, shown as a `*` by its name.
    var selectionModifiesStyle = false
    var canUpdateStyleFromSelection = true
    /// The font family the selection's style sets; nil is the system font.
    var selectedStyleFontFamily: String?
    var selectedHeadingLevel: Int? = 0
    var canSetHeadingLevel = false
    var paragraphAlignment: NSTextAlignment? = .left

    // Inside EditorSession
    var textZoom: CGFloat = 1.0
    @ObservationIgnored private var pinchBaseZoom: CGFloat?
    var isZooming: Bool = false
    var zoomHasChanged: Bool = false
    private var zoomHideTask: Task<Void, Never>?


    var isBlockQuote = false
    var isCodeBlock = false

    var canSetBlockQuote = false
    var canSetCodeBlock = false
    var canSetBodyStyle: Bool { canSetHeadingLevel || isCodeBlock || (selectionContainsList && canSetListKind) }

    var selectedListKind: MarkdownListKind?
    var selectionContainsList = false
    var canSetListKind = false
    var canInsertTable = false
    var selectionInTable = false
    var selectedColumnAlignment: MarkdownRichText.TableAlignment?
    /// The project's bibliography, so the editor can resolve the citations it
    /// shows. Weak: the window's session control owns it.
    @ObservationIgnored weak var bibliography: BibLibrary?
    /// Entries by key, and the .bib text they were parsed from. Rebuilt on the
    /// first lookup after a reparse: an unchanged document shares its text's
    /// storage, so checking it is a pointer comparison, not a scan.
    @ObservationIgnored private var index: (text: String, entries: [String: BibEntry])?

    private var entriesByKey: [String: BibEntry] {
        guard let document = bibliography?.document else { return [:] }
        if let index, index.text == document.text { return index.entries }
        // The first entry for each key wins, as BibTeX resolves a repeated key.
        let entries = Dictionary(document.entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        index = (document.text, entries)
        return entries
    }
    /// Set by the editor hosting this session; moves its caret and scroll position.
    @ObservationIgnored @MainActor var onJumpToLocation: ((Int) -> Void)?
    @MainActor func jump(to location: Int) {
        onJumpToLocation?(location)
    }

    var selectedTableCell: String { selectedCell }

    /// The entries a marker such as `[@smith2020, p. 3; @doe99]` cites, in its
    /// order. Keys the bibliography doesn't hold are left out.
    func entries(cited marker: String) -> [BibEntry] {
        guard marker.hasPrefix("["), marker.hasSuffix("]"),
              let citation = PandocCitations.parse(cluster: String(marker.dropFirst().dropLast())) else { return [] }
        let entries = entriesByKey
        return citation.cites.compactMap { entries[$0.id] }
    }

    /// Runs on every keystroke and caret move. Observation invalidates on any
    /// write, so only values that changed are written: re-rendering the toolbar
    /// for each key resets the pointer over the text.
    func updateFormattingState(from view: MarkdownRichTextView) {
        update(\.selectedInlineStyle, view.selectedInlineStyle)
        update(\.selectedHighlightColor, view.selectedHighlightColor)
        update(\.selectedCapitalization, view.selectedCapitalization)
        let font = view.fontSelection
        update(\.selectedFontFamily, font.family)
        update(\.selectedFontSize, view.selectedFontSize)
        update(\.selectionMixesFonts, font.mixed)
        let color = view.colorSelection
        update(\.selectedTextColor, color.code)
        update(\.selectionMixesColors, color.mixed)
        let style = view.styleSelection
        update(\.selectedStyle, style.key)
        update(\.selectionModifiesStyle, style.isModified)
        update(\.canUpdateStyleFromSelection, view.canUpdateStyleFromSelection)
        update(\.selectedStyleFontFamily, style.key.flatMap { view.document.style.styles[$0].fontFamily })
        let heading = view.headingSelection
        update(\.selectedHeadingLevel, heading.level)
        update(\.canSetHeadingLevel, heading.canApply)
        let quote = view.quoteSelection
        update(\.isBlockQuote, quote.isQuoted)
        update(\.canSetBlockQuote, quote.canApply)
        let code = view.codeSelection
        update(\.isCodeBlock, code.isCode)
        update(\.canSetCodeBlock, code.canApply)
        let list = view.listSelection
        update(\.selectedListKind, list.kind)
        update(\.selectionContainsList, list.containsList)
        update(\.canSetListKind, list.canApply)
        update(\.canInsertTable, view.canInsertTable)
        update(\.selectionInTable, view.selectionInTable)
        update(\.selectedColumnAlignment, view.selectedColumnAlignment)
        update(\.paragraphAlignment, view.currentParagraphAlignment)
        update(\.textZoom, view.textZoomScale)
    }

    func update<Value: Equatable>(_ property: ReferenceWritableKeyPath<EditorSession, Value>, _ value: Value) {
        if self[keyPath: property] != value { self[keyPath: property] = value }
    }

    func setTextZoom(_ scale: CGFloat) {
        guard scale.isFinite else { return }
        let clamped = min(max(scale, 0.5), 3.0)
        guard abs(clamped - textZoom) > 0.0001 else { return }

        update(\.textZoom, clamped)
        (finder?.textView as? MarkdownRichTextView)?.setTextZoom(textZoom)

        isZooming = true
        zoomHasChanged = abs(clamped - 1.0) > 0.0001

        zoomHideTask?.cancel()
        zoomHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.isZooming = false
        }
    }



    /// Recognizer magnification is cumulative; always resolve it against the
    /// scale at gesture start, not the last rendered or snapped value.
    func handleTextPinch(_ state: NSGestureRecognizer.State, magnification: CGFloat) {
        switch state {
        case .began: pinchBaseZoom = textZoom
        case .changed, .ended: break
        default:
            pinchBaseZoom = nil
            return
        }
        defer { if state == .ended { pinchBaseZoom = nil } }
        guard let base = pinchBaseZoom, magnification.isFinite else { return }
        let target = min(max(base * (1 + magnification), 0.5), 3)
        let milestone = [CGFloat(1), 1.5, 2, 2.5].first { abs(target - $0) <= 0.045 }
        let snapped = milestone ?? target
        guard snapped != textZoom else { return }
        if milestone != nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        setTextZoom(snapped)
    }

    func alignColumn(_ alignment: MarkdownRichText.TableAlignment) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.alignColumn(alignment)
        updateFormattingState(from: view)
    }
    func alignParagraph(_ alignment: NSTextAlignment) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        if view.selectionInTable {
            switch alignment {
            case .left, .natural: view.alignColumn(.left)
            case .center: view.alignColumn(.center)
            case .right: view.alignColumn(.right)
            default: return
            }
        } else {
            view.setParagraphAlignment(alignment)
        }
        updateFormattingState(from: view)
    }

    func insertTable() {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.insertTable()
        updateFormattingState(from: view)
    }

    func editTable(_ edit: MarkdownTableEdit) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.editTable(edit)
        updateFormattingState(from: view)
    }

    func setListKind(_ kind: MarkdownListKind) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setListKind(kind)
        updateFormattingState(from: view)
    }

    func setBodyStyle() {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setBodyStyle()
        updateFormattingState(from: view)
    }

    func setBlockQuote(_ enabled: Bool) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setBlockQuote(enabled)
        updateFormattingState(from: view)
    }
    func setCodeBlock(_ enabled: Bool) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setCodeBlock(enabled)
        updateFormattingState(from: view)
    }

    func setInlineStyle(_ inline: MarkdownInlineStyle, enabled: Bool) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setInlineStyle(inline, enabled: enabled, highlightColor: preferredHighlightColor)
        updateFormattingState(from: view)
    }

    /// Each chip changes only selected text, or the ink used at the caret.
    func toggleHighlight(_ swatch: ManuscriptPalette.HighlightSwatch) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window,
              let color = swatch.fill.sRGBColorCode else { return }
        let enabled = view.selectedHighlightColor != color
        preferredHighlightColor = color
        window.makeFirstResponder(view)
        view.setInlineStyle(.highlight, enabled: enabled, highlightColor: color)
        updateFormattingState(from: view)
        view.undoManager?.setActionName(String(localized: "Highlight", comment: "Undo action name."))
    }

    func setCapitalization(_ rule: ManuscriptStyle.Capitalization) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setCapitalization(rule)
        updateFormattingState(from: view)
    }

    func setFontSize(_ size: CGFloat?) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        view.setFontSize(size)
        window.makeFirstResponder(view)
        updateFormattingState(from: view)
    }

    func setFontFamily(_ family: String?) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setFontFamily(family)
        updateFormattingState(from: view)
    }

    /// Colors the selection, or what's typed next. Leaves focus in the color
    /// panel, which sends a change for every step of a drag.
    func setTextColor(_ code: String?) {
        guard let view = finder?.textView as? MarkdownRichTextView else { return }
        view.setTextColor(code)
        updateFormattingState(from: view)
    }

    /// Redefines the selection's style from its formatting, for the whole document.
    func updateStyleFromSelection() {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.updateStyleFromSelection()
        updateFormattingState(from: view)
    }

    /// Clears the selection's overrides, returning it to its style.
    func revertToStyle() {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.revertToStyle()
        updateFormattingState(from: view)
    }

    /// Whether a manuscript editor is showing, for commands that need one.
    var hasManuscriptEditor: Bool {
        (finder?.textView as? MarkdownRichTextView)?.onInsertCitation != nil
    }

    func insertCitation() {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.onInsertCitation?()
    }

    func setHeadingLevel(_ level: Int) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setHeadingLevel(level)
        updateFormattingState(from: view)
    }

    /// Whether this editor's inline Find & Replace bar is showing.
    var isFindBarPresented = false
    /// The last find command's outcome: "3 of 12", "Not found", or an error.
    var findMessage: String?

    /// Bumped every time the find field should take focus, so pressing ⌘F again
    /// while the bar is already open still moves the caret back into it.
    private(set) var findFocusRequest = 0

    func csvAnalysisSnapshot(scope: CSVAnalysisSnapshot.Scope = .allRows) throws -> CSVAnalysisSnapshot {
        commitCSVEdit?()
        guard let csvDataset else { throw CSVAnalysisError.noTable }
        return csvDataset.analysisSnapshot(scope: scope)
    }

    func csvSelection() -> (row: Int?, column: Int)? {
        commitCSVEdit?()
        return csvSelectedPosition
    }

    @MainActor
    func promptInsertFigure() {
        guard canInsertTable, let view = finder?.textView as? MarkdownRichTextView,
              let window = view.window else { return }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        panel.beginSheetModal(for: window) { response in
            guard response == .OK, self.finder?.textView === view, let url = panel.url,
                  let image = NSImage(contentsOf: url) else { return }

            let alt = url.deletingPathExtension().lastPathComponent
            self.insertFigure(image: image, alt: alt, source: url.path)
        }
    }

    /// File imports and generated diagrams share the manuscript's embedded-figure path.
    @MainActor
    @discardableResult
    func insertFigure(image: NSImage, alt: String, source: String = "") -> Bool {
        guard let view = finder?.textView as? MarkdownRichTextView,
              let window = view.window, view.isEditable, view.canInsertTable else { return false }
        window.makeFirstResponder(view)
        let inserted = view.insertFigure(image: image, alt: alt, url: source)
        updateFormattingState(from: view)
        return inserted
    }

    /// Reveals the find bar and puts focus in its search field.
    func find() {
        guard let textView = findTextView else { return }

        // Seed the field from the selection, the way ⌘F does elsewhere on the
        // platform — but only on the way in, so re-invoking it does not discard
        // a search the user has already typed. Regex is switched off with it
        // because literal selections routinely contain metacharacters.
        if !self.isFindBarPresented {
            let selection = (textView.string as NSString).substring(with: textView.selectedRange())
            if !selection.isEmpty, !selection.contains(where: \.isNewline) {
                FindStrings.shared.findString = selection
                UserDefaults.standard[.findUsesRegularExpression] = false
            }
        }

        self.isFindBarPresented = true
        self.findFocusRequest += 1
    }

    /// Hides the find bar and hands focus back to the text view.
    func dismissFind() {
        self.isFindBarPresented = false
        self.findMessage = nil
        guard let textView = findTextView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    /// Runs a find action against this editor and no other.
    func performFind(_ action: FindAction) {
        finder?.perform(action)
    }

    /// Runs the search-as-you-type pass for this editor.
    func incrementalSearch() {
        finder?.incrementalSearch()
    }
}

extension FocusedValues {
    /// The key window's editor, so menu-bar commands act on that window only.
    @Entry var editorSession: EditorSession?
}
