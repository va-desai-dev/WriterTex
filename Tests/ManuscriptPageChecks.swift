import AppKit
import SwiftUI
@testable import WriterTex

@main struct ManuscriptPageChecks {
    struct Fixture: View {
        let model: FileBrowserModel
        let session: EditorSession
        var body: some View {
            RichMarkdownEditor(richData: model.richData, model: model,
                               editorIsFocused: .constant(true), session: session, palette: .paper(model.pageColors), styles: model.styles)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            await run()
            exit(0)
        }
        NSApp.run()
    }
    @MainActor static func settle() async { try? await Task.sleep(for: .milliseconds(150)) }
    @MainActor static func run() async {
        let model = FileBrowserModel(), session = EditorSession()
        model.hostDocument(manuscriptData(String(repeating: "A fixed width page keeps its wrapping when saved or resized.\n", count: 70)), at: nil)
        let file = ManuscriptFile(contents: model.richData)
        file.editor = model
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 950, height: 650),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Fixture(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        await settle()
        let view = session.findTextView as! MarkdownRichTextView
        let scroll = view.enclosingScrollView!
        let canvas = scroll.documentView as! PageCanvasView
        window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 12, length: 0))
        view.insertText("edited ", replacementRange: view.selectedRange())
        await settle()
        let selection = view.selectedRange()
        let undoable = view.undoManager!.canUndo
        let count = view.string.utf16.count
        let container = view.textContainer!, layout = view.layoutManager!
        layout.ensureLayout(for: container)
        let height = layout.usedRect(for: container).height
        for width in [950.0, 765.0, 1200.0] {
            window.setContentSize(NSSize(width: width, height: 650))
            await settle()
            precondition(!scroll.allowsMagnification && scroll.magnification == 1.25)
            precondition(scroll.minMagnification == 1.25 && scroll.maxMagnification == 1.25)
            precondition(!scroll.hasHorizontalScroller && scroll.horizontalScrollElasticity == .none)
            precondition(abs(canvas.frame.width - scroll.contentView.bounds.width) < 0.1)
            var proposed = scroll.contentView.bounds
            proposed.origin.x = 100
            let constrained = scroll.contentView.constrainBoundsRect(proposed)
            precondition(abs(constrained.minX) < 0.1, "Horizontal panning is constrained")
            let saved = try! file.snapshot(contentType: .writerTexManuscript)
            precondition(!saved.isEmpty)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            await settle()
            layout.ensureLayout(for: container)
            precondition(view.frame.width == 612 && view.textContainerInset.width == 72)
            precondition(container.containerSize.width == 468, "Save/focus/zoom cannot rewrap the page")
            precondition(abs(layout.usedRect(for: container).height - height) < 0.1, "Line wrapping remains fixed")
            precondition(view.selectedRange() == selection && view.string.utf16.count == count,
                         "Saving preserves selection and text")
            precondition(view.undoManager!.canUndo == undoable, "Saving must not reload and clear Undo")
            precondition(canvas.frame.height >= view.frame.maxY, "Canvas contains the entire continuous page")
            precondition(abs(view.frame.minX - floor((canvas.frame.width - 612) / 2)) < 0.1,
                         "The fixed page centers when the viewport is wider")
        }
        view.setSelectedRange(NSRange(location: count, length: 0))
        view.insertText(String(repeating: "More text on the continuous page.\n", count: 25), replacementRange: view.selectedRange())
        await settle()
        layout.ensureLayout(for: container)
        precondition(layout.usedRect(for: container).height > height)
        precondition(canvas.frame.height >= view.frame.maxY, "Typing grows the scrollable canvas")
        view.scrollRangeToVisible(NSRange(location: view.string.utf16.count - 1, length: 1))
        await settle()
        let glyph = layout.glyphRange(forCharacterRange: NSRange(location: view.string.utf16.count - 2, length: 1), actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyph, in: container)
        rect.origin.x += view.textContainerOrigin.x
        rect.origin.y += view.textContainerOrigin.y
        precondition(view.visibleRect.intersects(rect), "The end of a long page remains reachable")
        let colors = PageColors(page: "#FFF4D6FF")
        model.setPageColors(colors, undoManager: nil)
        await settle()
        precondition(view.wantsLayer && view.drawsBackground && !scroll.drawsBackground,
                     "Only the text view paints paper over the transparent canvas")
        precondition(view.backgroundColor.sRGBColorCode == NSColor.sRGB(colorCode: colors.page!)!.sRGBColorCode,
                     "Page color updates the document rather than the surrounding canvas")
        precondition(view.frame.width == 612 && container.containerSize.width == 468)
        view.scrollRangeToVisible(NSRange(location: 0, length: 1))
        await settle()
        let host = window.contentView!
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/writertex-fixed-page.png"))
        }
        window.close()
        print("PASS: 612pt page, 72pt side margins, locked 1.25x scale, vertical-only scrolling, fixed wrapping through save/focus/resize, continuous growth and scrolling")
    }
}
