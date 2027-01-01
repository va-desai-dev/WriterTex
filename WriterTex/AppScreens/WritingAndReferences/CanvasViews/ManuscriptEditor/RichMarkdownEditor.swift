import AppKit
import SwiftUI

final class PageCanvasView: NSView {
    let textView: NSTextView
    let pageWidth: CGFloat
    let verticalPadding: CGFloat = 24.0
    private var sizeUpdateScheduled = false
    private var isUpdatingSize = false

    override var isFlipped: Bool { true }

    init(textView: NSTextView, pageWidth: CGFloat) {
        self.textView = textView
        self.pageWidth = pageWidth
        super.init(frame: NSRect(x: 0, y: 0, width: pageWidth, height: 792.0))
        addSubview(textView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self)
        guard let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView
        clip.postsFrameChangedNotifications = true
        textView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scheduleSizeUpdate), name: NSView.frameDidChangeNotification, object: clip)
        NotificationCenter.default.addObserver(self, selector: #selector(textFrameChanged), name: NSView.frameDidChangeNotification, object: textView)
        scheduleSizeUpdate()
    }

    @objc private func scheduleSizeUpdate() {
        // Keep canvas resizing outside AppKit's viewport resize notification.
        guard !sizeUpdateScheduled else { return }
        sizeUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            syncSize()
            sizeUpdateScheduled = false
        }
    }

    @objc private func textFrameChanged() {
        // TextKit can grow the document immediately before scrollRangeToVisible.
        // Publish that height now so the requested range is scrollable.
        syncSize()
    }

    private func syncSize() {
        guard !isUpdatingSize, let clip = enclosingScrollView?.contentView else { return }
        isUpdatingSize = true
        defer { isUpdatingSize = false }
        let size = NSSize(width: clip.bounds.width,
                          height: max(textView.frame.height + verticalPadding * 2, clip.bounds.height))
        if frame.size != size { setFrameSize(size) }
        let origin = NSPoint(x: floor((size.width - pageWidth) / 2), y: verticalPadding)
        if textView.frame.origin != origin { textView.setFrameOrigin(origin) }
        syncRuler(pageX: origin.x)
    }

    /// Pins the ruler's zero to the page's left edge and shows fixed markers at the
    /// page edges and margins. The canvas, not the text view, is the ruler's client,
    /// so clicking the ruler can't add tabs or move margins.
    private func syncRuler(pageX: CGFloat) {
        guard let ruler = enclosingScrollView?.horizontalRulerView else { return }
        if ruler.clientView !== self { ruler.clientView = self }
        if ruler.originOffset != pageX { ruler.originOffset = pageX }
        // Marker locations are in the client's (canvas) coordinates.
        let margin = textView.textContainerInset.width
        let locations = [0, margin, pageWidth - margin, pageWidth].map { pageX + $0 }
        guard ruler.markers?.map(\.markerLocation) != locations else { return }
        ruler.markers = locations.enumerated().map { index, location in
            let isEdge = index == 0 || index == locations.count - 1
            let image = isEdge ? Self.edgeMarkerImage : Self.marginMarkerImage
            let marker = NSRulerMarker(rulerView: ruler, markerLocation: location, image: image,
                                       imageOrigin: NSPoint(x: image.size.width / 2, y: 0))
            marker.isMovable = false
            marker.isRemovable = false
            return marker
        }
    }

    /// A thin tick at each page edge.
    private static let edgeMarkerImage = NSImage(size: NSSize(width: 3, height: 9), flipped: false) { rect in
        NSColor.secondaryLabelColor.setFill()
        NSRect(x: 1, y: 0, width: 1, height: rect.height).fill()
        return true
    }

    /// A downward triangle at each margin, like the text system's margin markers.
    private static let marginMarkerImage = NSImage(size: NSSize(width: 9, height: 7), flipped: false) { rect in
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.midX, y: 0))
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.maxY))
        path.close()
        NSColor.secondaryLabelColor.setFill()
        path.fill()
        return true
    }

}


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
    /// The page's own Light or Dark, apart from the app's.
    var paperMode = PaperMode.light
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
    let pageWidthPoints: CGFloat = 8.5 * 72.0  // 612 pt
    let horizontalMargin: CGFloat = 1.0 * 72.0 // 72 pt (1-inch margins)

    func makeNSView(context: Context) -> EditorScrollContainer {
        let textView = MarkdownRichTextView(usingTextLayoutManager: false)
        textView.textContainer?.replaceLayoutManager(MarkdownLayoutManager())
        let scrollView = NSScrollView()
        textView.document = MarkdownRichText(baseURL: fileURL?.deletingLastPathComponent(),
                                             style: MarkdownStyleSheet.editor(.screen, styles: styles))

        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.drawsBackground = true
        // The page's default colors are adaptive and resolve with the text
        // view's appearance: nil follows the app, or Paper pins Light or Dark
        // for the page alone. The scroll view and find bar stay the app's.
        textView.appearance = paperMode.appearance
        textView.wantsLayer = true
        textView.importsGraphics = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.allowsDocumentBackgroundColorChange = true

        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.writingToolsBehavior = .limited
        textView.autoresizingMask = []

        textView.minSize = NSSize(width: pageWidthPoints, height: 792.0)
        textView.maxSize = NSSize(width: pageWidthPoints, height: 10_000_000)
        textView.frame = NSRect(x: 0, y: 0, width: pageWidthPoints, height: 792.0)

        textView.textContainerInset = NSSize(width: horizontalMargin, height: 72.0)
        if let container = textView.textContainer {
            container.widthTracksTextView = false
            container.heightTracksTextView = false
            container.lineFragmentPadding = 0.0
            container.containerSize = NSSize(
                width: pageWidthPoints - (horizontalMargin * 2),
                height: 10_000_000
            )
        }

        // Native contiguous layout keeps document height stable while scrolling.
        textView.layoutManager?.allowsNonContiguousLayout = false
        textView.layoutManager?.backgroundLayoutEnabled = false
        scrollView.scrollsDynamically = true
        // The canvas centers the page and follows its native vertical growth.
        let canvas = PageCanvasView(textView: textView, pageWidth: pageWidthPoints)
        scrollView.documentView = canvas
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        // SwiftUI's safe area doesn't reach AppKit; insets come from `bottomInset`.
        scrollView.automaticallyAdjustsContentInsets = true
        scrollView.additionalSafeAreaInsets.bottom = 32
        scrollView.scrollerInsets = .init(top: 0, left: 0, bottom: 0, right: 0)

        scrollView.allowsMagnification = false
        scrollView.minMagnification = 1.25
        scrollView.maxMagnification = 1.25
        scrollView.magnification = 1.25

        context.coordinator.textView = textView
        textView.onInsertCitation = { [weak coordinator = context.coordinator] in coordinator?.showInsertionPanel() }
        textView.onStylesChange = { [weak coordinator = context.coordinator] in coordinator?.saveStyles($0) }
        session.onJumpToLocation = { [weak coordinator = context.coordinator] in coordinator?.jump(to: $0) }
        context.coordinator.claimCommentPopover(session)
        textView.usesRuler = false
        textView.isRulerVisible = true
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        context.coordinator.load(richData)
        textView.updatePalette(palette)
        model.attachPendingMarkdown(context.coordinator)
        let finder = context.coordinator.finder
        DispatchQueue.main.async {
            textView.setTextZoom(session.textZoom)
            finder.attach(to: textView, session: session)
            textView.isTrackingChanges = session.isTrackingChanges
            context.coordinator.updateFormattingState()
            if editorIsFocused { textView.window?.makeFirstResponder(textView) }
        }
        let scrollContainer = EditorScrollContainer(scrollView: scrollView)
        scrollContainer.onTextPinch = { [weak session] state, magnification in
            session?.handleTextPinch(state, magnification: magnification)
        }
        return scrollContainer

    }

    func updateNSView(_ nsView: EditorScrollContainer, context: Context) {
        context.coordinator.parent = self
        // Before a reload, so a re-hosted document decodes in its own styles.
        // The inspector shows the styles' fonts and colors, so it follows a redefinition.
        if context.coordinator.textView?.updateStyles(styles) == true { context.coordinator.updateFormattingState() }
        // Re-claims the session if another editor took it over.
        session.onJumpToLocation = { [weak coordinator = context.coordinator] in coordinator?.jump(to: $0) }
        context.coordinator.claimCommentPopover(session)
        if richData != context.coordinator.richData || model.hostRevision != context.coordinator.hostRevision {
            context.coordinator.load(richData)
        }
        if let textView = context.coordinator.textView, textView.appearance != paperMode.appearance {
            textView.appearance = paperMode.appearance
        }
        context.coordinator.textView?.updatePalette(palette)
        // A re-hosted document detaches the editor until it loads the new one.
        model.attachPendingMarkdown(context.coordinator)
        context.coordinator.textView?.setTextZoom(session.textZoom)
        if let textView = context.coordinator.textView, textView.isTrackingChanges != session.isTrackingChanges {
            textView.isTrackingChanges = session.isTrackingChanges
        }
    }


    static func dismantleNSView(_ nsView: EditorScrollContainer, coordinator: Coordinator) {
        // Hands over edits when the view goes.
        coordinator.parent.model.commitPendingMarkdown()
        coordinator.parent.model.detachPendingMarkdown(coordinator)
        coordinator.finder.detach()
        coordinator.selectionToolbar.hide()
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
            // Decoding already linked the citations.
            pendingCitationRange = nil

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
            let point = textView.convert(NSPoint(x: 0, y: rect.minY + textView.textContainerOrigin.y), to: scrollView.documentView)
            let targetY = max(-topInset, point.y - topInset - 24)
            scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.minX, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        /// Characters edited since citation links were last refreshed.
        private var pendingCitationRange: NSRange?

        /// Only records the edit. Relinking here would widen the storage's edited
        /// range to every citation in the paragraph, and NSTextView then puts the
        /// caret at the end of that range instead of after the typed character.
        func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard !isUpdatingCitationLinks, editedMask.contains(.editedCharacters) else { return }
            guard var pending = pendingCitationRange else {
                pendingCitationRange = editedRange
                return
            }
            // Shift the earlier edit past this one when this one comes first.
            if editedRange.location <= pending.location { pending.location += delta }
            pendingCitationRange = NSUnionRange(pending, editedRange)
        }

        /// Relinks the edited paragraphs once the text view has placed the caret.
        private func refreshCitationLinks() {
            guard let pending = pendingCitationRange, let textView, let storage = textView.textStorage else { return }
            pendingCitationRange = nil
            let location = min(max(0, pending.location), storage.length)
            let range = NSRange(location: location, length: min(max(0, pending.length), storage.length - location))
            let selection = textView.selectedRanges
            isUpdatingCitationLinks = true
            storage.beginEditing()
            ManuscriptCitations.updateLinks(in: storage, editedRange: range)
            storage.endEditing()
            isUpdatingCitationLinks = false
            if textView.selectedRanges != selection { textView.selectedRanges = selection }
        }

        /// Double-clicking an equation reopens its source in the equation editor.
        func textView(_ view: NSTextView, doubleClickedOn cell: any NSTextAttachmentCellProtocol,
                      in cellFrame: NSRect, at charIndex: Int) {
            guard view.isEditable, let equation = cell.attachment as? EquationAttachment else { return }
            parent.session.promptInsertEquation(initialLatex: equation.latex, range: NSRange(location: charIndex, length: 1))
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
            guard let storage = view.textStorage else { return menu }
            guard let range = ManuscriptCitations.linkRange(in: storage, at: charIndex) else {
                if view.selectedRange().length > 0 {
                    let item = NSMenuItem(
                        title: String(localized: "Add Comment"),
                        action: #selector(addCommentFromMenu(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    menu.insertItem(item, at: 0)
                    menu.insertItem(.separator(), at: 1)
                }
                return menu
            }
            let select = NSMenuItem(title: String(localized: "Select Citation"), action: #selector(selectCitation(_:)), keyEquivalent: "")
            select.target = self
            select.representedObject = NSValue(range: range)
            let copy = NSMenuItem(title: String(localized: "Copy Citation"), action: #selector(copyCitation(_:)), keyEquivalent: "")
            copy.target = self
            copy.representedObject = (storage.string as NSString).substring(with: range)
            // A citation's menu holds only citation commands.
            menu.removeAllItems()
            // Offered only when the marker resolves, so the item never opens on nothing.
            let entries = parent.session.entries(cited: copy.representedObject as? String ?? "")
            if !entries.isEmpty {
                let open = NSMenuItem(title: String(localized: "Inspect Citation"), action: #selector(openCitation(_:)), keyEquivalent: "")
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
            popover.appearance = textView.interfaceAppearance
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
            popover.appearance = textView.interfaceAppearance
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

        @objc private func addCommentFromMenu(_ sender: Any?) {
            parent.session.addCommentAtSelection()
        }

        private var commentPopover: NSPopover?

        /// The session presents comments in this editor's text.
        func claimCommentPopover(_ session: EditorSession) {
            session.onPresentCommentPopover = { [weak self] id, range in
                guard let self, let textView else { return }
                showCommentPopover(for: id, at: range, in: textView)
            }
            session.onDismissCommentPopover = { [weak self] in self?.commentPopover?.close() }
            textView?.onCommentMarkerClicked = { [weak session] ids, range in session?.showComments(ids, at: range) }
            textView?.updateCommentThreads(session.comments)
        }

        func showCommentPopover(for commentID: String, at range: NSRange, in textView: NSTextView) {
            commentPopover?.close()
            guard let layoutManager = textView.layoutManager,
                  let container = textView.textContainer,
                  let storage = textView.textStorage, NSMaxRange(range) <= storage.length else { return }

            // A margin bubble opens its comments beside the page, as Word's margin does;
            // anything else opens them under the commented text.
            let bubble = (textView as? MarkdownRichTextView)?.commentPopoverAnchor
            (textView as? MarkdownRichTextView)?.commentPopoverAnchor = nil
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let anchor = bubble ?? layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
                .offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)

            let host = NSHostingController(rootView: CommentPopover(session: parent.session))
            host.sizingOptions = .preferredContentSize
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = host
            popover.appearance = textView.interfaceAppearance
            popover.show(relativeTo: anchor, of: textView, preferredEdge: bubble == nil ? .maxY : .maxX)
            commentPopover = popover
        }


        func textDidChange(_ notification: Notification) {
            guard let textView, !textView.hasMarkedText() else { return }
            refreshCitationLinks()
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
            return textView.textStorage.map { ManuscriptDocument.unscaled($0) }
        }

        var hasEdits: Bool { isEdited }

        var readableText: String {
            // Rich text separates paragraphs with one newline; counting expects a blank line.
            // Text marked deleted is still shown but no longer counts.
            textView?.textStorage.map(TrackedChanges.acceptedString)?.replacingOccurrences(of: "\n", with: "\n\n") ?? ""
        }

        let selectionToolbar = SelectionToolbarController()

        func textViewDidChangeSelection(_ notification: Notification) {
            updateFormattingState()

            if let textView = notification.object as? MarkdownRichTextView {
                selectionToolbar.update(
                    for: textView,
                    // Weak captures: the strip's popover outlives this call and is owned by self.
                    // Nil is Automatic: no color stored, the role's color follows the paper.
                    selectedTextColor: Binding<NSColor?>(
                        get: { [weak self] in
                            self?.parent.session.selectedTextColor
                                .flatMap { NSColor.sRGB(colorCode: $0) }
                        },
                        set: { [weak self] newValue in
                            self?.parent.session.setTextColor(newValue?.sRGBColorCode)
                        }
                    ),
                    automaticTextColor: textView.document.style.color(of: parent.session.selectedStyle ?? .body),
                    onBold: { [weak self] in self?.toggleInlineStyle(.strong) },
                    onItalic: { [weak self] in self?.toggleInlineStyle(.emphasis) },
                    onStrikethrough: { [weak self] in self?.toggleInlineStyle(.strikethrough) },
                    onCode: { [weak self] in self?.toggleInlineStyle(.code) },
                    onSuper: { [weak self] in self?.toggleInlineStyle(.superScript) },
                    onSub: { [weak self] in self?.toggleInlineStyle(.subScript) },
                    onAddComment: { [weak self] in
                        self?.parent.session.addCommentAtSelection()
                    },
                    isOn: { [weak self] style in
                        self?.parent.session.selectedInlineStyle.contains(style) ?? false
                    }
                )
            }
            // Only a click opens a comment: arrowing or typing through commented
            // text mustn't pop it up, or move focus into its fields.
            guard let event = NSApp.currentEvent, event.type == .leftMouseDown || event.type == .leftMouseUp,
                  let textView = notification.object as? MarkdownRichTextView,
                  textView.selectedRange().length == 0 else { return }
            let location = textView.selectedRange().location
            let ids = textView.commentIDs(at: location)
            guard !ids.isEmpty, Set(ids) != Set(parent.session.commentStack) || commentPopover?.isShown != true,
                  let range = textView.commentRanges(id: ids[0]).first(where: { NSLocationInRange(location, $0) }) else { return }
            parent.session.showComments(ids, at: range)
        }
        /// Looks up the text view when tapped, so the strip's cached actions never hold one.
        private func toggleInlineStyle(_ style: MarkdownInlineStyle) {
            guard let textView else { return }
            let range = textView.selectedRange()
            let currentStyle: MarkdownInlineStyle
            if range.length > 0, let storage = textView.textStorage, range.location < storage.length {
                let attrs = storage.attributes(at: range.location, effectiveRange: nil)
                currentStyle = MarkdownInlineStyle(attrs)
            } else {
                currentStyle = MarkdownInlineStyle(textView.typingAttributes)
            }

            textView.setInlineStyle(style, enabled: !currentStyle.contains(style))
            updateFormattingState()
        }

        private var symbolPopover: NSPopover?

        func showSymbolPopover(relativeTo rect: NSRect? = nil, in textView: MarkdownRichTextView) {
            let targetRect: NSRect
            if let rect {
                targetRect = rect
            } else {
                var actualRange = NSRange()
                let screenRect = textView.firstRect(forCharacterRange: textView.selectedRange(), actualRange: &actualRange)
                guard let window = textView.window else { return }
                targetRect = textView.convert(window.convertFromScreen(screenRect), from: nil)
            }

            if symbolPopover == nil {
                let grid = SymbolGridPopover { [weak textView] symbol in
                    guard let textView else { return }
                    textView.insertText(symbol, replacementRange: textView.selectedRange())
                }
                let hosting = NSHostingController(rootView: grid)
                hosting.view.layoutSubtreeIfNeeded()
                hosting.preferredContentSize = hosting.view.fittingSize

                let pop = NSPopover()
                pop.behavior = .semitransient
                pop.contentViewController = hosting
                self.symbolPopover = pop
            }

            symbolPopover?.appearance = textView.interfaceAppearance

            symbolPopover?.show(relativeTo: targetRect, of: textView, preferredEdge: .maxY)
            textView.window?.makeFirstResponder(textView)
        }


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
    var onTextPinch: ((NSGestureRecognizer.State, CGFloat) -> Void)?

    init(scrollView: NSScrollView) {
        self.scrollView = scrollView
        super.init(frame: .zero)
        // The viewport stays below the toolbar, but document drawing continues
        // behind its material. The pane clips the result at its own boundary.
        clipsToBounds = true
        scrollView.clipsToBounds = false
        scrollView.contentView.clipsToBounds = false
        addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = true
        scrollView.autoresizingMask = [.width, .height]

        let pinch = NSMagnificationGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delaysMagnificationEvents = true
        addGestureRecognizer(pinch)
    }

    @objc private func handlePinch(_ recognizer: NSMagnificationGestureRecognizer) {
        onTextPinch?(recognizer.state, recognizer.magnification)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
