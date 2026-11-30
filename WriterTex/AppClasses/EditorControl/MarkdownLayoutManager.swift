import AppKit

/// Inline fills follow glyphs across wrapped lines rather than filling the
/// unused line-fragment width. Native selection and block drawing stay intact.
final class MarkdownLayoutManager: NSLayoutManager {
    private var backgroundDrawing: (range: NSRange, origin: NSPoint)?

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
