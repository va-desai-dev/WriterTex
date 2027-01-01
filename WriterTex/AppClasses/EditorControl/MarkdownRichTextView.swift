import AppKit

/// Changes to the table around the selection, from the paragraph style menu.
enum MarkdownTableEdit: CaseIterable {
    case rowAbove, rowBelow, columnLeft, columnRight, deleteRow, deleteColumn, deleteTable

    var title: String {
        switch self {
        case .rowAbove: String(localized: "Add Row Above")
        case .rowBelow: String(localized: "Add Row Below")
        case .columnLeft: String(localized: "Add Column Left")
        case .columnRight: String(localized: "Add Column Right")
        case .deleteRow: String(localized: "Delete Row")
        case .deleteColumn: String(localized: "Delete Column")
        case .deleteTable: String(localized: "Delete Table")
        }
    }
}


/// The editor's text view: rich text that edits like Notes, on TextKit 1 so
/// tables are real `NSTextTable` cells. Formatting commands change what text
/// means; the style sheet decides how it looks. Markdown markers are local typing
/// shortcuts, independent of the document's rich-text storage.
final class MarkdownRichTextView: NSTextView {
    var document: MarkdownRichText!
    /// Each comment thread's id and whether it's resolved, for the margin bubbles.
    var commentThreads: [String: Bool] = [:]
    /// A margin bubble was clicked: the comments on its line, and where the first is anchored.
    var onCommentMarkerClicked: (([String], NSRange) -> Void)?
    /// Where the next comment popover points, when a bubble rather than text opened it.
    var commentPopoverAnchor: NSRect?
    /// Draws the margin bubbles over the text view; added with the first comment.
    var commentMargin: CommentMarginView?
    private var isPasting = false
    private var hasPalette = false
    /// Only the untouched row added by Return can be removed by a second Return.
    private var returnRow: (range: NSRange, caret: Int)?
    /// The selection and its runs as they were when a live size change (a
    /// scrub) began, so the whole gesture can be recorded as one undo step.
    private var liveFontSizeOrigin: (range: NSRange, text: NSAttributedString?, typing: [NSAttributedString.Key: Any])?
    /// Opens the cite-while-you-write picker; the editor's host knows the bibliography.
    var onInsertCitation: (() -> Void)?
    /// Hands the document styles Update Style redefined to whoever saves them.
    var onStylesChange: ((DocumentStyles) -> Void)?
    var textZoomScale: CGFloat { document.style.textZoom }
    /// Restyle rendered fonts, keeping semantic sizes and page geometry fixed.
    func setTextZoom(_ newScale: CGFloat) {
        guard newScale.isFinite else { return }
        let scale = min(max(newScale, 0.5), 3)
        guard scale != textZoomScale, let storage = textStorage else { return }
        let canonical = ManuscriptDocument.unscaled(storage)
        var typing = ManuscriptDocument.unscaled(NSAttributedString(string: "X", attributes: typingAttributes))
            .attributes(at: 0, effectiveRange: nil)
        document.style.textZoom = scale
        storage.beginEditing()
        canonical.enumerateAttributes(in: NSRange(location: 0, length: canonical.length)) { original, range, _ in
            var displayed = original
            document.style.applyTextZoom(to: &displayed)
            if let eq = displayed[.attachment] as? EquationAttachment {
                eq.displayScale = scale
            }
            storage.setAttributes(displayed, range: range)
        }
        storage.endEditing()
        if let layoutManager = layoutManager {
            let fullRange = NSRange(location: 0, length: storage.length)
            layoutManager.invalidateGlyphs(forCharacterRange: fullRange, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
        }
        document.style.applyTextZoom(to: &typing)
        typingAttributes = typing
        needsDisplay = true
    }

    // SwiftUI updates elsewhere in the window can leave the arrow showing over
    // the text. The text view's own tracking area has the last word on its cursor.
    private lazy var cursorArea = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if !trackingAreas.contains(cursorArea) { addTrackingArea(cursorArea) }
    }

