import AppKit
import SwiftUI

/// The native editor keeps edits in NSTextStorage. Encoding to RTFD happens
/// only when a save or view handoff needs it.
struct RichMarkdownEditor: NSViewRepresentable {
    let richData: Data
    let model: FileBrowserModel
    @Binding var editorIsFocused: Bool
    let session: EditorSession
    var fileURL: URL?
    /// Read here, so the view that makes the editor follows Appearance changes.
    var palette = ManuscriptPalette.screen
    /// The paragraph styles the document redefined.
    var styles = DocumentStyles()
    /// A document window's, so typing marks the document edited and Edit ▸ Undo
    /// reaches it. Without one the editor keeps its own.
    var undoManager: UndoManager?
    /// Room left under the text for a bar floating over the editor's bottom edge.
    var bottomInset: CGFloat = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> EditorScrollContainer {
        let textView = MarkdownRichTextView(usingTextLayoutManager: false)
        let scrollView = NSScrollView()
        textView.document = MarkdownRichText(baseURL: fileURL?.deletingLastPathComponent(),
                                             style: MarkdownStyleSheet.editor(.screen, styles: styles))

        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.drawsBackground = false
        // The page is paper, light whatever the app's appearance. Only the
        // scroll view carries it, so the toolbar backing follows the window.
        scrollView.appearance = NSAppearance(named: .aqua)
        // No layer of its own: the transparent text and selection draw into the
        // clip view's page, which repaints them cleanly.
        textView.importsGraphics = true
        scrollView.wantsLayer = true
        scrollView.contentView.wantsLayer = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.allowsDocumentBackgroundColorChange = true
        textView.textContainerInset.width = 60
        textView.textContainerInset.height = 24
        textView.isVerticallyResizable = true
        textView.writingToolsBehavior = .limited
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        scrollView.backgroundColor = palette.page
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 10_000_000)
        // AppKit owns wrapping and vertical growth as the scroll view resizes.
        textView.textContainer?.containerSize = NSSize(width: 0, height: 10_000_000)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        // Native contiguous layout keeps document height stable while scrolling.
        textView.layoutManager?.allowsNonContiguousLayout = false
        textView.layoutManager?.backgroundLayoutEnabled = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.scrollsDynamically = true
        // The clip view paints the page, so it runs under the toolbar and
        // bottom bar with the text instead of coming from a SwiftUI backdrop.
        scrollView.drawsBackground = true
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        // SwiftUI's safe area doesn't reach AppKit; insets come from `bottomInset`.
        scrollView.automaticallyAdjustsContentInsets = true
        scrollView.additionalSafeAreaInsets.bottom = 32
        scrollView.scrollerInsets = .init(top: 0, left: 0, bottom: 0, right: 0)
        

