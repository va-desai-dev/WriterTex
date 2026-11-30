import AppKit
@testable import WriterTex

@main struct ManuscriptInlineBackgroundChecks {
    @MainActor static func main() throws {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        for inline in [MarkdownInlineStyle.highlight, .code] {
            var palette = ManuscriptPalette.screen
            palette.highlightColor = .yellow
            var sheet = MarkdownStyleSheet.editor(palette)
            sheet.codeBackground = .yellow
            var attributes = sheet.bodyAttributes
            inline.store(in: &attributes)
            sheet.apply(to: &attributes)
            let text = NSMutableAttributedString(string: "Prefix before ", attributes: sheet.bodyAttributes)
            let start = text.length
            text.append(NSAttributedString(string: String(repeating: "wrapped words and glyphs ", count: 12), attributes: attributes))
            let highlighted = NSRange(location: start, length: text.length - start)
            text.append(NSAttributedString(string: " unstyled suffix", attributes: sheet.bodyAttributes))
            let storage = NSTextStorage(attributedString: text)
            let layout = MarkdownLayoutManager()
            storage.addLayoutManager(layout)
            var page = 0
            while true {
                let container = NSTextContainer(size: NSSize(width: 240, height: 100))
                container.lineFragmentPadding = 0
                layout.addTextContainer(container)
                let glyphs = layout.glyphRange(for: container)
                precondition(glyphs.length > 0)
                let filled = NSIntersectionRange(glyphs, layout.glyphRange(forCharacterRange: highlighted, actualCharacterRange: nil))
                var rectangles: [NSRect] = []
                if filled.length > 0 {
                    layout.enumerateLineFragments(forGlyphRange: filled) { _, used, _, line, _ in
                        layout.enumerateEnclosingRects(forGlyphRange: NSIntersectionRange(filled, line),
                            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                            rectangles.append(rect.intersection(used).offsetBy(dx: 20, dy: 20))
                        }
                    }
                }
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 280, pixelsHigh: 140,
                                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                              isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
                context.translateBy(x: 0, y: 140)
                context.scaleBy(x: 1, y: -1)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
                NSColor.white.setFill()
                NSRect(x: 0, y: 0, width: 280, height: 140).fill()
                layout.drawBackground(forGlyphRange: glyphs, at: NSPoint(x: 20, y: 20))
                layout.drawGlyphs(forGlyphRange: glyphs, at: NSPoint(x: 20, y: 20))
                NSGraphicsContext.restoreGraphicsState()
                var pixels = 0
                for y in 0..<140 {
                    for x in 0..<280 {
                        let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                        if color.redComponent > 0.8 && color.greenComponent > 0.8 && color.blueComponent < 0.2 {
                            pixels += 1
                            precondition(rectangles.contains { $0.insetBy(dx: -1, dy: -1).contains(NSPoint(x: x, y: y)) },
                                         "Inline fill must not extend past glyph rectangles or into page margins")
                        }
                    }
                }
                precondition(filled.length == 0 || pixels > 0, "Inline fill remains visible wherever styled text reaches a page")
                if page == 0 {
                    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/writertex-inline-\(inline.rawValue).png"))
                }
                page += 1
                if NSMaxRange(glyphs) == layout.numberOfGlyphs { break }
            }
            precondition(page > 1, "Fixture crosses a page boundary")
            precondition(storage.string == text.string && storage.attribute(.backgroundColor, at: start, effectiveRange: nil) as? NSColor == .yellow,
                         "Drawing preserves content and native background attributes")
            print("PASS: \(inline == .code ? "Inline code" : "Highlight") wraps tightly across \(page) pages")
        }
    }
}