    override func cursorUpdate(with event: NSEvent) { setCursor(for: event) }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        setCursor(for: event)
    }
    private func setCursor(for event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard visibleRect.contains(point) else { return }
        (isLink(at: point) || commentMarker(at: point) != nil ? NSCursor.pointingHand : NSCursor.iBeam).set()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        // Only a plain click lands on the blank last line; drags, Shift-clicks and
        // double-clicks keep the selection AppKit just made.
        guard event.clickCount == 1,
              !event.modifierFlags.contains(.shift),
              selectedRange().length == 0,
              let storage = textStorage,
              let layoutManager = layoutManager,
              storage.length > 0,
              storage.string.hasSuffix("\n") else { return }

        let point = convert(event.locationInWindow, from: nil)
        let origin = textContainerOrigin
        let containerY = point.y - origin.y
        let extraRect = layoutManager.extraLineFragmentRect

        if !extraRect.isEmpty, containerY >= extraRect.minY {
            setSelectedRange(NSRange(location: storage.length, length: 0))
        }
    }


    private func isLink(at point: NSPoint) -> Bool {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else { return false }
        let location = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: location, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return false }
        guard layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer).contains(location) else { return false }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return index < storage.length && storage.attribute(.link, at: index, effectiveRange: nil) != nil
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        // Erase the antialiased edge of a selection, including fractional backing
        // pixels. Keep this local: a no-layout invalidation may arrive mid-edit.
        let pixel = convertFromBacking(NSSize(width: 1, height: 1))
        let repaint = backingAlignedRect(rect.insetBy(dx: -pixel.width, dy: -pixel.height),
                                         options: .alignAllEdgesOutward)
        super.setNeedsDisplay(repaint, avoidAdditionalLayout: flag)
        // Lines move with the text, and their margin bubbles with them.
        commentMargin?.setNeedsDisplay(commentMargin?.marginRect ?? .zero)
    }

    override func didChangeText() {
        returnRow = nil
        finishPendingTrackedInsertion()
        // Undo may restore fonts captured at another accessibility scale.
        if undoManager?.isUndoing == true || undoManager?.isRedoing == true, let storage = textStorage {
            storage.beginEditing()
            document.style.restyle(storage, in: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        super.didChangeText()
        // Quote, code and table borders take their new frames before this draw.
        (layoutManager as? MarkdownLayoutManager)?.settleBlocks()
        // A paragraph break can move smaller text beyond AppKit's dirty region.
        // Repaint after the edit, allowing layout of the visible text. Expanding
        // a no-layout invalidation instead can briefly draw an empty viewport.
        setNeedsDisplay(visibleRect)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting flag: Bool) {
        if let row = returnRow, ranges.count != 1 || ranges.first?.rangeValue != NSRange(location: row.caret, length: 0) {
            returnRow = nil
        }
        if ranges.count == 1, let range = ranges.first?.rangeValue {
            let fixed = keepingOutOfListMarkers(range, stillSelecting: flag)
            if fixed != range {
                super.setSelectedRanges([NSValue(range: fixed)], affinity: affinity, stillSelecting: flag)
                return
            }
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: flag)
    }

    /// The list item whose `\t•\t` marker spans `location`, from the paragraph
    /// start up to (not including) its first character of text.
    private func listMarker(at location: Int) -> (paragraph: NSRange, contentStart: Int)? {
        guard let storage = textStorage, location < storage.length else { return nil }
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
        guard paragraph.length > 0, !paragraphStyle(at: paragraph.location).textLists.isEmpty else { return nil }
        let markerLength = MarkdownRichText.listMarkerLength(of: paragraph, in: storage)
        let contentStart = min(paragraph.location + markerLength, NSMaxRange(paragraph))
        guard markerLength > 0, location < contentStart else { return nil }
        return (paragraph, contentStart)
    }

    /// Keeps carets and selection edges out of list markers, so typing can never
    /// split or overwrite one. A selection still takes whole items, markers and all.
    private func keepingOutOfListMarkers(_ range: NSRange, stillSelecting: Bool) -> NSRange {
        let current = selectedRange()
        if range.length == 0 {
            guard let marker = listMarker(at: range.location) else { return range }
            // Left Arrow from an item's first character steps over the marker to
            // the line above; a click on the marker puts the caret before the text.
            let isKey = NSApp.currentEvent?.type == .keyDown
            if isKey, !stillSelecting, current == NSRange(location: marker.contentStart, length: 0), marker.paragraph.location > 0 {
                return NSRange(location: marker.paragraph.location - 1, length: 0)
            }
            return NSRange(location: marker.contentStart, length: 0)
        }

        var start = range.location, end = NSMaxRange(range)
        // An end inside a marker takes all of it when the selection began earlier,
        // and none of it otherwise. One that began mid-line and ends at an item
        // takes its marker too, or deleting the break would pull it into that line.
        let breaks: [unichar] = [0x0A, 0x0D, 0x2029]
        let startsParagraph = start == 0 || breaks.contains((string as NSString).character(at: start - 1))
        if let marker = listMarker(at: end), end > marker.paragraph.location || !startsParagraph {
            end = start < marker.paragraph.location ? marker.contentStart : marker.paragraph.location
        }
        if let marker = listMarker(at: start) {
            let text = string as NSString
            let endsOnParagraph = end == text.length || breaks.contains(text.character(at: end - 1))
            let extendingBackward = NSMaxRange(range) == NSMaxRange(current) && start < current.location
            if start == marker.paragraph.location, endsOnParagraph {
                // Whole items go with their markers.
            } else if extendingBackward, marker.paragraph.location > 0 {
                start = marker.paragraph.location - 1
            } else {
                start = marker.contentStart
            }
        }
        // A selection lying inside one marker, such as a double-clicked bullet,
        // becomes a caret before the item's text.
        guard end > start else {
            return NSRange(location: listMarker(at: range.location)?.contentStart ?? start, length: 0)
        }
        return NSRange(location: start, length: end - start)
    }

    /// Follows Appearance settings without replacing the text storage, moving the
    /// caret or touching Undo. Theme colors are dynamic and never equal as
    /// objects, so they are compared as drawn: comparing the objects would
    /// recolor and relayout the whole manuscript on every SwiftUI update.
    func updatePalette(_ palette: ManuscriptPalette) {
        let old = document.style.theme
        let changed = drawn(Self.colors(of: old)) != drawn(Self.colors(of: palette))
        guard changed || !hasPalette else { return }
        hasPalette = true
        backgroundColor = palette.page
        insertionPointColor = palette.bodyText
        linkTextAttributes = [.foregroundColor: palette.link, .cursor: NSCursor.pointingHand]
        guard changed, let storage = textStorage else { return }
        var style = MarkdownStyleSheet(theme: palette, manuscript: document.style.manuscript, medium: document.style.medium)
        style.codeBackground = document.style.codeBackground
        style.styles = document.style.styles
        style.textZoom = textZoomScale
        document.style = style
        storage.beginEditing()
        style.recolor(storage, in: NSRange(location: 0, length: storage.length))
        storage.endEditing()
        typingAttributes[.foregroundColor] = style.color(for: typingAttributes)
        let inline = MarkdownInlineStyle(typingAttributes)
        if inline.contains(.highlight), !inline.contains(.code) {
            typingAttributes[.backgroundColor] = style.highlightColor(for: typingAttributes)
        }
    }

    /// Follows the document's redefined styles. Fonts and alignment change with
    /// them, so the manuscript is restyled, not only recolored. Like a palette
    /// change, it doesn't touch Undo: the styles' own change is what undoes.
    @discardableResult func updateStyles(_ styles: DocumentStyles) -> Bool {
        guard styles != document.style.styles, let storage = textStorage else { return false }
        var style = document.style
        style.styles = styles
        document.style = style
        let range = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        style.restyle(storage, in: range)
        style.recolor(storage, in: range)
        storage.endEditing()
        var typing = typingAttributes
        style.apply(to: &typing)
        typing[.foregroundColor] = style.color(for: typing)
        typingAttributes = typing
        setNeedsDisplay(visibleRect)
        return true
    }

    // MARK: Paragraph styles

    /// The selection's paragraph style, nil when it spans several; whether any
    /// of its runs overrides that style; and the overrides at its start, which
    /// Update Style would write into the style.
    var styleSelection: (key: ParagraphStyleKey?, isModified: Bool, overrides: ParagraphStyleOverride) {
        let range = selectedRange()
        let text = range.length > 0 ? textStorage!.attributedSubstring(from: range)
            : NSAttributedString(string: "X", attributes: typingAttributes)
        let style = document.style
        var keys = Set<ParagraphStyleKey>()
        var isModified = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            let key = MarkdownStyleSheet.styleKey(for: attributes)
            keys.insert(key)
            let own = Self.overrides(in: attributes)
            let inherited = style.traits(of: key)
            let effective = MarkdownInlineStyle(attributes).effective(inherited: inherited)
            if (own.capitalization != nil && own.capitalization != (style.styles[key].capitalization ?? .asTyped))
                || (own.fontFamily != nil && own.fontFamily != style.styles[key].fontFamily)
                || (own.fontSize != nil && own.fontSize != style.fontSize(for: attributes.filter { $0.key != .manuscriptFontSize }))
                || (own.color != nil && own.color != style.color(of: key).sRGBColorCode)
                || own.differsInAlignment(from: style.styles[key])
                || effective.intersection(.paragraphTraits) != inherited { isModified = true }
        }
        let start = selectedRange().length > 0 && selectedRange().location < (textStorage?.length ?? 0)
            ? textStorage?.attributes(at: selectedRange().location, effectiveRange: nil) ?? typingAttributes : typingAttributes
        return (keys.count == 1 ? keys.first : nil, isModified, Self.overrides(in: start))
    }

    /// What a run sets apart from its paragraph style.
    private static func overrides(in attributes: [NSAttributedString.Key: Any]) -> ParagraphStyleOverride {
        ParagraphStyleOverride(capitalization: (attributes[.manuscriptCapitalization] as? String).flatMap(ManuscriptStyle.Capitalization.init(rawValue:)),
                               fontFamily: attributes[.manuscriptFont] as? String,
                               fontSize: attributes[.manuscriptFontSize] as? CGFloat,
                               color: attributes[.manuscriptColor] as? String,
                               alignment: attributes[.manuscriptAlignment] as? Int)
    }

    var canUpdateStyleFromSelection: Bool {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return true }
        var first: ParagraphStyleOverride?
        var uniform = true
        storage.enumerateAttributes(in: range) { attributes, _, _ in
            let key = MarkdownStyleSheet.styleKey(for: attributes)
            let traits = MarkdownInlineStyle(attributes).effective(inherited: document.style.traits(of: key))
            let value = ParagraphStyleOverride(
                capitalization: document.style.capitalization(for: attributes),
                fontFamily: document.style.fontFamily(for: attributes),
                fontSize: document.style.fontSize(for: attributes),
                color: document.style.color(for: attributes).sRGBColorCode,
                alignment: (attributes[.paragraphStyle] as? NSParagraphStyle)?.alignment.rawValue,
                bold: traits.contains(.strong), italic: traits.contains(.emphasis),
                strikethrough: traits.contains(.strikethrough), underline: traits.contains(.underline),
                subScript: traits.contains(.subScript), superScript: traits.contains(.superScript))
            if let first, first != value { uniform = false }
            first = value
        }
        return uniform
    }

    /// Redefines the selection's paragraph style from the formatting at its
    /// start, then clears the overrides in the selected text that the
    /// style now carries. Other paragraphs keep theirs, as in Pages.
    func updateStyleFromSelection() {
        let selection = styleSelection
        guard let key = selection.key, selection.isModified, canUpdateStyleFromSelection,
              let storage = textStorage else { return }
        var styles = document.style.styles
        var defined = styles[key]
        if let rule = selection.overrides.capitalization { defined.capitalization = rule }
        if let family = selection.overrides.fontFamily { defined.fontFamily = family }
        if let size = selection.overrides.fontSize { defined.fontSize = size }
        if let color = selection.overrides.color { defined.color = color }
        if let alignment = selection.overrides.alignment { defined.alignment = alignment }
        for (raw, slot) in Self.traitSlots {
            defined[keyPath: slot] = selectedInlineStyle.contains(MarkdownInlineStyle(rawValue: raw))
        }
        styles[key] = defined
        let selected = selectedRange()
        let range = NSRange(location: 0, length: storage.length)
        let changed = NSMutableAttributedString(attributedString: storage)
        // Drop explicit sizes that merely duplicate the old level default.
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            guard MarkdownStyleSheet.styleKey(for: attributes) == key,
                  let size = attributes[.manuscriptFontSize] as? CGFloat else { return }
            let inherited = document.style.fontSize(for: attributes.filter { $0.key != .manuscriptFontSize })
            if size == inherited { changed.removeAttribute(.manuscriptFontSize, range: subrange) }
        }
        var sheet = document.style
        sheet.styles = styles
        sheet.restyle(changed, in: range)
        sheet.recolor(changed, in: range)
        if selected.length > 0 {
            let cleaned = clearingOverrides(in: changed.attributedSubstring(from: selected), .matchingStyle, using: sheet)
            changed.replaceCharacters(in: selected, with: cleaned)
        }
        let mapped = MarkdownTextCase.apply(to: changed, range: range, style: sheet, selection: selected)
        breakUndoCoalescing()
        let manager = undoManager
        manager?.beginUndoGrouping()
        defer { manager?.endUndoGrouping() }
        // Supply the new string so native Undo tracks Unicode length changes,
        // in addition to the style's attributes and document metadata.
        // Redefining a style is formatting, never a tracked change, even where
        // its capitalization rewrites letters.
        isApplyingTrackedEdit = true
        defer { isApplyingTrackedEdit = false }
        guard shouldChangeText(in: range, replacementString: changed.string) else { return }
        document.style = sheet
        storage.beginEditing()
        storage.setAttributedString(changed)
        storage.endEditing()
        setSelectedRange(mapped)
        if selected.length == 0 {
            typingAttributes = clearingOverrides(in: NSAttributedString(string: "X", attributes: typingAttributes), .matchingStyle)
                .attributes(at: 0, effectiveRange: nil)
        }
        onStylesChange?(styles)
        didChangeText()
        breakUndoCoalescing()
    }

    /// Where a paragraph style keeps each trait it can set.
    private static let traitSlots: [Int: WritableKeyPath<ParagraphStyleOverride, Bool?>] = [
        MarkdownInlineStyle.strong.rawValue: \.bold,
        MarkdownInlineStyle.emphasis.rawValue: \.italic,
        MarkdownInlineStyle.strikethrough.rawValue: \.strikethrough,
        MarkdownInlineStyle.underline.rawValue: \.underline,
        MarkdownInlineStyle.subScript.rawValue: \.subScript,
        MarkdownInlineStyle.superScript.rawValue: \.superScript,
    ]

    /// Returns selected text (or typing attributes at the caret) to its style.
    func revertToStyle() {
        formatParagraphs(selectionOnly: true) { clearingOverrides(in: $0, .all) }
    }

    private enum OverrideClearing { case matchingStyle, all }

    /// `text` restyled without its overrides: every one, or only those its
    /// paragraph style now carries anyway.
    private func clearingOverrides(in text: NSAttributedString, _ clearing: OverrideClearing, using sheet: MarkdownStyleSheet? = nil) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let range = NSRange(location: 0, length: result.length)
        let style = sheet ?? document.style
        text.enumerateAttributes(in: range) { attributes, subrange, _ in
            let defined = style.styles[MarkdownStyleSheet.styleKey(for: attributes)]
            let own = Self.overrides(in: attributes)
            let all = clearing == .all
            let inherited = style.traits(of: MarkdownStyleSheet.styleKey(for: attributes))
            var inline = MarkdownInlineStyle(attributes)
            for raw in Self.traitSlots.keys {
                let trait = MarkdownInlineStyle(rawValue: raw)
                if all || inline.effective(inherited: inherited).contains(trait) == inherited.contains(trait) {
                    inline.subtract([trait, MarkdownInlineStyle(rawValue: raw << 8)])
                }
            }
            var updated = attributes
            inline.store(in: &updated)
            result.setAttributes(updated, range: subrange)
            if own.capitalization != nil, all || own.capitalization == (defined.capitalization ?? .asTyped) {
                result.removeAttribute(.manuscriptCapitalization, range: subrange)
            }
            if own.fontFamily != nil, all || own.fontFamily == defined.fontFamily {
                result.removeAttribute(.manuscriptFont, range: subrange)
            }
            if own.fontSize != nil, all || own.fontSize == defined.fontSize {
                result.removeAttribute(.manuscriptFontSize, range: subrange)
            }
            if own.color != nil, all || own.color == defined.color {
                result.removeAttribute(.manuscriptColor, range: subrange)
            }
            if own.alignment != nil, all || !own.differsInAlignment(from: defined) {
                result.removeAttribute(.manuscriptAlignment, range: subrange)
            }
        }
        style.restyle(result, in: range)
        style.recolor(result, in: range)
        return result
    }

    private static func colors(of palette: ManuscriptPalette) -> [NSColor] {
        [palette.bodyText, palette.mutedText, palette.link, palette.strikethroughColor, palette.highlightColor, palette.page]
    }

    /// Typing over whole paragraphs, as after a triple-click, replaces their text
    /// but keeps the first item's marker and the last paragraph break, as Pages
    /// and Word do. Otherwise the typed line runs into the next item's marker.
    private func paragraphKeepingRange(for insertion: Any, replacing replacementRange: NSRange) -> NSRange? {
        let selection = selectedRange()
        guard !hasMarkedText(), selection.length > 0,
              replacementRange.location == NSNotFound || replacementRange == selection else { return nil }
        let incoming = (insertion as? NSAttributedString)?.string ?? insertion as? String ?? ""
        guard incoming.rangeOfCharacter(from: CharacterSet(charactersIn: "\n\r\u{2029}")) == nil else { return nil }
        let text = string as NSString
        let breaks: [unichar] = [0x0A, 0x0D, 0x2029]
        var start = selection.location, end = NSMaxRange(selection)
        guard start == 0 || breaks.contains(text.character(at: start - 1)),
              breaks.contains(text.character(at: end - 1)) else { return nil }
        end -= 1
        if let marker = listMarker(at: start) { start = min(marker.contentStart, end) }
        return NSRange(location: start, length: end - start)
    }

    /// Pasted or dropped list items keep their markers only where they begin a
    /// line. Landing mid-line, the first pasted paragraph joins that line without
    /// a marker of its own, as in Pages and Word. Landing inside a list item, every
    /// line the paste starts is an item of that list, the rest of the item's line
    /// included, so pasting items before an item's text reorders the list.
    private func placingListItems(_ pasted: NSAttributedString, at target: NSRange) -> NSAttributedString {
        let text = string as NSString
        let breaks: [unichar] = [0x0A, 0x0D, 0x2029]
        let location = target.location
        guard location > 0, location <= text.length, !breaks.contains(text.character(at: location - 1)) else { return pasted }
        let result = NSMutableAttributedString(attributedString: pasted)
        let first = (pasted.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        result.deleteCharacters(in: NSRange(location: 0, length: MarkdownRichText.listMarkerLength(of: first, in: pasted)))

        let destination = paragraphStyle(at: location - 1)
        guard let destinationList = destination.textLists.last else { return result }
        // Every line after the first: its start and its range in the paste, which
        // is empty for the rest of the item's line after a trailing break.
        let resultString = result.string as NSString
        var lines: [NSRange] = []
        var start = NSMaxRange(resultString.paragraphRange(for: NSRange(location: 0, length: 0)))
        while start > 0, breaks.contains(resultString.character(at: start - 1)) {
            let line = start < resultString.length ? resultString.paragraphRange(for: NSRange(location: start, length: 0)) : NSRange(location: start, length: 0)
            lines.append(line)
            if line.length == 0 { break }
            start = NSMaxRange(line)
        }
        // Headings, tables, code and quotes keep their own shape.
        let fits = lines.allSatisfy { line in
            guard line.length > 0 else { return true }
            let style = result.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle
            return (style?.textBlocks.isEmpty ?? true) && result.attribute(.markdownHeading, at: line.location, effectiveRange: nil) == nil
        }
        guard !lines.isEmpty, fits else { return result }

        // Pasted nesting is kept below this item's level; body lines join at it.
        func depth(_ line: NSRange) -> Int {
            line.length == 0 ? 0 : (result.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.count ?? 0
        }
        let shallowest = lines.map(depth).filter { $0 > 0 }.min() ?? 1
        var sublists: [ObjectIdentifier: NSTextList] = [:]
        let destinationStart = text.paragraphRange(for: NSRange(location: location - 1, length: 0)).location
        let destinationMarker = textStorage?.attributes(at: destinationStart, effectiveRange: nil) ?? typingAttributes
        for line in lines.reversed() {
            let base = line.length > 0 ? result.attributes(at: line.location, effectiveRange: nil) : destinationMarker
            let old = base[.paragraphStyle] as? NSParagraphStyle ?? destination
            var lists = destination.textLists
            for source in old.textLists.dropFirst(shallowest) {
                let list = sublists[ObjectIdentifier(source)] ?? NSTextList(source.kind, depth: lists.count + 1)
                sublists[ObjectIdentifier(source)] = list
                lists.append(list)
            }
            let style = document.style.listParagraphStyle(lists, from: old.textLists.isEmpty ? destination : old)
            var markerAttributes = base
            markerAttributes[.paragraphStyle] = style
            // Numbers are rewritten once the paste lands.
            let marker = NSAttributedString(string: "\t" + (lists.last ?? destinationList).marker(forItemNumber: 1) + "\t", attributes: markerAttributes)
            let markerLength = MarkdownRichText.listMarkerLength(of: line, in: result)
            if line.length > 0 { result.addAttribute(.paragraphStyle, value: style, range: line) }
            result.replaceCharacters(in: NSRange(location: line.location, length: markerLength), with: marker)
        }
        return result
    }


    private func drawn(_ colors: [NSColor]) -> [NSColor?] {
        var resolved: [NSColor?] = []
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = colors.map { $0.usingColorSpace(.sRGB) }
        }
        return resolved
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        var replacementRange = replacementRange
        if let narrowed = paragraphKeepingRange(for: insertString, replacing: replacementRange) {
            setSelectedRange(narrowed)
            if replacementRange.location != NSNotFound { replacementRange = narrowed }
        }
        var insertString = insertString
        if isPasting, let pasted = insertString as? NSAttributedString {
            let target = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
            insertString = placingListItems(pasted, at: target)
        }
        // Typing shortcuts rewrite delimiters already typed; with changes tracked
        // that would be a deletion and an insertion, so they type literally.
        let shortcutEligible = !isPasting && !hasMarkedText() && selectedRange().length == 0 && !isTrackingChanges
            && (replacementRange.location == NSNotFound || replacementRange == selectedRange())
        var insertion = insertString
        let incoming = (insertString as? NSAttributedString)
            ?? (insertString as? String).map { NSAttributedString(string: $0, attributes: typingAttributes) }
        if let incoming {
            var needsCase = false
            incoming.enumerateAttributes(in: NSRange(location: 0, length: incoming.length)) { attributes, _, _ in
                if MarkdownTextCase.supports(attributes), document.style.capitalization(for: attributes) != .asTyped { needsCase = true }
            }
            if needsCase {
                let replaced = replacementRange.location == NSNotFound ? (hasMarkedText() ? markedRange() : selectedRange()) : replacementRange
                // Only the preceding word is needed to continue Title Case;
                // do not copy or re-case a manuscript on every keystroke.
                let source = string as NSString
                var prefixStart = replaced.location
                if replaced.location > 0 {
                    source.enumerateSubstrings(in: NSRange(location: 0, length: replaced.location),
                        options: [.byWords, .reverse, .substringNotRequired]) { _, word, _, stop in
                        prefixStart = word.location
                        stop.pointee = true
                    }
                }
                let contextual = NSMutableAttributedString(string: source.substring(with: NSRange(location: prefixStart, length: replaced.location - prefixStart)))
                let inserted = NSRange(location: contextual.length, length: incoming.length)
                contextual.append(incoming)
                let mapped = MarkdownTextCase.apply(to: contextual, range: inserted, style: document.style, selection: inserted)
                insertion = contextual.attributedSubstring(from: mapped)
            }
        }
        if isTrackingChanges, !isApplyingTrackedEdit, !hasMarkedText() {
            // Typing or pasting over a selection: the selection becomes a deletion,
            // and what replaces it goes in after it, keeping its own formatting.
            let target = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
            if target.length > 0 {
                markDeleted([target], caretAfter: true)
                replacementRange = selectedRange()
            }
        }
        super.insertText(insertion, replacementRange: replacementRange)
        guard shortcutEligible, let typed = insertString as? String, typed.utf16.count == 1,
              !hasMarkedText(), let storage = textStorage,
              let shortcut = document.typingShortcut(in: storage, at: selectedRange().location, typed: typed) else { return }
        // The triggering key belongs to typing; automatic formatting gets its
        // own undo event so Undo restores the complete literal shortcut.
        breakUndoCoalescing()
        if let undoManager, undoManager.groupsByEvent, undoManager.groupingLevel == 1 {
            undoManager.endUndoGrouping()
            undoManager.beginUndoGrouping()
        }
        // Process the replacement before notifying the view or moving the caret;
        // an outer storage editing transaction leaves layout using stale ranges.
        replace(shortcut.range, with: shortcut.text)
        setSelectedRange(NSRange(location: shortcut.range.location + shortcut.caretOffset, length: 0))
        typingAttributes = shortcut.typingAttributes
    }

    /// Return leaves an empty code line and starts body text after a heading or
    /// rule. Quotes continue until their paragraph style is explicitly changed.
    override func insertNewline(_ sender: Any?) {
        // A table cell holds one line, so Return moves down a row instead.
        if moveDownInTable() { return }
        if let line = caretLine {
            let content = (string as NSString).substring(with: Self.trimmed(line.paragraph, in: string as NSString))
            if content.isEmpty, line.style.textBlocks.contains(where: { $0 is MarkdownCodeBlock }) {
                reformat(line.paragraph) { [weak self] paragraph in
                    guard let self = self else { return paragraph }
                    return self.document.applyingBody(to: paragraph)
                }
                return
            }
        }
        super.insertNewline(sender)
        // A heading or rule is one paragraph long; the next one is body text.
        guard typingAttributes[.markdownHeading] != nil
                || (typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last is MarkdownRuleBlock,
              let storage = textStorage else { return }
        var body = document.style.bodyAttributes
        // The chosen font and color carry on, as they do in a word processor.
        if let family = typingAttributes[.manuscriptFont] {
            body[.manuscriptFont] = family
        }
        if let color = typingAttributes[.manuscriptColor] {
            body[.manuscriptColor] = color
            body[.foregroundColor] = document.style.color(for: body)
        }
        if let paragraph = typingAttributes[.paragraphStyle] as? NSParagraphStyle,
           paragraph.textBlocks.contains(where: { $0 is MarkdownQuoteBlock }) {
            let style = document.style.bodyParagraphStyle.mutableCopy() as! NSMutableParagraphStyle
            style.textBlocks = paragraph.textBlocks
            body[.paragraphStyle] = style
        }
        document.style.apply(to: &body)
        let paragraph = (string as NSString).paragraphRange(for: selectedRange())
        if paragraph.length <= 1, shouldChangeText(in: paragraph, replacementString: nil) {
            storage.setAttributes(body, range: paragraph)
            didChangeText()
        }
        typingAttributes = body
    }

    private struct CaretLine {
        let paragraph: NSRange
        let style: NSParagraphStyle
    }

    private var caretLine: CaretLine? {
        guard let storage = textStorage, selectedRange().length == 0 else { return nil }
        let text = string as NSString
        let caret = selectedRange().location
        let paragraph = text.paragraphRange(for: NSRange(location: caret, length: 0))
        let attributes = paragraph.length > 0 && paragraph.location < storage.length
            ? storage.attributes(at: paragraph.location, effectiveRange: nil) : typingAttributes
        return CaretLine(paragraph: paragraph, style: attributes[.paragraphStyle] as? NSParagraphStyle ?? .default)
    }

    private static func trimmed(_ paragraph: NSRange, in text: NSString) -> NSRange {
        var range = paragraph
        while range.length > 0, [0x0A, 0x0D, 0x2029].contains(text.character(at: NSMaxRange(range) - 1)) { range.length -= 1 }
        return range
    }

    /// Gives `paragraph` the block formatting `transform` applies, keeping its
    /// inline formatting. The caret lands after any marker the block adds.
    private func reformat(_ paragraph: NSRange, _ transform: (NSAttributedString) -> NSAttributedString) {
        guard let storage = textStorage else { return }
        let rest = storage.attributedSubstring(from: paragraph)
        let replacement = transform(rest)
        // Formatting a sample gives the attributes new typing takes in an empty paragraph.
        let sample = transform(NSAttributedString(string: "X", attributes: rest.length > 0 ? rest.attributes(at: 0, effectiveRange: nil) : typingAttributes))
        let marker = sample.length - 1
        let attributes = sample.attributes(at: marker, effectiveRange: nil)
        replace(paragraph, with: replacement)
        setSelectedRange(NSRange(location: paragraph.location + marker, length: 0))
        typingAttributes = attributes
    }

    /// One undo step, so ⌘Z brings back exactly what was typed.
    @discardableResult private func replace(_ range: NSRange, with replacement: NSAttributedString) -> Bool {
        guard let storage = textStorage else { return false }
        if isTrackingChanges, !isApplyingTrackedEdit,
           (storage.string as NSString).substring(with: range) != replacement.string {
            return replaceTracked(range, with: replacement)
        }
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return false }
        storage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        breakUndoCoalescing()
        return true
    }

    override func insertLineBreak(_ sender: Any?) {
        if !moveDownInTable() { super.insertLineBreak(sender) }
    }

    override func deleteBackward(_ sender: Any?) {
        if protectsTableEdge(forward: false) { return }
        if let storage = textStorage, selectedRange().length == 0 {
            let selection = selectedRange()
            let paragraph = (storage.string as NSString).paragraphRange(for: selection)
            let style = paragraphStyle(at: paragraph.location)
            // Only an item's own marker is taken apart here. A continuation paragraph
            // or an empty last line deletes back into the line above as usual.
            if paragraph.length > 0, !style.textLists.isEmpty {
                let markerLength = MarkdownRichText.listMarkerLength(of: paragraph, in: storage)
                if markerLength > 0, selection.location <= paragraph.location + markerLength {
                    if style.textLists.count > 1 {
                        adjustIndent(false)
                    } else {
                        var bodyAttributes = paragraph.location < storage.length
                            ? storage.attributes(at: paragraph.location, effectiveRange: nil)
                            : typingAttributes
                        let bodyStyle = style.mutableCopy() as! NSMutableParagraphStyle
                        bodyStyle.textLists = []
                        bodyStyle.headIndent = 0
                        bodyStyle.firstLineHeadIndent = 0
                        bodyStyle.tabStops = document.style.bodyParagraphStyle.tabStops
                        bodyAttributes[.paragraphStyle] = bodyStyle
                        let markerRange = NSRange(location: paragraph.location, length: markerLength)
                        let contentRange = NSRange(location: paragraph.location + markerLength, length: paragraph.length - markerLength)
                        if replace(markerRange, with: NSAttributedString()) {
                            let newParagraph = NSRange(location: paragraph.location, length: contentRange.length)
                            if newParagraph.length > 0 {
                                storage.addAttributes(bodyAttributes, range: newParagraph)
                            }
                            typingAttributes = bodyAttributes
                            setSelectedRange(NSRange(location: paragraph.location, length: 0))
                        }
                    }
                    return
                }
            }
        }
        super.deleteBackward(sender)
    }



    override func deleteForward(_ sender: Any?) {
        if protectsTableEdge(forward: true) { return }
        // At the end of a line, the next item's text joins this one without
        // dragging its marker along into the middle of the line.
        let selection = selectedRange()
        if selection.length == 0, selection.location < (string as NSString).length,
           [0x0A, 0x0D, 0x2029].contains((string as NSString).character(at: selection.location)),
           let marker = listMarker(at: selection.location + 1) {
            if replace(NSRange(location: selection.location, length: marker.contentStart - selection.location), with: NSAttributedString()) {
                setSelectedRange(NSRange(location: selection.location, length: 0))
            }
            return
        }
        super.deleteForward(sender)
    }

    // MARK: Tables

    private func paragraphStyle(at location: Int) -> NSParagraphStyle {
        guard let storage = textStorage, location < storage.length else {
            return typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default
        }
        return storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle ?? .default
    }

    /// The caret's paragraph is in a table.
    var selectionInTable: Bool {
        selectionParagraphStyle.textBlocks.last is NSTextTableBlock
    }

    private var selectionParagraphStyle: NSParagraphStyle {
        selectedRange().length == 0
            ? typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default
            : paragraphStyle(at: selectedRange().location)
    }

    /// Tables go between top-level paragraphs: not inside lists, quotes, code or other tables.
    var canInsertTable: Bool {
        let style = selectionParagraphStyle
        return style.textLists.isEmpty && style.textBlocks.isEmpty
    }

    /// Inserts an empty table, header row included, after the caret's paragraph,
    /// or in its place when that paragraph is empty, and puts the caret in its first cell.
    func insertTable(rows: Int = 3, columns: Int = 3) {
        guard canInsertTable, let storage = textStorage else { return }
        let text = string as NSString
        let paragraph = text.paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
        let content = Self.trimmed(paragraph, in: text)
        let empty = Array(repeating: Array(repeating: NSAttributedString(), count: columns), count: rows)
        let table = document.table(empty, alignments: Array(repeating: .left, count: columns)).text
        let replacement = NSMutableAttributedString()
        let range: NSRange
        if content.length == 0 {
            range = paragraph
        } else {
            range = NSRange(location: NSMaxRange(paragraph), length: 0)
            // The last paragraph has no break to end it before the table.
            if NSMaxRange(content) == NSMaxRange(paragraph) {
                replacement.append(NSAttributedString(string: "\n", attributes: storage.attributes(at: content.location, effectiveRange: nil)))
            }
        }
        let tableStart = range.location + replacement.length
        replacement.append(table)
        // Something to write in after a table that ends the document.
        if NSMaxRange(range) >= storage.length {
            replacement.append(NSAttributedString(string: "\n", attributes: document.style.bodyAttributes))
        }
        replace(range, with: replacement)
        setSelectedRange(NSRange(location: tableStart, length: 0))
        typingAttributes = storage.attributes(at: tableStart, effectiveRange: nil)

    }

    /// The alignment of the caret's column, read from its cell.
    var selectedColumnAlignment: MarkdownRichText.TableAlignment? {
        let style = selectionParagraphStyle
        guard style.textBlocks.last is NSTextTableBlock else { return nil }
        return switch style.alignment { case .center: .center; case .right: .right; default: .left }
    }

    func alignColumn(_ alignment: MarkdownRichText.TableAlignment) {
        guard selectedColumnAlignment != alignment else { return }
        rebuildTable { _, alignments, _, column in alignments[column] = alignment }
    }

    func editTable(_ edit: MarkdownTableEdit) {
        let blank = NSAttributedString()
        rebuildTable { cells, alignments, row, column in
            switch edit {
            case .rowAbove: cells.insert(Array(repeating: blank, count: alignments.count), at: row)
            case .rowBelow: cells.insert(Array(repeating: blank, count: alignments.count), at: row + 1); row += 1
            case .columnLeft, .columnRight:
                if edit == .columnRight { column += 1 }
                alignments.insert(.left, at: column)
                for index in cells.indices { cells[index].insert(blank, at: column) }
            case .deleteRow: cells.remove(at: row); row = min(row, cells.count - 1)
            case .deleteColumn:
                alignments.remove(at: column)
                for index in cells.indices { cells[index].remove(at: column) }
                column = min(column, alignments.count - 1)
            case .deleteTable: cells = []
            }
        }
    }

    /// Rebuilds the table around the caret with `change` applied to its cells,
    /// alignments and the caret's cell, as one undo step, keeping every other
    /// cell's content and formatting. No cells left removes the table.
    private func rebuildTable(_ change: (inout [[NSAttributedString]], inout [MarkdownRichText.TableAlignment], inout Int, inout Int) -> Void) {
        guard let storage = textStorage, let grid = document.tableGrid(at: selectedRange().location, in: storage) else { return }
        var cells = grid.cells, alignments = grid.alignments
        var row = grid.row, column = grid.column
        change(&cells, &alignments, &row, &column)
        guard !cells.isEmpty, !alignments.isEmpty else {
            guard replace(grid.range, with: NSAttributedString()) else { return }
            setSelectedRange(NSRange(location: min(grid.range.location, storage.length), length: 0))
            return
        }
        let rebuilt = document.table(cells, alignments: alignments)
        guard replace(grid.range, with: rebuilt.text) else { return }
        let start = grid.range.location + rebuilt.starts[row][column]
        setSelectedRange(NSRange(location: start + (cells[row][column]).length, length: 0))
        typingAttributes = storage.attributes(at: start, effectiveRange: nil)
    }

    /// Return moves down or appends a row. A second Return removes that untouched
    /// row and places the caret in a body paragraph outside the table.
    private func moveDownInTable() -> Bool {
        guard let storage = textStorage, let grid = document.tableGrid(at: selectedRange().location, in: storage) else { return false }
        guard grid.row + 1 < grid.cells.count else {
            if let row = returnRow, selectedRange() == NSRange(location: row.caret, length: 0),
               NSMaxRange(row.range) == NSMaxRange(grid.range), grid.cells[grid.row].allSatisfy({ $0.length == 0 }) {
                let end = NSMaxRange(grid.range)
                let following = (string as NSString).paragraphRange(for: NSRange(location: end, length: 0))
                let style = paragraphStyle(at: end)
                let emptyBody = following.length > 0 && Self.trimmed(following, in: string as NSString).length == 0
                    && style.textBlocks.isEmpty && style.textLists.isEmpty && style.headerLevel == 0
                let body = document.style.bodyAttributes
                guard replace(row.range, with: NSAttributedString(string: emptyBody ? "" : "\n", attributes: body)) else { return true }
                setSelectedRange(NSRange(location: row.range.location, length: 0))
                typingAttributes = body
                scrollRangeToVisible(selectedRange())
            } else if let table = (paragraphStyle(at: selectedRange().location).textBlocks.last as? NSTextTableBlock)?.table as? MarkdownTable {
                if let row = appendRow(to: table, row: grid.cells.count, at: NSMaxRange(grid.range), column: grid.column) {
                    returnRow = (row, selectedRange().location)
                }
            } else {
                // External RTF tables gain WriterTex's cell styles on their first edit.
                editTable(.rowBelow)
                if let added = document.tableGrid(at: selectedRange().location, in: storage), added.cells.count == grid.cells.count + 1 {
                    returnRow = (NSRange(location: NSMaxRange(added.range) - added.alignments.count, length: added.alignments.count), selectedRange().location)
                }
            }
            return true
        }
        let text = string as NSString
        var location = grid.range.location
        while location < NSMaxRange(grid.range) {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            if let cell = paragraphStyle(at: paragraph.location).textBlocks.last as? NSTextTableBlock,
               cell.startingRow == grid.row + 1, cell.startingColumn == grid.column {
                setSelectedRange(NSRange(location: NSMaxRange(MarkdownRichText.contentRange(of: paragraph, in: storage)), length: 0))
                return true
            }
            location = NSMaxRange(paragraph)
        }
        return true
    }

    /// Append cells without replacing the existing table or its contents.
    private func appendRow(to table: MarkdownTable, row: Int, at location: Int, column: Int) -> NSRange? {
        guard let storage = textStorage else { return nil }
        let cells = NSMutableAttributedString()
        for index in 0..<table.numberOfColumns {
            cells.append(NSAttributedString(string: "\n", attributes: document.cellAttributes(table, row: row, column: index)))
        }
        let added = NSRange(location: location, length: cells.length)
        if location == storage.length {
            cells.append(NSAttributedString(string: "\n", attributes: document.style.bodyAttributes))
        }
        guard replace(NSRange(location: location, length: 0), with: cells) else { return nil }
        setSelectedRange(NSRange(location: location + column, length: 0))
        typingAttributes = storage.attributes(at: selectedRange().location, effectiveRange: nil)
        scrollRangeToVisible(selectedRange())
        return added
    }

    /// Backspace immediately after a table removes the whole table. Other edge
    /// deletions must not merge a cell with its neighbor or the following body.
    private func protectsTableEdge(forward: Bool) -> Bool {
        guard let storage = textStorage, selectedRange().length == 0 else { return false }
        let text = string as NSString
        let breakIndex = forward ? selectedRange().location : selectedRange().location - 1
        guard breakIndex >= 0, breakIndex < text.length, text.character(at: breakIndex) == 0x0A else { return false }
        let before = text.paragraphRange(for: NSRange(location: breakIndex, length: 0))
        let after = NSMaxRange(before) < text.length ? text.paragraphRange(for: NSRange(location: NSMaxRange(before), length: 0)) : nil
        func cell(_ paragraph: NSRange?) -> NSTextTableBlock? {
            guard let paragraph, paragraph.length > 0 else { return nil }
            return (storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock
        }
        switch (cell(before), cell(after)) {
        case (nil, nil): return false
        case (nil, _?): if before.length == 1 { return false }
        case (let previous?, nil):
            if !forward {
                let range = storage.range(of: previous.table, at: breakIndex)
                guard range.location != NSNotFound, range.length > 0 else { return true }
                let attributes = after.map { storage.attributes(at: $0.location, effectiveRange: nil) }
                    ?? document.style.bodyAttributes
                guard replace(range, with: NSAttributedString()) else { return true }
                setSelectedRange(NSRange(location: range.location, length: 0))
                typingAttributes = attributes
                scrollRangeToVisible(selectedRange())
                return true
            }
        case (_?, _?): break
        }
        NSSound.beep()
        return true
    }

    override func insertTab(_ sender: Any?) {
        returnRow = nil
        if moveToCell(forward: true) { return }
        let style = (typingAttributes[.paragraphStyle] as? NSParagraphStyle)
            ?? (selectedRange().location < (textStorage?.length ?? 0)
                ? textStorage?.attribute(.paragraphStyle, at: selectedRange().location, effectiveRange: nil) as? NSParagraphStyle
                : nil)
        if style?.textLists.isEmpty == false {
            adjustIndent(true)
        } else {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        returnRow = nil
        if moveToCell(forward: false) { return }
        let style = (typingAttributes[.paragraphStyle] as? NSParagraphStyle)
            ?? (selectedRange().location < (textStorage?.length ?? 0)
                ? textStorage?.attribute(.paragraphStyle, at: selectedRange().location, effectiveRange: nil) as? NSParagraphStyle
                : nil)
        if style?.textLists.isEmpty == false || (style?.headIndent ?? 0) > 0 {
            adjustIndent(false)
        } else {
            super.insertBacktab(sender)
        }
    }

    /// Selects the next or previous cell's text; Tab in the last cell adds a row.
    private func moveToCell(forward: Bool) -> Bool {
        let text = string as NSString
        guard let storage = textStorage, storage.length > 0 else { return false }
        // A selection may span cells. Anchor navigation to its first paragraph;
        // treating the whole selection as a cell can insert overlapping row indices.
        let here = text.paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
        func cell(at paragraph: NSRange) -> NSTextTableBlock? {
            guard paragraph.location < storage.length else { return nil }
            return (storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock
        }
        guard let current = cell(at: here), let table = current.table as? MarkdownTable else { return false }
        var paragraph = here
        var rowEnd = NSMaxRange(here)
        while true {
            let next = forward ? NSMaxRange(paragraph) : paragraph.location - 1
            guard next >= 0, next < storage.length else { break }
            paragraph = text.paragraphRange(for: NSRange(location: next, length: 0))
            guard let block = cell(at: paragraph), block.table === table else { break }
            rowEnd = NSMaxRange(paragraph)
            if block !== current {
                var content = paragraph
                if content.length > 0, text.character(at: NSMaxRange(content) - 1) == 0x0A { content.length -= 1 }
                setSelectedRange(content)
                return true
            }
        }
        guard forward else { return true }
        _ = appendRow(to: table, row: current.startingRow + 1, at: rowEnd, column: 0)
        return true
    }

    /// The Font panel and Format menu send font changes; only bold and italic carry
    /// meaning here, and the style sheet owns family and size. Converting a plain and
    /// a bold-italic probe tells whether the change adds or removes each trait.
    override func changeFont(_ sender: Any?) {
        let manager = sender as? NSFontManager ?? .shared
        let plain = GlobalSerifAppearance.unstyledSystemFont(ofSize: document.style.manuscript.body.size)
        let full = manager.convert(plain, toHaveTrait: [.boldFontMask, .italicFontMask])
        let converted = (manager.traits(of: manager.convert(plain)), manager.traits(of: manager.convert(full)))
        for (trait, inline) in [(NSFontTraitMask.boldFontMask, MarkdownInlineStyle.strong), (.italicFontMask, .emphasis)] {
            switch (converted.0.contains(trait), converted.1.contains(trait)) {
            case (true, true): setInlineStyle(inline, enabled: true)
            case (false, false): setInlineStyle(inline, enabled: false)
            default: break
            }
        }
    }

    /// Styles every run of the selection shares; a mixed selection shows a style as off.
    var selectedInlineStyle: MarkdownInlineStyle {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return MarkdownInlineStyle(typingAttributes).effective(inherited: document.style.traits(of: MarkdownStyleSheet.styleKey(for: typingAttributes))) }
        var shared = MarkdownInlineStyle(rawValue: ~0)
        storage.enumerateAttributes(in: range) { attributes, _, _ in
            shared.formIntersection(MarkdownInlineStyle(attributes).effective(inherited: document.style.traits(of: MarkdownStyleSheet.styleKey(for: attributes))))
        }
        return shared
    }

    /// A code span holds plain text on one line outside a code block: no images or wiki links.
    private func canMakeCode(_ range: NSRange) -> Bool {
        func inCodeBlock(_ attributes: [NSAttributedString.Key: Any]) -> Bool {
            (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last is MarkdownCodeBlock
        }
        guard range.length > 0, let storage = textStorage else { return !inCodeBlock(typingAttributes) }
        guard (string as NSString).rangeOfCharacter(from: .newlines, range: range).location == NSNotFound else { return false }
        var allowed = true
        storage.enumerateAttributes(in: range) { attributes, _, stop in
            if attributes[.attachment] != nil || attributes[.markdownSpan] != nil || inCodeBlock(attributes) {
                allowed = false
                stop.pointee = true
            }
        }
        return allowed
    }

    /// Drops the equation at the caret, replacing any selection, as Pages does; it takes the
    /// surrounding run's font and color. With `range`, retypesets the equation already there.
    @discardableResult
    func insertOrUpdateEquation(latex: String, at range: NSRange? = nil) -> Bool {
        guard EquationAttachment.parses(latex), let storage = textStorage else { return false }
        let target = range ?? selectedRange()
        var attributes: [NSAttributedString.Key: Any]
        if let range {
            // Only the attachment itself changes; its run keeps its attributes.
            guard range.length == 1, NSMaxRange(range) <= storage.length,
                  storage.attribute(.attachment, at: range.location, effectiveRange: nil) is EquationAttachment else { return false }
            attributes = storage.attributes(at: range.location, effectiveRange: nil)
        } else {
            // Not inside a code block, where an attachment would be stray.
            guard !((typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last is MarkdownCodeBlock) else { return false }
            attributes = typingAttributes
            // An attachment is never part of a link or a code span.
            attributes[.link] = nil
            attributes[.markdownSpan] = nil
            var inline = MarkdownInlineStyle(attributes)
            inline.remove(.code)
            inline.store(in: &attributes)
            document.style.apply(to: &attributes)
        }
        attributes[.attachment] = EquationAttachment(latex: latex)
        guard replace(target, with: NSAttributedString(string: "\u{FFFC}", attributes: attributes)) else { return false }
        setSelectedRange(NSRange(location: target.location + 1, length: 0))
        return true
    }

    /// Like tables, figures go after the current paragraph without replacing selected prose.
    @discardableResult
    func insertFigure(image: NSImage, alt: String, url: String) -> Bool {
        guard canInsertTable, let storage = textStorage,
              image.size.width > 0, image.size.height > 0 else { return false }
        let text = string as NSString
        let paragraph = text.paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
        let content = Self.trimmed(paragraph, in: text)
        let replacement = NSMutableAttributedString()
        let range: NSRange
        if content.length == 0 {
            range = paragraph
        } else {
            range = NSRange(location: NSMaxRange(paragraph), length: 0)
            if NSMaxRange(content) == NSMaxRange(paragraph) {
                replacement.append(NSAttributedString(string: "\n", attributes: storage.attributes(at: content.location, effectiveRange: nil)))
            }
        }
        let width = max(100, (textContainer?.containerSize.width ?? 600) - 2 * (textContainer?.lineFragmentPadding ?? 5))
        replacement.append(document.figure(image: image, alt: alt, source: url, width: width))
        let caret = range.location + replacement.length
        if NSMaxRange(range) >= storage.length {
            replacement.append(NSAttributedString(string: "\n", attributes: document.style.bodyAttributes))
        }
        guard replace(range, with: replacement) else { return false }
        setSelectedRange(NSRange(location: caret, length: 0))
        typingAttributes = document.style.bodyAttributes
        scrollRangeToVisible(selectedRange())
        return true
    }

    /// Nil for an unhighlighted or mixed-color selection.
    var selectedHighlightColor: String? {
        func color(_ attributes: [NSAttributedString.Key: Any]) -> String? {
            let inline = MarkdownInlineStyle(attributes)
            guard inline.contains(.highlight), !inline.contains(.code) else { return nil }
            return document.style.highlightColor(for: attributes).sRGBColorCode
        }
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return color(typingAttributes) }
        var colors = Set<String?>()
        storage.enumerateAttributes(in: range) { attributes, _, stop in
            colors.insert(color(attributes))
            if colors.count > 1 { stop.pointee = true }
        }
        return colors.count == 1 ? colors.first! : nil
    }

    func setInlineStyle(_ inline: MarkdownInlineStyle, enabled: Bool, highlightColor: String? = nil) {
        let range = selectedRange()
        if inline.contains(.code), enabled, !canMakeCode(range) { return }
        func updating(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var updated = attributes
            var current = MarkdownInlineStyle(attributes)
            if enabled { current.formUnion(inline) } else { current.subtract(inline) }
            let inherited = document.style.traits(of: MarkdownStyleSheet.styleKey(for: attributes))
            let suppress = MarkdownInlineStyle(rawValue: inline.intersection(.paragraphTraits).rawValue << 8)
            current.subtract(suppress)
            if !enabled {
                current.formUnion(MarkdownInlineStyle(rawValue: inline.intersection(inherited).rawValue << 8))
            }
            if enabled, !inline.intersection([.subScript, .superScript]).isEmpty {
                let opposite: MarkdownInlineStyle = inline.contains(.superScript) ? .subScript : .superScript
                current.remove(opposite)
                if inherited.contains(opposite) {
                    current.insert(MarkdownInlineStyle(rawValue: opposite.rawValue << 8))
                }
            }
            // Code paints its own background, so it replaces a highlight.
            if enabled, inline.contains(.code) { current.remove(.highlight) }
            if enabled, inline.contains(.highlight), let highlightColor {
                updated[.manuscriptHighlightColor] = highlightColor
            }
            if !current.contains(.highlight) { updated[.manuscriptHighlightColor] = nil }
            current.store(in: &updated)
            document.style.apply(to: &updated)
            return updated
        }
        guard range.length > 0, let storage = textStorage else {
            typingAttributes = updating(typingAttributes)
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            storage.setAttributes(updating(attributes), range: subrange)
        }
        storage.endEditing()
        didChangeText()
    }

    /// The family every run of the selection shares, nil for the style's own;
    /// `mixed` when the runs differ.
    var fontSelection: (family: String?, mixed: Bool) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return (typingAttributes[.manuscriptFont] as? String, false) }
        var families = Set<String?>()
        storage.enumerateAttribute(.manuscriptFont, in: range) { value, _, stop in
            families.insert(value as? String)
            if families.count > 1 { stop.pointee = true }
        }
        return (families.first ?? nil, families.count > 1)
    }

    var codeFontSelection: (family: String?, mixed: Bool) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else {
            return (typingAttributes[.manuscriptMonoFont] as? String, false)
        }
        var families = Set<String?>()
        storage.enumerateAttribute(.manuscriptMonoFont, in: range) { value, _, stop in
            families.insert(value as? String)
            if families.count > 1 { stop.pointee = true }
        }
        return (families.first ?? nil, families.count > 1)
    }

    var selectedCapitalization: ManuscriptStyle.Capitalization? {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return document.style.capitalization(for: typingAttributes) }
        var rules = Set<ManuscriptStyle.Capitalization>()
        storage.enumerateAttributes(in: range) { attributes, _, _ in
            if MarkdownTextCase.supports(attributes) { rules.insert(document.style.capitalization(for: attributes)) }
        }
        return rules.count == 1 ? rules.first : nil
    }

    func setCapitalization(_ rule: ManuscriptStyle.Capitalization) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else {
            guard MarkdownTextCase.supports(typingAttributes) else { return }
            typingAttributes[.manuscriptCapitalization] = rule.rawValue
            return
        }
        let changed = NSMutableAttributedString(attributedString: storage)
        storage.enumerateAttributes(in: range) { attributes, run, _ in
            guard MarkdownTextCase.supports(attributes) else { return }
            let inherited = document.style.styles[MarkdownStyleSheet.styleKey(for: attributes)].capitalization ?? .asTyped
            if rule == inherited { changed.removeAttribute(.manuscriptCapitalization, range: run) }
            else { changed.addAttribute(.manuscriptCapitalization, value: rule.rawValue, range: run) }
        }
        let mapped = MarkdownTextCase.apply(to: changed, range: range, style: document.style, selection: range)
        if replace(range, with: changed.attributedSubstring(from: mapped)) { setSelectedRange(mapped) }
    }

    /// Effective size, including the level default; nil means mixed sizes.
    var selectedFontSize: CGFloat? {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return document.style.fontSize(for: typingAttributes) }
        var sizes = Set<CGFloat>()
        storage.enumerateAttributes(in: range) { attributes, _, stop in
            sizes.insert(document.style.fontSize(for: attributes))
            if sizes.count > 1 { stop.pointee = true }
        }
        return sizes.count == 1 ? sizes.first : nil
    }

    func setFontSize(_ size: CGFloat?) {
        if let size, !size.isFinite || !MarkdownStyleSheet.fontSizeRange.contains(size) { return }
        setFontAttribute(.manuscriptFontSize, value: size)
    }

    /// Starts a live size change and returns the size it starts from: the
    /// selection's shared size, or its first run's when sizes are mixed.
    @discardableResult
    func beginLiveFontSize() -> CGFloat {
        let range = selectedRange()
        let text = range.length > 0 ? textStorage?.attributedSubstring(from: range) : nil
        if liveFontSizeOrigin == nil {
            liveFontSizeOrigin = (range, text, typingAttributes)
        }
        if let text, text.length > 0 {
            return document.style.fontSize(for: text.attributes(at: 0, effectiveRange: nil))
        }
        return document.style.fontSize(for: typingAttributes)
    }

    /// Shows `size` without registering undo; `endLiveFontSize` records the result.
    func previewFontSize(_ size: CGFloat) {
        guard liveFontSizeOrigin != nil else { return setFontSize(size) }
        withoutUndoRegistration { setFontSize(size) }
    }

    /// Restores the text as it was when the live change began, then applies
    /// `size` (if any) as a single undoable change.
    func endLiveFontSize(commit size: CGFloat?) {
        guard let origin = liveFontSizeOrigin else {
            if let size { setFontSize(size) }
            return
        }
        liveFontSizeOrigin = nil
        withoutUndoRegistration {
            typingAttributes = origin.typing
            guard let text = origin.text, let storage = textStorage,
                  NSMaxRange(origin.range) <= storage.length,
                  storage.attributedSubstring(from: origin.range).string == text.string,
                  shouldChangeText(in: origin.range, replacementString: nil) else { return }
            storage.beginEditing()
            text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, run, _ in
                storage.setAttributes(attributes, range: NSRange(location: origin.range.location + run.location, length: run.length))
            }
            storage.endEditing()
            didChangeText()
        }
        // Reselecting resets typing attributes, so only do it if the selection moved.
        if selectedRange() != origin.range, NSMaxRange(origin.range) <= (textStorage?.length ?? 0) {
            setSelectedRange(origin.range)
        }
        if let size { setFontSize(size) }
    }

    private func withoutUndoRegistration(_ body: () -> Void) {
        guard let undoManager else { return body() }
        undoManager.disableUndoRegistration()
        defer { undoManager.enableUndoRegistration() }
        body()
    }

    /// Sets the selection, or what's typed next, in `family`; nil returns it to the style's font.
    func setFontFamily(_ family: String?) {
        setFontAttribute(.manuscriptFont, value: family)
    }

    /// Sets code in the selection, or what's typed next, in `family`; nil returns it to the manuscript's mono font.
    func setMonoFontFamily(_ family: String?) {
        setFontAttribute(.manuscriptMonoFont, value: family)
    }

    private func setFontAttribute(_ key: NSAttributedString.Key, value: Any?) {
        let range = selectedRange()
        func updating(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var updated = attributes
            updated[key] = value
            if key == .manuscriptFontSize, let size = value as? CGFloat {
                updated.removeValue(forKey: key)
                if size != document.style.fontSize(for: updated) { updated[key] = size }
            }
            document.style.apply(to: &updated)
            return updated
        }
        guard range.length > 0, let storage = textStorage else {
            typingAttributes = updating(typingAttributes)
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            storage.setAttributes(updating(attributes), range: subrange)
        }
        storage.endEditing()
        didChangeText()
    }

    /// The color code every run of the selection shares, nil for its role's
    /// own; `mixed` when the runs differ.
    var colorSelection: (code: String?, mixed: Bool) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return (typingAttributes[.manuscriptColor] as? String, false) }
        var codes = Set<String?>()
        storage.enumerateAttribute(.manuscriptColor, in: range) { value, _, stop in
            codes.insert(value as? String)
            if codes.count > 1 { stop.pointee = true }
        }
        return (codes.first ?? nil, codes.count > 1)
    }

    /// Draws the selection, or what's typed next, in the color `code` names;
    /// nil returns it to its role's color.
    func setTextColor(_ code: String?) {
        let range = selectedRange()
        func updating(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var updated = attributes
            updated[.manuscriptColor] = code
            updated[.foregroundColor] = document.style.color(for: updated)
            return updated
        }
        guard range.length > 0, let storage = textStorage else {
            typingAttributes = updating(typingAttributes)
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            storage.setAttributes(updating(attributes), range: subrange)
        }
        storage.endEditing()
        didChangeText()
    }

    private var selectedParagraphs: NSAttributedString {
        let range = (string as NSString).paragraphRange(for: selectedRange())
        if range.length > 0, let textStorage { return textStorage.attributedSubstring(from: range) }
        return NSAttributedString(string: "X", attributes: typingAttributes)
    }

    var headingSelection: (level: Int?, canApply: Bool) {
        document.headingSelection(in: formattingSelection)
    }

    /// A caret needs only one attribute run, even inside a manuscript-sized paragraph.
    private var formattingSelection: NSAttributedString {
        guard selectedRange().length == 0 else { return selectedParagraphs }
        return NSAttributedString(string: "X", attributes: typingAttributes)
    }

    func setHeadingLevel(_ level: Int) {
        let heading = headingSelection
        guard (0...6).contains(level), heading.canApply, heading.level != level else { return }
        formatParagraphs { document.applyingHeading(level, to: $0) }
    }

    var quoteSelection: (isQuoted: Bool, containsQuote: Bool, canApply: Bool) {
        document.quoteSelection(in: formattingSelection)
    }
    var codeSelection: (isCode: Bool, containsCode: Bool, canApply: Bool) {
        document.codeSelection(in: formattingSelection)
    }


    var currentParagraphAlignment: NSTextAlignment? {
        var alignments = Set<Int>()
        let text = formattingSelection
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            let alignment = (value as? NSParagraphStyle)?.alignment ?? .natural
            alignments.insert((alignment == .natural ? NSTextAlignment.left : alignment).rawValue)
        }
        return alignments.count == 1 ? alignments.first.flatMap(NSTextAlignment.init(rawValue:)) : nil
    }

    func setParagraphAlignment(_ alignment: NSTextAlignment) {
        formatParagraphs { document.applyingAlignment(alignment, to: $0) }
    }

    @objc func alignParagraphLeft(_ sender: Any?) {
        setParagraphAlignment(.left)
    }

    @objc func alignParagraphCenter(_ sender: Any?) {
        setParagraphAlignment(.center)
    }

    @objc func alignParagraphRight(_ sender: Any?) {
        setParagraphAlignment(.right)
    }

    @objc func alignParagraphJustified(_ sender: Any?) {
        setParagraphAlignment(.justified)
    }


    func setBlockQuote(_ enabled: Bool) {
        let quote = quoteSelection
        guard quote.canApply, enabled ? !quote.isQuoted : quote.containsQuote else { return }
        formatParagraphs { document.applyingQuote(enabled, to: $0) }
    }

    func setCodeBlock(_ enabled: Bool) {
        let code = codeSelection
        guard code.canApply, enabled ? !code.isCode : code.containsCode else { return }
        formatParagraphs { document.applyingCode(enabled, to: $0) }
    }

    /// Paragraph styles share the same selection-preserving native undo path.
    private func formatParagraphs(selectionOnly: Bool = false, _ transform: (NSAttributedString) -> NSAttributedString) {
        guard let storage = textStorage else { return }
        let selection = selectedRange()
        let range = selectionOnly ? selection : (string as NSString).paragraphRange(for: selection)
        let source = selectionOnly
            ? (range.length > 0 ? storage.attributedSubstring(from: range) : NSAttributedString(string: "X", attributes: typingAttributes))
            : selectedParagraphs
        let formatted = NSMutableAttributedString(attributedString: transform(source))
        let localSelection = NSRange(location: max(0, selection.location - range.location), length: selection.length)
        let mapped = MarkdownTextCase.apply(to: formatted, range: NSRange(location: 0, length: formatted.length),
                                            style: document.style, selection: localSelection)
        guard range.length > 0 else {
            typingAttributes = formatted.attributes(at: 0, effectiveRange: nil)
            return
        }
        if formatted.string != source.string {
            if replace(range, with: formatted) {
                setSelectedRange(NSRange(location: range.location + mapped.location, length: mapped.length))
            }
            return
        }
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        formatted.enumerateAttributes(in: NSRange(location: 0, length: formatted.length)) { attributes, subrange, _ in
            storage.setAttributes(attributes, range: NSRange(location: range.location + subrange.location, length: subrange.length))
        }
        storage.endEditing()
        didChangeText()
        breakUndoCoalescing()

        if selection.length == 0 {
            typingAttributes = storage.attributes(at: min(selection.location, storage.length - 1), effectiveRange: nil)
        }
    }

    var listSelection: (kind: MarkdownListKind?, containsList: Bool, canApply: Bool) {
        document.listSelection(in: formattingSelection)
    }

    /// Choosing the selection's current list style again turns it back into body text, as in Notes.
    func setListKind(_ kind: MarkdownListKind?) {
        let current = listSelection
        let target = kind == current.kind ? nil : kind
        guard current.canApply, target != nil || current.containsList, let storage = textStorage else { return }
        let selection = selectedRange()
        let range = (string as NSString).paragraphRange(for: selection)
        let original = storage.attributedSubstring(from: range)
        let formatted = document.applyingList(target, to: original, typingAttributes: typingAttributes)
        func markerLength(_ text: NSAttributedString) -> Int {
            MarkdownRichText.listMarkerLength(of: (text.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0)), in: text)
        }
        let oldMarker = markerLength(original), newMarker = markerLength(formatted)
        replace(range, with: formatted)
        // Keep the caret or selection on the same text as markers come and go.
        let start = max(selection.location + newMarker - oldMarker, range.location + newMarker)
        let end = selection.length > 0 ? max(start, NSMaxRange(selection) + formatted.length - original.length) : start
        setSelectedRange(NSRange(location: start, length: end - start))
    }

    @objc func indentSelection(_ sender: Any?) {
        adjustIndent(true)
    }

    @objc func outdentSelection(_ sender: Any?) {
        adjustIndent(false)
    }

    /// Indents or outdents the selected paragraphs. The list around them comes
    /// along so every item after a nesting change is renumbered in one edit.
    func adjustIndent(_ indent: Bool) {
        guard let storage = textStorage else { return }
        let text = string as NSString
        let selection = selectedRange()
        let range = text.paragraphRange(for: selection)
        // An empty last line has no paragraph to restyle; the next one typed takes the indent.
        guard range.length > 0 else {
            let sample = NSAttributedString(string: "X", attributes: typingAttributes)
            let shifted = document.applyingIndent(indent, to: sample, editing: NSRange(location: 0, length: 1)).text
            typingAttributes = shifted.attributes(at: 0, effectiveRange: nil)
            return
        }
        let block = listBlock(around: range)
        let edit = NSRange(location: range.location - block.location, length: range.length)
        let original = storage.attributedSubstring(from: block)
        let shifted = document.applyingIndent(indent, to: original, editing: edit)
        guard !shifted.text.isEqual(to: original) else { NSSound.beep(); return }
        // Paragraphs before the selection only seed numbering; they never change.
        let replaced = NSRange(location: range.location, length: NSMaxRange(block) - range.location)
        let replacement = shifted.text.attributedSubstring(from: NSRange(location: shifted.edit.location, length: shifted.text.length - shifted.edit.location))
        func markerLength(_ text: NSAttributedString, at location: Int) -> Int {
            MarkdownRichText.listMarkerLength(of: (text.string as NSString).paragraphRange(for: NSRange(location: location, length: 0)), in: text)
        }
        let markerChange = markerLength(shifted.text, at: shifted.edit.location) - markerLength(original, at: edit.location)
        guard replace(replaced, with: replacement) else { return }
        // Keep the caret or selection on the same text as markers change width.
        let start = max(range.location, selection.location + markerChange)
        let end = selection.length > 0 ? max(start, NSMaxRange(selection) + shifted.edit.length - edit.length) : start
        setSelectedRange(NSRange(location: start, length: end - start))
    }

    /// `paragraphs` grown to take in the list items directly above and below them.
    private func listBlock(around paragraphs: NSRange) -> NSRange {
        guard let storage = textStorage else { return paragraphs }
        let text = string as NSString
        func isListItem(_ location: Int) -> Bool {
            (storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.isEmpty == false
        }
        var block = paragraphs
        while block.location > 0 {
            let previous = text.paragraphRange(for: NSRange(location: block.location - 1, length: 0))
            guard isListItem(previous.location) else { break }
            block = NSUnionRange(previous, block)
        }
        while NSMaxRange(block) < storage.length, isListItem(NSMaxRange(block)) {
            block = NSUnionRange(block, text.paragraphRange(for: NSRange(location: NSMaxRange(block), length: 0)))
        }
        return block
    }

    /// Rewrites the numbers of the list around `range` after items arrive or
    /// leave, keeping the selection on the same text as markers change width.
    /// Tracked changes leave numbers alone rather than record them as edits.
    private func renumberList(around range: NSRange) {
        guard let storage = textStorage, !isTrackingChanges, storage.length > 0 else { return }
        let text = string as NSString
        let clamped = NSRange(location: min(range.location, storage.length - 1), length: 0)
        let block = listBlock(around: text.paragraphRange(for: NSUnionRange(clamped, NSRange(location: min(NSMaxRange(range), storage.length), length: 0))))
        let original = storage.attributedSubstring(from: block)
        let renumbered = document.applyingIndent(true, to: original, editing: NSRange(location: NSNotFound, length: 0)).text
        guard renumbered.string != original.string else { return }
        // Markers sit before each item's text, so a position keeps its paragraph
        // and its distance from that paragraph's end.
        func paragraphs(_ string: NSString) -> [NSRange] {
            var result: [NSRange] = []
            string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
                result.append(enclosing)
            }
            return result
        }
        let before = paragraphs(original.string as NSString), after = paragraphs(renumbered.string as NSString)
        func mapped(_ location: Int) -> Int {
            let local = location - block.location
            guard local >= 0, local <= original.length, before.count == after.count,
                  let index = before.firstIndex(where: { NSLocationInRange(local, $0) }) ?? (local == original.length ? before.indices.last : nil)
            else { return location > NSMaxRange(block) ? location + renumbered.length - original.length : location }
            return block.location + NSMaxRange(after[index]) - (NSMaxRange(before[index]) - local)
        }
        let selection = selectedRange()
        guard replace(block, with: renumbered) else { return }
        let start = mapped(selection.location), end = mapped(NSMaxRange(selection))
        setSelectedRange(NSRange(location: start, length: max(0, end - start)))
    }

    /// Body clears lists as well as headings.
    func setBodyStyle() {
        if listSelection.containsList { setListKind(nil) }
        setBlockQuote(false)
        setCodeBlock(false)
        setHeadingLevel(0)
    }
    /// Preserve rich manuscript styles and images between editors alongside
    /// AppKit's RTF/RTFD representations. The same hooks serve copy and drag.
    private static let manuscriptPasteboardType = ManuscriptDocument.pasteboardType

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.manuscriptPasteboardType] + super.writablePasteboardTypes
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.manuscriptPasteboardType] + super.readablePasteboardTypes
    }

    /// Rich types from other apps, read here so their formatting gains meaning.
    /// AppKit still pastes them under their legacy NeXT/Apple names on macOS 26.
    private static let richPasteboardTypes: [String: NSAttributedString.DocumentType] = [
        NSPasteboard.PasteboardType.rtf.rawValue: .rtf, "NeXT Rich Text Format v1.0 pasteboard type": .rtf,
        NSPasteboard.PasteboardType.rtfd.rawValue: .rtfd, "NeXT RTFD pasteboard type": .rtfd,
        NSPasteboard.PasteboardType.html.rawValue: .html, "Apple HTML pasteboard type": .html,
    ]

    /// A drop renumbers its list once AppKit has removed the moved original,
    /// so the edit never shifts text AppKit is still tracking.
    private var isDropping = false

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropping = true
        defer { isDropping = false }
        guard super.performDragOperation(sender) else { return false }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.renumberList(around: self.selectedRange())
        }
        return true
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        isPasting = true
        defer { isPasting = false }
        if type == Self.manuscriptPasteboardType {
            guard let data = pboard.data(forType: type),
                  let rich = try? ManuscriptDocument.decode(data, using: document) else { return false }
            // Another manuscript's pending changes travel with it; pasted into a
            // tracked document, the passage reads as accepted and is one insertion.
            keepsIncomingMarks = !isTrackingChanges
            defer { keepsIncomingMarks = false }
            // Comments belong to the passage's own manuscript; the text pastes without them.
            let pasted = NSMutableAttributedString(attributedString: isTrackingChanges ? TrackedChanges.accepted(rich) : rich)
            pasted.removeAttribute(.commentID, range: NSRange(location: 0, length: pasted.length))
            document.style.restyle(pasted, in: NSRange(location: 0, length: pasted.length))
            insertText(pasted, replacementRange: selectedRange())
            if !isDropping { renumberList(around: selectedRange()) }
            return true
        }
        if let documentType = Self.richPasteboardTypes[type.rawValue] {
            guard let data = pboard.data(forType: type),
                  let rich = try? NSAttributedString(data: data, options: [.documentType: documentType], documentAttributes: nil) else { return false }
            insertText(document.importing(rich), replacementRange: selectedRange())
            if !isDropping { renumberList(around: selectedRange()) }
            return true
        }
        // Plain text pastes as typed.
        return super.readSelection(from: pboard, type: type)
    }

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == Self.manuscriptPasteboardType {
            guard let storage = textStorage, selectedRange().length > 0,
                  let data = try? ManuscriptDocument.encode(storage.attributedSubstring(from: selectedRange())) else { return false }
            return pboard.setData(data, forType: type)
        }
        if let documentType = Self.richPasteboardTypes[type.rawValue], let storage = textStorage {
            let text = ManuscriptDocument.unscaled(acceptedForExport(storage.attributedSubstring(from: selectedRange())))
            guard let data = try? text.data(from: NSRange(location: 0, length: text.length),
                                            documentAttributes: [.documentType: documentType]) else { return false }
            return pboard.setData(data, forType: type)
        }
        guard type == .string || type.rawValue == "NSStringPboardType" else {
            return super.writeSelection(to: pboard, type: type)
        }
        guard let storage = textStorage, selectedRange().length > 0 else { return false }
        // List markers are layout, not text, so plain text carries only the items' words.
        let selection = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: selectedRange()))
        let copied = selection.string as NSString
        var paragraphs: [NSRange] = []
        copied.enumerateSubstrings(in: NSRange(location: 0, length: copied.length), options: [.byParagraphs, .substringNotRequired]) { _, _, paragraph, _ in
            paragraphs.append(paragraph)
        }
        for paragraph in paragraphs.reversed() {
            let markerLength = MarkdownRichText.listMarkerLength(of: paragraph, in: selection)
            if markerLength > 0 { selection.deleteCharacters(in: NSRange(location: paragraph.location, length: markerLength)) }
        }
        return pboard.setString(TrackedChanges.acceptedString(selection), forType: type)
    }

    // MARK: - Tracked Changes
    //
    // Every edit reaches the text through `shouldChangeText`, so that is where
    // changes are tracked: typing, paste, cut, drag, word and line deletes,
    // autocorrect, Find & Replace and Writing Tools alike. Insertions are left
    // to AppKit and marked once they land (`didChangeText`), keeping native
    // undo coalescing and pasted formatting. Deletions and replacements are
    // performed here instead, as one undoable edit that keeps the old text.

    /// Who new changes are stamped with: the authoring name from Settings.
    var trackedAuthorName: String {
        commentAuthorName()
    }


    /// Edits become pending changes instead of changing the text outright.
    var isTrackingChanges = false {
        didSet {
            guard oldValue != isTrackingChanges else { return }
            typingAttributes = untracked(typingAttributes)
        }
    }

    /// Set while this view makes an edit that must not be tracked again: a
    /// change being recorded, accepted or rejected, or a style redefinition.
    private var isApplyingTrackedEdit = false
    /// Set while an override forwards to AppKit, which may call the other
    /// `shouldChangeText` variant for the same edit.
    private var isForwardingShouldChange = false
    /// Set while an input method's provisional text is being placed.
    private var isSettingMarkedText = false
    /// A WriterTex paste with tracking off keeps the source's pending changes.
    private var keepsIncomingMarks = false
    /// Text AppKit is inserting, and whether it lands tracked or cleaned.
    private var pendingInsertion: (range: NSRange, tracked: Bool)?

    /// A stamp continues an adjacent change by the same author made recently,
    /// so one sitting's typing is one change rather than one per second.
    private func changeStamp(_ key: NSAttributedString.Key, around range: NSRange) -> String {
        guard let storage = textStorage else { return TrackedChanges.stamp(author: trackedAuthorName) }
        for index in [range.location - 1, NSMaxRange(range)] where index >= 0 && index < storage.length {
            let stamp = storage.attribute(key, at: index, effectiveRange: nil)
            if TrackedChanges.author(of: stamp) == trackedAuthorName,
               let date = TrackedChanges.date(of: stamp), Date().timeIntervalSince(date) < 600,
               let stamp = stamp as? String {
                return stamp
            }
        }
        return TrackedChanges.stamp(author: trackedAuthorName)
    }

    /// `attributes` with no pending-change marks, decorated as ordinary text.
    private func untracked(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        guard document != nil, attributes[.trackedInsertion] != nil || attributes[.trackedDeletion] != nil else { return attributes }
        var cleaned = attributes
        cleaned[.trackedInsertion] = nil
        cleaned[.trackedDeletion] = nil
        document.style.apply(to: &cleaned)
        cleaned[.foregroundColor] = document.style.color(for: cleaned)
        return cleaned
    }

    private func redraw(_ range: NSRange) {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return }
        document.style.restyle(storage, in: range)
        document.style.recolor(storage, in: range)
    }

    // MARK: Interception

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if !isForwardingShouldChange, let handled = trackChange([affectedCharRange], [replacementString]) { return handled }
        let wasForwarding = isForwardingShouldChange
        isForwardingShouldChange = true
        defer { isForwardingShouldChange = wasForwarding }
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if !allowed, !wasForwarding { pendingInsertion = nil }
        return allowed
    }

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        let strings: [String?] = replacementStrings ?? Array(repeating: nil, count: affectedRanges.count)
        if !isForwardingShouldChange, let handled = trackChange(affectedRanges.map(\.rangeValue), strings) { return handled }
        let wasForwarding = isForwardingShouldChange
        isForwardingShouldChange = true
        defer { isForwardingShouldChange = wasForwarding }
        let allowed = super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
        if !allowed, !wasForwarding { pendingInsertion = nil }
        return allowed
    }

    /// Nil lets AppKit make the edit; false means it was made here, as a change.
    private func trackChange(_ ranges: [NSRange], _ strings: [String?]) -> Bool? {
        guard let storage = textStorage, !isApplyingTrackedEdit, ranges.count == strings.count,
              undoManager?.isUndoing != true, undoManager?.isRedoing != true else { return nil }
        // Attribute-only changes (formatting) aren't tracked.
        let edits = zip(ranges, strings).compactMap { range, string in string.map { (range: range, text: $0) } }
        guard edits.count == ranges.count, !edits.isEmpty,
              edits.allSatisfy({ NSMaxRange($0.range) <= storage.length }) else { return nil }
        let source = storage.string as NSString
        // Restyling rewrites the same characters.
        guard edits.contains(where: { source.substring(with: $0.range) != $0.text }) else { return nil }

        let single = edits.count == 1 ? edits[0] : nil
        guard isTrackingChanges else {
            // Typing beside a pending change mustn't continue it once tracking is off.
            if let single, !single.text.isEmpty {
                pendingInsertion = (NSRange(location: single.range.location, length: (single.text as NSString).length), false)
            }
            return nil
        }
        // An input method's provisional text (accents, Japanese) is replaced in
        // place until committed; each version lands as an insertion.
        if hasMarkedText() || isSettingMarkedText {
            if let single {
                pendingInsertion = (NSRange(location: single.range.location, length: (single.text as NSString).length), true)
            }
            return nil
        }
        if let single, single.range.length == 0 {
            pendingInsertion = (NSRange(location: single.range.location, length: (single.text as NSString).length), true)
            return nil
        }
        recordChanges(edits)
        return false
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard isTrackingChanges, !hasMarkedText(), !isApplyingTrackedEdit else {
            isSettingMarkedText = true
            defer { isSettingMarkedText = false }
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            return
        }
        // Composing over a selection: the selection becomes a deletion first.
        var replacing = replacementRange
        let target = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
        if target.length > 0 {
            markDeleted([target], caretAfter: true)
            replacing = NSRange(location: NSNotFound, length: 0)
        }
        isSettingMarkedText = true
        defer { isSettingMarkedText = false }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacing)
    }

    /// Marks or cleans text AppKit just inserted.
    private func finishPendingTrackedInsertion() {
        guard let pending = pendingInsertion else { return }
        pendingInsertion = nil
        guard let storage = textStorage, pending.range.length > 0, NSMaxRange(pending.range) <= storage.length else { return }
        let range = pending.range
        // New text belongs only to comments on both sides of it: typing at
        // either end of a comment's text isn't part of what it's about.
        let inherited = DocumentComment.ids(storage.attribute(.commentID, at: range.location, effectiveRange: nil))
        if !inherited.isEmpty {
            let before = commentIDs(at: range.location - 1), after = commentIDs(at: NSMaxRange(range))
            let kept = inherited.filter { before.contains($0) && after.contains($0) }
            if kept != inherited {
                storage.beginEditing()
                if kept.isEmpty { storage.removeAttribute(.commentID, range: range) }
                else { storage.addAttribute(.commentID, value: kept, range: range) }
                redraw(range)
                storage.endEditing()
                typingAttributes[.commentID] = kept.isEmpty ? nil : kept
            }
        }
        if pending.tracked {
            let stamp = changeStamp(.trackedInsertion, around: range)
            storage.beginEditing()
            storage.removeAttribute(.trackedDeletion, range: range)
            storage.addAttribute(.trackedInsertion, value: stamp, range: range)
            redraw(range)
            storage.endEditing()
        } else if !keepsIncomingMarks, TrackedChanges.contains(storage, in: range) {
            storage.beginEditing()
            for key in TrackedChanges.keys { storage.removeAttribute(key, range: range) }
            redraw(range)
            storage.endEditing()
            typingAttributes = untracked(typingAttributes)
        }
    }

    // MARK: Recording

    /// Deletes or replaces as pending changes, one undo step for the lot.
    private func recordChanges(_ edits: [(range: NSRange, text: String)]) {
        let selection = selectedRange()
        breakUndoCoalescing()
        var caret: Int?
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            var range = edit.range
            if edit.text.isEmpty, edits.count == 1, selection.length == 0 {
                range = skippingDeletedText(range, forward: selection.location == range.location)
            }
            guard let end = record(range, replacement: edit.text) else { continue }
            if edit.text.isEmpty, selection.length == 0, selection.location == edit.range.location {
                caret = end  // Forward Delete moves on past what it marked.
            } else if edit.text.isEmpty {
                caret = range.location  // Backspace and deleting a selection land before it.
            } else {
                caret = end
            }
        }
        breakUndoCoalescing()
        if let caret { setSelectedRange(NSRange(location: caret, length: 0)) }
    }

    /// Backspace or Forward Delete at text already marked deleted moves over
    /// that run and deletes the character beyond it, as in a word processor.
    private func skippingDeletedText(_ range: NSRange, forward: Bool) -> NSRange {
        guard let storage = textStorage, range.length > 0, isAllDeleted(range),
              let run = span(of: .trackedDeletion, at: forward ? range.location : NSMaxRange(range) - 1) else { return range }
        let source = storage.string as NSString
        if forward, NSMaxRange(run) < storage.length {
            return source.rangeOfComposedCharacterSequence(at: NSMaxRange(run))
        }
        if !forward, run.location > 0 {
            return source.rangeOfComposedCharacterSequence(at: run.location - 1)
        }
        return range
    }

    private func isAllDeleted(_ range: NSRange) -> Bool {
        guard let storage = textStorage else { return false }
        var all = true
        storage.enumerateAttribute(.trackedDeletion, in: range) { value, _, stop in
            if value == nil { all = false; stop.pointee = true }
        }
        return all
    }

    /// Replaces `range` with its text marked deleted, then `replacement` marked
    /// inserted. Your own pending insertions are simply removed, and text
    /// already marked deleted keeps its stamp. Returns where the edit ends.
    @discardableResult
    private func record(_ range: NSRange, replacement: String, attributes: [NSAttributedString.Key: Any]? = nil) -> Int? {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length else { return nil }
        let deletion = changeStamp(.trackedDeletion, around: range)
        let rebuilt = NSMutableAttributedString()
        var changed = !replacement.isEmpty
        storage.enumerateAttributes(in: range) { attributes, subrange, _ in
            if TrackedChanges.author(of: attributes[.trackedInsertion]) == trackedAuthorName {
                changed = true
                return
            }
            let piece = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: subrange))
            if attributes[.trackedDeletion] == nil {
                piece.addAttribute(.trackedDeletion, value: deletion, range: NSRange(location: 0, length: piece.length))
                changed = true
            }
            rebuilt.append(piece)
        }
        // Nothing to change: the range was all deleted already.
        guard changed else { return NSMaxRange(range) }
        let kept = rebuilt.length
        if !replacement.isEmpty {
            let base = attributes ?? (range.length > 0 ? storage.attributes(at: range.location, effectiveRange: nil) : typingAttributes)
            var inserted = untracked(base)
            inserted[.trackedInsertion] = changeStamp(.trackedInsertion, around: NSRange(location: range.location + kept, length: 0))
            rebuilt.append(NSAttributedString(string: replacement, attributes: inserted))
        }
        isApplyingTrackedEdit = true
        defer { isApplyingTrackedEdit = false }
        guard super.shouldChangeText(in: range, replacementString: rebuilt.string) else { return nil }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: rebuilt)
        redraw(NSRange(location: range.location, length: rebuilt.length))
        storage.endEditing()
        didChangeText()
        return range.location + rebuilt.length
    }

    /// Marks `ranges` deleted, leaving the caret before them or, for typing
    /// over a selection, after them, where the new text goes.
    private func markDeleted(_ ranges: [NSRange], caretAfter: Bool) {
        breakUndoCoalescing()
        var caret: Int?
        for range in ranges.sorted(by: { $0.location > $1.location }) {
            guard let end = record(range, replacement: "") else { continue }
            caret = caretAfter ? end : range.location
        }
        if let caret { setSelectedRange(NSRange(location: caret, length: 0)) }
    }

    /// A structural edit (tables, block formatting) made as pending changes:
    /// the old text marked deleted, the new text inserted with its formatting.
    private func replaceTracked(_ range: NSRange, with replacement: NSAttributedString) -> Bool {
        guard let storage = textStorage else { return false }
        breakUndoCoalescing()
        var at = range.location
        if range.length > 0 {
            guard let end = record(range, replacement: "") else { return false }
            at = end
        }
        if replacement.length > 0 {
            let target = NSRange(location: at, length: 0)
            isApplyingTrackedEdit = true
            defer { isApplyingTrackedEdit = false }
            guard super.shouldChangeText(in: target, replacementString: replacement.string) else { return false }
            let inserted = NSMutableAttributedString(attributedString: replacement)
            let all = NSRange(location: 0, length: inserted.length)
            inserted.removeAttribute(.trackedDeletion, range: all)
            inserted.addAttribute(.trackedInsertion, value: changeStamp(.trackedInsertion, around: target), range: all)
            storage.beginEditing()
            storage.replaceCharacters(in: target, with: inserted)
            redraw(NSRange(location: at, length: inserted.length))
            storage.endEditing()
            didChangeText()
        }
        breakUndoCoalescing()
        return true
    }

    // MARK: Review

    /// The contiguous run carrying `key` around `index`, whatever its stamps.
    private func span(of key: NSAttributedString.Key, at index: Int) -> NSRange? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        var effective = NSRange()
        guard storage.attribute(key, at: index, effectiveRange: &effective) != nil else { return nil }
        var lower = effective.location, upper = NSMaxRange(effective)
        while lower > 0, storage.attribute(key, at: lower - 1, effectiveRange: &effective) != nil { lower = effective.location }
        while upper < storage.length, storage.attribute(key, at: upper, effectiveRange: &effective) != nil { upper = NSMaxRange(effective) }
        return NSRange(location: lower, length: upper - lower)
    }

    /// The change a review command acts on: the selection when it holds any,
    /// else the whole change at the caret, or the one just before it.
    func trackedChangeRange(at selection: NSRange) -> NSRange? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        if selection.length > 0 {
            return TrackedChanges.contains(storage, in: selection) ? selection : nil
        }
        for index in [selection.location, selection.location - 1] {
            for key in [NSAttributedString.Key.trackedDeletion, .trackedInsertion] {
                if let range = span(of: key, at: index) { return range }
            }
        }
        return nil
    }

    var selectionInTrackedChange: Bool { trackedChangeRange(at: selectedRange()) != nil }

    var hasTrackedChanges: Bool { textStorage.map { TrackedChanges.contains($0) } ?? false }

    func acceptChangeAtSelection() {
        guard let range = trackedChangeRange(at: selectedRange()) else { return }
        resolveTrackedChanges(in: range, accept: true, name: String(localized: "Accept Change", comment: "Undo action name."))
    }

    func rejectChangeAtSelection() {
        guard let range = trackedChangeRange(at: selectedRange()) else { return }
        resolveTrackedChanges(in: range, accept: false, name: String(localized: "Reject Change", comment: "Undo action name."))
    }

    /// Accepts every change in `range`, or the whole document.
    func acceptTrackedChanges(in range: NSRange? = nil) {
        resolveTrackedChanges(in: range, accept: true, name: String(localized: "Accept All Changes", comment: "Undo action name."))
    }

    /// Rejects every change in `range`, or the whole document.
    func rejectTrackedChanges(in range: NSRange? = nil) {
        resolveTrackedChanges(in: range, accept: false, name: String(localized: "Reject All Changes", comment: "Undo action name."))
    }

    /// Accepting removes deleted text and keeps inserted text; rejecting does
    /// the reverse. Text that stays is restyled as ordinary text, keeping its
    /// own formatting and color. One undo step.
    private func resolveTrackedChanges(in target: NSRange?, accept: Bool, name: String) {
        guard let storage = textStorage else { return }
        let scope = target ?? NSRange(location: 0, length: storage.length)
        guard scope.length > 0, NSMaxRange(scope) <= storage.length else { return }
        let removedKey: NSAttributedString.Key = accept ? .trackedDeletion : .trackedInsertion
        let clearedKey: NSAttributedString.Key = accept ? .trackedInsertion : .trackedDeletion
        var removed: [NSRange] = [], cleared: [NSRange] = []
        func add(_ range: NSRange, to list: inout [NSRange]) {
            if let last = list.last, NSMaxRange(last) == range.location {
                list[list.count - 1].length += range.length
            } else {
                list.append(range)
            }
        }
        storage.enumerateAttributes(in: scope) { attributes, range, _ in
            if attributes[removedKey] != nil { add(range, to: &removed) }
            else if attributes[clearedKey] != nil { add(range, to: &cleared) }
        }
        guard !removed.isEmpty || !cleared.isEmpty else { return }

        isApplyingTrackedEdit = true
        defer { isApplyingTrackedEdit = false }
        breakUndoCoalescing()
        undoManager?.beginUndoGrouping()
        // Marks first: clearing them doesn't move any text.
        for range in cleared where super.shouldChangeText(in: range, replacementString: nil) {
            storage.beginEditing()
            storage.removeAttribute(clearedKey, range: range)
            redraw(range)
            storage.endEditing()
            didChangeText()
        }
        for range in removed.reversed() where super.shouldChangeText(in: range, replacementString: "") {
            storage.deleteCharacters(in: range)
            didChangeText()
        }
        undoManager?.setActionName(name)
        undoManager?.endUndoGrouping()
        breakUndoCoalescing()
        typingAttributes = untracked(typingAttributes)
        setSelectedRange(NSRange(location: min(scope.location, storage.length), length: 0))
    }

    /// Copied text for other apps reads as accepted, without comments, in ordinary decorations.
    private func acceptedForExport(_ text: NSAttributedString) -> NSAttributedString {
        guard TrackedChanges.contains(text) || !DocumentComment.anchors(in: text).isEmpty else { return text }
        let accepted = NSMutableAttributedString(attributedString: TrackedChanges.accepted(text))
        let all = NSRange(location: 0, length: accepted.length)
        accepted.removeAttribute(.commentID, range: all)
        document.style.restyle(accepted, in: all)
        document.style.recolor(accepted, in: all)
        return accepted
    }
}

extension NSTextView {
    /// The app's appearance, for popovers shown from the page: anchored to the
    /// text view they'd otherwise take on the page's own Paper appearance.
    var interfaceAppearance: NSAppearance {
        superview?.effectiveAppearance ?? NSApp.effectiveAppearance
    }
}