        context.coordinator.textView = textView
        textView.onInsertCitation = { [weak coordinator = context.coordinator] in coordinator?.showInsertionPanel() }
        textView.onStylesChange = { [weak coordinator = context.coordinator] in coordinator?.saveStyles($0) }
        session.onJumpToLocation = { [weak coordinator = context.coordinator] in coordinator?.jump(to: $0) }
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        context.coordinator.load(richData)
        textView.updatePalette(palette)
        model.attachPendingMarkdown(context.coordinator)
        let finder = context.coordinator.finder
        DispatchQueue.main.async {
            finder.attach(to: textView, session: session)
            context.coordinator.updateFormattingState()
            if editorIsFocused { textView.window?.makeFirstResponder(textView) }
        }
        return EditorScrollContainer(scrollView: scrollView)
    }

    func updateNSView(_ nsView: EditorScrollContainer, context: Context) {
        context.coordinator.parent = self
        // Before a reload, so a re-hosted document decodes in its own styles.
        // The inspector shows the styles' fonts and colors, so it follows a redefinition.
        if context.coordinator.textView?.updateStyles(styles) == true { context.coordinator.updateFormattingState() }
        // Re-claims the session if another editor took it over.
        session.onJumpToLocation = { [weak coordinator = context.coordinator] in coordinator?.jump(to: $0) }
        if richData != context.coordinator.richData || model.hostRevision != context.coordinator.hostRevision {
            context.coordinator.load(richData)
        }
        context.coordinator.textView?.updatePalette(palette)
        applyPage(to: nsView.scrollView)
        // A re-hosted document detaches the editor until it loads the new one.
        model.attachPendingMarkdown(context.coordinator)
    }

    /// Swaps the page color only when it draws differently; a fresh `NSColor`
    /// for the same theme color would otherwise repaint the whole clip view.
    /// Resolved in the page's appearance, after it has been applied.
    private func applyPage(to scrollView: NSScrollView) {
        var unchanged = false
        scrollView.effectiveAppearance.performAsCurrentDrawingAppearance {
            unchanged = scrollView.backgroundColor.usingColorSpace(.sRGB) == palette.page.usingColorSpace(.sRGB)
        }
        if !unchanged { scrollView.backgroundColor = palette.page }
    }

    static func dismantleNSView(_ nsView: EditorScrollContainer, coordinator: Coordinator) {
        // Hands over edits when the view goes.
        coordinator.parent.model.commitPendingMarkdown()
        coordinator.parent.model.detachPendingMarkdown(coordinator)
        coordinator.finder.detach()
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate, PendingMarkdownSource {
        var parent: RichMarkdownEditor
        weak var textView: MarkdownRichTextView?
        let finder = TextFinder()
        /// The document last loaded or written, so the model's echo doesn't reload.
        private(set) var richData: Data?
        /// The model's `hostRevision` when this last loaded.
        private(set) var hostRevision: Int?
        /// Edits the rich text holds that `richData` doesn't have yet.
        private var isEdited = false
        private var isLoading = false
        private var isUpdatingCitationLinks = false
        private var formattingUpdateScheduled = false
        private let editorUndoManager = UndoManager()

        init(_ parent: RichMarkdownEditor) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { parent.undoManager ?? editorUndoManager }

        /// Saves styles Update Style redefined, undoing with the text it cleared.
        func saveStyles(_ styles: DocumentStyles) {
            parent.model.setStyles(styles, undoManager: parent.undoManager ?? editorUndoManager, coalescing: false)
        }

        func load(_ richData: Data) {
            guard let textView, let storage = textView.textStorage else { return }
            let loaded: NSAttributedString
            do {
                loaded = try ManuscriptDocument.decode(richData, using: textView.document)
            } catch {
                parent.model.reportDocumentError(error)
                textView.isEditable = false
                return
            }
            textView.isEditable = true
            self.richData = richData
            hostRevision = parent.model.hostRevision
            isEdited = false

            isLoading = true
            storage.beginEditing()
            storage.setAttributedString(loaded)
            storage.normalizeTablesOnLoad(using: textView.document.style)
            storage.endEditing()

            if let tc = textView.textContainer, let lm = textView.layoutManager {
                let usableWidth = max(100, textView.frame.size.width - (textView.textContainerInset.width * 2))
                tc.containerSize = NSSize(width: usableWidth, height: tc.containerSize.height)
                lm.textContainerChangedGeometry(tc)
            }
            isLoading = false

            (parent.undoManager ?? editorUndoManager).removeAllActions()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.typingAttributes = storage.length > 0
                ? storage.attributes(at: 0, effectiveRange: nil) : textView.document.style.bodyAttributes
            updateFormattingState()
        }

        /// Puts the caret at `location` and scrolls its line near the top of the view.
        func jump(to location: Int) {
            guard let textView else { return }
            let range = NSRange(location: min(location, textView.string.utf16.count), length: 0)
            textView.setSelectedRange(range)
            textView.window?.makeFirstResponder(textView)

            guard let scrollView = textView.enclosingScrollView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else {
                textView.scrollRangeToVisible(range)
                return
            }
            layoutManager.ensureLayout(forCharacterRange: range)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            // Text runs under the toolbar, so land the heading below its inset.
            let topInset = scrollView.contentInsets.top
            let targetY = max(-topInset, rect.minY + textView.textContainerOrigin.y - topInset - 24)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard !isUpdatingCitationLinks else { return }
            isUpdatingCitationLinks = true
            ManuscriptCitations.updateLinks(in: textStorage, editedRange: editedRange)
            isUpdatingCitationLinks = false
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard ManuscriptCitations.isLink(link) else { return false }
            if let storage = textView.textStorage,
               let range = ManuscriptCitations.linkRange(in: storage, at: charIndex) {
                textView.setSelectedRange(range)
            }
            return true
        }

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            guard let storage = view.textStorage,
                  let range = ManuscriptCitations.linkRange(in: storage, at: charIndex) else { return menu }
            let select = NSMenuItem(title: "Select Citation", action: #selector(selectCitation(_:)), keyEquivalent: "")
            select.target = self
            select.representedObject = NSValue(range: range)
            let copy = NSMenuItem(title: "Copy Citation", action: #selector(copyCitation(_:)), keyEquivalent: "")
            copy.target = self
            copy.representedObject = (storage.string as NSString).substring(with: range)
            // A citation's menu holds only citation commands.
            menu.removeAllItems()
            // Offered only when the marker resolves, so the item never opens on nothing.
            let entries = parent.session.entries(cited: copy.representedObject as? String ?? "")
            if !entries.isEmpty {
                let open = NSMenuItem(title: "Inspect Citation", action: #selector(openCitation(_:)), keyEquivalent: "")
                open.target = self
                open.representedObject = CitedEntries(range: range, entries: entries)
                menu.addItem(open)
            }
            menu.addItem(copy)
            menu.addItem(select)
            return menu
        }

        /// What "Go to Citation" carries: the marker's range, to anchor a
        /// popover on, and the entries it cites, resolved when the menu opened.
        struct CitedEntries {
            let range: NSRange
            let entries: [BibEntry]
        }

        @objc private func openCitation(_ sender: NSMenuItem) {
            guard let cited = sender.representedObject as? CitedEntries,
                  let textView, NSMaxRange(cited.range) <= (textView.textStorage?.length ?? 0) else { return }
            showCitation(cited.entries, at: cited.range, in: textView)
        }

        /// The cite-while-you-write picker; held strongly until dismissed.
        private(set) var citationInsert: NSPopover?

        /// Opens the citation picker at the caret. The chosen marker replaces the
        /// selection as it was when the picker opened, as one undoable edit.
        func showInsertionPanel() {
            guard let textView, let window = textView.window, let library = parent.session.bibliography else {
                NSSound.beep()
                return
            }
            citationInsert?.close()
            let insertion = textView.selectedRange()
            // The caret's rect, from screen to view coordinates; widened so an
            // empty caret still gives the popover something to point at.
            let caret = textView.firstRect(forCharacterRange: NSRange(location: insertion.location, length: 0), actualRange: nil)
            var anchor = textView.convert(window.convertFromScreen(caret), from: nil)
            anchor.size.width = max(anchor.width, 1)

            let card = CitationInsertionCard(library: library) { [weak self] marker in
                self?.insertCitation(marker, at: insertion)
            } onCancel: { [weak self] in
                self?.citationInsert?.close()
                textView.window?.makeFirstResponder(textView)
            }
            let host = NSHostingController(rootView: card)
            host.sizingOptions = .preferredContentSize
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = host
            popover.show(relativeTo: anchor, of: textView, preferredEdge: .maxY)
            citationInsert = popover
        }

        private func insertCitation(_ marker: String, at range: NSRange) {
            citationInsert?.close()
            guard let textView, NSMaxRange(range) <= (textView.textStorage?.length ?? 0) else { return }
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(range)
            textView.insertText(marker, replacementRange: range)
        }

        /// Held strongly so it survives until dismissed.
        private(set) var citationPopover: NSPopover?

        private func showCitation(_ entries: [BibEntry], at range: NSRange, in textView: NSTextView) {
            guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            citationPopover?.close()
            // Anchored on the marker's first line, so a wrapped citation
            // doesn't point the arrow at the space between its lines.
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var anchor = NSRect.zero
            layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs,
                                                  withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                  in: container) { rect, stop in
                anchor = rect
                stop.pointee = true
            }
            anchor = anchor.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)

            let host = NSHostingController(rootView: CitationPopover(entries: entries))
            host.sizingOptions = .preferredContentSize
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = host
            popover.show(relativeTo: anchor, of: textView, preferredEdge: .maxY)
            citationPopover = popover
        }

        @objc private func selectCitation(_ sender: NSMenuItem) {
            guard let range = (sender.representedObject as? NSValue)?.rangeValue,
                  let textView, NSMaxRange(range) <= (textView.textStorage?.length ?? 0) else { return }
            textView.setSelectedRange(range)
            textView.window?.makeFirstResponder(textView)
        }

        @objc private func copyCitation(_ sender: NSMenuItem) {
            guard let text = sender.representedObject as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }

        func textDidChange(_ notification: Notification) {
            if !isEdited {
                isEdited = true
                parent.model.markPendingMarkdownEdited()
            }
            updateFormattingState()
        }

        func takeRichText() throws -> Data? {
            guard isEdited, let storage = textView?.textStorage else { return nil }
            let data = try ManuscriptDocument.encode(storage)
            richData = data
            isEdited = false
            return data
        }

        var richTextSnapshot: NSAttributedString? {
            guard let textView, textView.isEditable else { return nil }
            return textView.textStorage.map { NSAttributedString(attributedString: $0) }
        }

        var hasEdits: Bool { isEdited }

        var readableText: String {
            // Rich text separates paragraphs with one newline; counting expects a blank line.
            (textView?.string ?? "").replacingOccurrences(of: "\n", with: "\n\n")
        }

        func textViewDidChangeSelection(_ notification: Notification) { updateFormattingState() }

        func textViewDidChangeTypingAttributes(_ notification: Notification) { updateFormattingState() }

        func updateFormattingState() {
            // Selection can change during a SwiftUI document reload. Publish the latest
            // native state afterwards, without sending a formatting command back.
            guard !formattingUpdateScheduled else { return }
            formattingUpdateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                formattingUpdateScheduled = false
                guard let textView,
                      parent.session.finder?.textView === textView else { return }
                parent.session.updateFormattingState(from: textView)
            }
        }
    }
}


/// Keeps the scrolling document and its toolbar backing in the same native pane.
final class EditorScrollContainer: NSView {
    let scrollView: NSScrollView
    private let toolbarBacking: NSView

    init(scrollView: NSScrollView) {
        self.scrollView = scrollView
        toolbarBacking = NSHostingView(rootView: Color.clear.background(.bar).allowsHitTesting(false))
        super.init(frame: .zero)
        // The viewport stays below the toolbar, but document drawing continues
        // behind its material. The pane clips the result at its own boundary.
        clipsToBounds = true
        scrollView.clipsToBounds = false
        scrollView.contentView.clipsToBounds = false
        addSubview(scrollView)
        addSubview(toolbarBacking)
        scrollView.translatesAutoresizingMaskIntoConstraints = true
        scrollView.autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let height = safeAreaInsets.top
        scrollView.frame = NSRect(x: bounds.minX, y: bounds.minY,
                                  width: bounds.width, height: max(0, bounds.height - height))
        toolbarBacking.frame = NSRect(x: bounds.minX, y: bounds.maxY - height,
                                      width: bounds.width, height: height)
        toolbarBacking.isHidden = height == 0
    }
}
