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
    var selectedMonoFontFamily: String?
    /// The manuscript's code font, which code without its own follows.
    var documentMonoFontFamily: String?
    /// The manuscript's text font, which prose without its own or its style's follows.
    var documentFontFamily: String?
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
    /// The manuscript's redefined paragraph styles and page, so style previews
    /// show each style as this document draws it.
    var documentStyles = DocumentStyles()
    var documentPalette: ManuscriptPalette = .screen
    var selectedHeadingLevel: Int? = 0
    var canSetHeadingLevel = false
    var paragraphAlignment: NSTextAlignment? = .left

    // Inside EditorSession
    var textZoom: CGFloat = 1.0
    @ObservationIgnored private var pinchBaseZoom: CGFloat?
    var isZooming: Bool = false
    var zoomHasChanged: Bool = false
    private var zoomHideTask: Task<Void, Never>?

    var isSymbolPopoverPresented = false


    var isBlockQuote = false
    var isCodeBlock = false

    var canSetBlockQuote = false
    var canSetCodeBlock = false
    var canSetBodyStyle: Bool { canSetHeadingLevel || isCodeBlock || (selectionContainsList && canSetListKind) }

    var selectedListKind: MarkdownListKind?
    var selectionContainsList = false
    var editingEquation: EquationDraft?
    var canSetListKind = false
    var canInsertTable = false
    var selectionInTable = false
    var selectedColumnAlignment: MarkdownRichText.TableAlignment?
    /// The caret or selection is in a pending change, so it can be accepted or rejected.
    var selectionInTrackedChange = false
    /// The manuscript holds pending changes, so Accept All and Reject All apply.
    var hasTrackedChanges = false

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
        let mono = view.codeFontSelection
        update(\.selectedFontFamily, font.family)
        update(\.selectedMonoFontFamily, mono.family)
        update(\.selectedFontSize, view.selectedFontSize)
        update(\.documentMonoFontFamily, view.document.style.manuscript.monoFontFamily)
        update(\.documentFontFamily, view.document.style.manuscript.fontFamily)
        let inCode = view.selectedInlineStyle.contains(.code) || view.codeSelection.isCode
        update(\.selectionMixesFonts, inCode ? mono.mixed : font.mixed)
        let color = view.colorSelection
        update(\.selectedTextColor, color.code)
        update(\.selectionMixesColors, color.mixed)
        let style = view.styleSelection
        update(\.selectedStyle, style.key)
        update(\.selectionModifiesStyle, style.isModified)
        update(\.canUpdateStyleFromSelection, view.canUpdateStyleFromSelection)
        update(\.selectedStyleFontFamily, style.key.flatMap { view.document.style.styles[$0].fontFamily })
        update(\.documentStyles, view.document.style.styles)
        update(\.documentPalette, view.document.style.theme)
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
        update(\.selectionInTrackedChange, view.selectionInTrackedChange)
        update(\.hasTrackedChanges, view.hasTrackedChanges)
        update(\.anchoredCommentIDs, view.anchoredCommentIDs)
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

    func adjustIndent(_ indent: Bool) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.adjustIndent(indent)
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

    /// `focusEditor` is false when the size field lost focus to another
    /// control (Tab, a click), so committing doesn't pull focus back.
    func setFontSize(_ size: CGFloat?, focusEditor: Bool = true) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        view.setFontSize(size)
        if focusEditor { window.makeFirstResponder(view) }
        updateFormattingState(from: view)
    }

    /// Begins scrubbing the size; returns the size the scrub starts from.
    func beginLiveFontSize() -> CGFloat? {
        (finder?.textView as? MarkdownRichTextView)?.beginLiveFontSize()
    }

    /// Shows a scrubbed size without adding an undo step.
    func previewFontSize(_ size: CGFloat) {
        guard let view = finder?.textView as? MarkdownRichTextView else { return }
        view.previewFontSize(size)
        updateFormattingState(from: view)
    }

    /// Ends a scrub, recording `size` as one undo step; nil leaves the text as it was.
    func endLiveFontSize(commit size: CGFloat?) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        view.endLiveFontSize(commit: size)
        window.makeFirstResponder(view)
        updateFormattingState(from: view)
    }

    func setFontFamily(_ family: String?) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setFontFamily(family)
        updateFormattingState(from: view)
    }

    func setMonoFontFamily(_ family: String?) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        view.setMonoFontFamily(family)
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

    func insertSymbol(_ symbol: String) {
        guard let view = finder?.textView as? MarkdownRichTextView,
              let window = view.window, view.isEditable else { return }
        window.makeFirstResponder(view)
        view.insertText(symbol, replacementRange: view.selectedRange())
        updateFormattingState(from: view)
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

    func promptInsertEquation(initialLatex: String = "", range: NSRange? = nil) {
        editingEquation = EquationDraft(range: range, latex: initialLatex)
    }

    @MainActor
    func commitEquation(_ draft: EquationDraft) {
        guard let view = finder?.textView as? MarkdownRichTextView,
              let window = view.window, view.isEditable else { return }
        window.makeFirstResponder(view)
        view.insertOrUpdateEquation(latex: draft.latex, at: draft.range)
        updateFormattingState(from: view)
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

    // MARK: - Tracked Changes

    /// Whether edits are tracked. The manuscript saves it (`FileBrowserModel.tracksChanges`);
    /// the workspace keeps the two in step.
    var isTrackingChanges = false {
        didSet {
            guard oldValue != isTrackingChanges else { return }
            (finder?.textView as? MarkdownRichTextView)?.isTrackingChanges = isTrackingChanges
        }
    }


    func toggleTrackChanges() {
        isTrackingChanges.toggle()
    }

    func acceptCurrentChange() { review { $0.acceptChangeAtSelection() } }

    func rejectCurrentChange() { review { $0.rejectChangeAtSelection() } }

    func acceptAllChanges() { review { $0.acceptTrackedChanges(in: nil) } }

    func rejectAllChanges() { review { $0.rejectTrackedChanges(in: nil) } }

    private func review(_ action: (MarkdownRichTextView) -> Void) {
        guard let view = finder?.textView as? MarkdownRichTextView, let window = view.window else { return }
        window.makeFirstResponder(view)
        action(view)
        updateFormattingState(from: view)
    }

    // MARK: - Comments

    /// The manuscript's comment threads. The manuscript saves them
    /// (`FileBrowserModel.comments`); the workspace keeps the two in step.
    var comments: [DocumentComment] = [] {
        didSet { (finder?.textView as? MarkdownRichTextView)?.updateCommentThreads(comments) }
    }
    /// Comments whose anchor is in the text: deleting one removes its anchor.
    var anchoredCommentIDs: Set<String> = []
    /// Anchored threads, open or resolved, in the order they were written.
    var anchoredComments: [DocumentComment] { comments.filter { anchoredCommentIDs.contains($0.id) } }
    var openComments: [DocumentComment] { anchoredComments.filter { !$0.isResolved } }
    var activeCommentID: String?
    /// The comments the popover pages through: those on the text it opened
    /// over, oldest first. One unless comments overlap there.
    var commentStack: [String] = []
    /// Shows the comment popover at a range of the text; the editor sets these.
    @ObservationIgnored var onPresentCommentPopover: ((String, NSRange) -> Void)?
    @ObservationIgnored var onDismissCommentPopover: (() -> Void)?

    func addCommentAtSelection() {
        review { view in
            let comment = DocumentComment()
            guard let range = view.applyCommentAnchor(id: comment.id) else { return }
            comments.append(comment)
            present(comment.id, among: view.commentIDs(in: range), at: range)
        }
    }

    /// Scrolls to a comment's text and opens its popover, with any comments overlapping it.
    func showComment(id: String) {
        review { view in
            guard let range = view.commentRanges(id: id).first else { return }
            view.scrollRangeToVisible(range)
            present(id, among: view.commentIDs(in: range), at: range)
        }
    }

    /// Opens the popover on the comments at a clicked character, the oldest first.
    func showComments(_ ids: [String], at range: NSRange) {
        guard let first = ordered(ids).first else { return }
        present(first, among: ids, at: range)
    }

    private func present(_ id: String, among ids: [String], at range: NSRange) {
        commentStack = ordered(ids)
        activeCommentID = id
        onPresentCommentPopover?(id, range)
    }

    /// Open threads in the order they were written.
    private func ordered(_ ids: [String]) -> [String] {
        comments.map(\.id).filter(ids.contains)
    }

    /// Pages the popover to the previous (-1) or next (+1) overlapping comment, wrapping around.
    func showAdjacentComment(_ step: Int) {
        guard commentStack.count > 1, let id = activeCommentID,
              let index = commentStack.firstIndex(of: id) else { return }
        activeCommentID = commentStack[(index + step + commentStack.count) % commentStack.count]
    }

    /// Marks threads resolved: their text keeps its anchor and a gray margin
    /// bubble but loses its tint. One undo step, recorded by the manuscript.
    func resolveComment(id: String) { setResolved(true, ids: [id]) }

    func resolveAllComment(ids: [String]) { setResolved(true, ids: ids) }

    func reopenComment(id: String) { setResolved(false, ids: [id]) }

    private func setResolved(_ resolved: Bool, ids: [String]) {
        let targets = Set(ids)
        var changed = comments
        for index in changed.indices where targets.contains(changed[index].id) { changed[index].isResolved = resolved }
        if changed != comments { comments = changed }
    }

    /// Removes the thread with its anchor, tint and margin bubble.
    func deleteComment(id: String) { deleteAllComments(ids: [id]) }

    /// Removes threads with their anchors, tints and margin bubbles, as one
    /// undo step. Undo brings the anchors back, and the threads with them;
    /// saving drops a deleted thread for good. The popover moves on to the
    /// next overlapping comment, or closes after the last.
    func deleteAllComments(ids: [String]) {
        guard !ids.isEmpty else { return }
        let targets = Set(ids)
        let first = commentStack.firstIndex(where: targets.contains) ?? 0
        commentStack.removeAll(where: targets.contains)
        if let active = activeCommentID, targets.contains(active) {
            activeCommentID = commentStack.isEmpty ? nil : commentStack[min(first, commentStack.count - 1)]
        }
        if activeCommentID == nil { onDismissCommentPopover?() }
        let name = ids.count == 1
            ? String(localized: "Delete Comment", comment: "Undo action name.")
            : String(localized: "Delete All Comments", comment: "Undo action name.")
        review { $0.removeCommentAnchors(ids: targets, actionName: name) }
    }

    func setCommentBody(_ body: String, for id: String) {
        guard let index = comments.firstIndex(where: { $0.id == id }), comments[index].body != body else { return }
        comments[index].body = body
    }

    func addReply(to commentID: String, body: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = comments.firstIndex(where: { $0.id == commentID }) else { return }
        comments[index].replies.append(CommentReply(body: trimmed))
    }

}

