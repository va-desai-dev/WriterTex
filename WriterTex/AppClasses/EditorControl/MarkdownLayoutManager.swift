import AppKit

/// Inline fills follow glyphs across wrapped lines rather than filling the
/// unused line-fragment width. Native selection and block drawing stay intact.
final class MarkdownLayoutManager: NSLayoutManager {
    private var backgroundDrawing: (range: NSRange, origin: NSPoint)?
    /// Blocks an edit reshaped, laid out again before the next draw.
    private var pendingBlocks: NSRange?

    // MARK: Blocks
    //
    // A quote, code block or table frames every paragraph it spans, but an edit
    // only lays out again from the edited paragraph. Its border would keep the
    // old frame, as when Return adds a quoted line or a line leaves a quote,
    // until something else lays out the whole block. So an edit in or beside a
    // block invalidates all of it, and `settleBlocks` lays it out before drawing.

    override func processEditing(for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions,
                                 range newCharRange: NSRange, changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange) {
        super.processEditing(for: textStorage, edited: editMask, range: newCharRange,
                             changeInLength: delta, invalidatedRange: invalidatedCharRange)
        // Earlier pending blocks move with the edit.
        if var pending = pendingBlocks {
            let editStart = newCharRange.location
            if editStart <= pending.location { pending.location = max(0, pending.location + delta) }
            else if editStart < NSMaxRange(pending) { pending.length = max(0, pending.length + delta) }
            pendingBlocks = pending
        }
        guard let blocks = blockRange(around: invalidatedCharRange, in: textStorage,
                                      includingProse: editMask.contains(.editedAttributes)) else { return }
        invalidateLayout(forCharacterRange: blocks, actualCharacterRange: nil)
        let scheduled = pendingBlocks != nil
        pendingBlocks = pendingBlocks.map { NSUnionRange($0, blocks) } ?? blocks
        // The text view settles after its own edits; this covers any other.
        if !scheduled {
            DispatchQueue.main.async { [weak self] in self?.settleBlocks() }
        }
    }

    /// Lays out the blocks the last edits reshaped and redraws them.
    func settleBlocks() {
        guard let range = pendingBlocks, let storage = textStorage else { return }
        pendingBlocks = nil
        let settled = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        guard settled.length > 0 else { return }
        ensureLayout(forCharacterRange: settled)
        invalidateDisplay(forCharacterRange: settled)
    }

    /// The edited paragraphs and their neighbors, grown to every block they
    /// touch; nil when none sits in one. A neighbor counts because a paragraph
    /// leaving a block, or joining one, reshapes the block beside it.
    /// Restyled prose counts too: it may just have left a block.
    private func blockRange(around edited: NSRange, in storage: NSTextStorage, includingProse: Bool) -> NSRange? {
        guard storage.length > 0 else { return nil }
        let string = storage.string as NSString
        let start = min(edited.location, storage.length - 1)
        var range = string.paragraphRange(for: NSRange(location: start, length: min(edited.length, storage.length - start)))
        if range.location > 0 {
            range = NSUnionRange(range, string.paragraphRange(for: NSRange(location: range.location - 1, length: 0)))
        }
        if NSMaxRange(range) < storage.length {
            range = NSUnionRange(range, string.paragraphRange(for: NSRange(location: NSMaxRange(range), length: 0)))
        }
        var result: NSRange? = includingProse ? range : nil
        storage.enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
            for block in (value as? NSParagraphStyle)?.textBlocks ?? [] {
                let span = (block as? NSTextTableBlock).map { storage.range(of: $0.table, at: run.location) }
                    ?? storage.range(of: block, at: run.location)
                guard span.location != NSNotFound else { continue }
                result = result.map { NSUnionRange($0, span) } ?? NSUnionRange(range, span)
            }
        }
        return result
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        let previous = backgroundDrawing
        backgroundDrawing = (glyphsToShow, origin)
        defer { backgroundDrawing = previous }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        guard let drawing = backgroundDrawing, let storage = textStorage,
              charRange.length > 0, NSMaxRange(charRange) <= storage.length,
              let background = storage.attribute(.backgroundColor, at: charRange.location, effectiveRange: nil) as? NSColor,
              background == color,
              !MarkdownInlineStyle(storage.attributes(at: charRange.location, effectiveRange: nil))
                .intersection([.highlight, .code]).isEmpty else {
            super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
            return
        }
        let glyphs = NSIntersectionRange(glyphRange(forCharacterRange: charRange, actualCharacterRange: nil), drawing.range)
        guard glyphs.length > 0 else { return }
        // Native background rectangles extend wrapped runs to the container
        // edge. Limit each one to the used portion of its own line fragment.
        enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            let tight = used.offsetBy(dx: drawing.origin.x, dy: drawing.origin.y)
            for index in 0..<rectCount {
                let clipped = rectArray[index].intersection(tight)
                if !clipped.isEmpty { clipped.fill() }
            }
        }
    }
}
