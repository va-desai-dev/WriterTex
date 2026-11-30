import AppKit
import SwiftUI
@testable import WriterTex

@main struct ManuscriptHighlightChecks {
    struct Fixture: View {
        let model: FileBrowserModel
        let session: EditorSession
        var body: some View {
            RichMarkdownEditor(richData: model.richData, model: model, editorIsFocused: .constant(true),
                               session: session, palette: .paper(model.pageColors), styles: model.styles)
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
    @MainActor static func settle() async { try? await Task.sleep(for: .milliseconds(500)) }
    @MainActor static func run() async {
        let model = FileBrowserModel(), session = EditorSession()
        model.hostDocument(try! ManuscriptDocument.encode(manuscript("Plain and ==marked== text with `code` and a suffix")), at: nil)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 950, height: 650), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Fixture(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        await settle()
        let view = session.findTextView as! MarkdownRichTextView
        let storage = view.textStorage!
        let plain = (view.string as NSString).range(of: "Plain")
        let marked = (view.string as NSString).range(of: "marked")
        let code = (view.string as NSString).range(of: "code")
        let pink = ManuscriptPalette.HighlightSwatch.highlightSwatches[1]
        let blue = ManuscriptPalette.HighlightSwatch.highlightSwatches[3]
        func select(_ range: NSRange) {
            view.setSelectedRange(range)
            session.updateFormattingState(from: view)
        }
        func background(_ range: NSRange) -> String? {
            (storage.attribute(.backgroundColor, at: range.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode
        }
        let codeBackground = background(code)
        let legacyHighlight = background(marked)
        select(plain)
        let undo = view.undoManager!
        undo.removeAllActions()
        session.toggleHighlight(pink)
        precondition(background(plain) == pink.fill.sRGBColorCode, "First click applies the chosen color synchronously")
        precondition(background(marked) == legacyHighlight, "Unselected legacy highlights keep their original color")
        precondition(background(code) == codeBackground, "Highlight palette changes preserve inline code backgrounds")
        precondition(view.selectedRange() == plain && session.selectedInlineStyle.contains(.highlight))
        await settle()
        undo.undo()
        await settle()
        precondition(background(plain) == nil && model.pageColors.highlight == nil, "One undo removes the selection highlight without changing the palette")
        undo.redo()
        await settle()
        precondition(background(plain) == pink.fill.sRGBColorCode)
        session.toggleHighlight(blue)
        precondition(background(plain) == blue.fill.sRGBColorCode, "A different chip changes color without removing highlighting")
        session.toggleHighlight(blue)
        precondition(background(plain) == nil && !session.selectedInlineStyle.contains(.highlight), "Clicking the active chip toggles off")
        session.toggleHighlight(blue)
        precondition(background(plain) == blue.fill.sRGBColorCode, "Clicking it again toggles on")
        select(NSRange(location: 0, length: NSMaxRange(marked)))
        session.toggleHighlight(blue)
        precondition(session.selectedInlineStyle.contains(.highlight), "Clicking the active color fills a mixed selection")
        select(NSRange(location: 0, length: storage.length))
        precondition(!session.selectedInlineStyle.contains(.highlight))
        session.setInlineStyle(.highlight, enabled: false)
        precondition(background(plain) == nil && background(marked) == nil, "Remove clears highlights from a mixed selection")
        select(NSRange(location: storage.length, length: 0))
        session.toggleHighlight(pink)
        precondition((view.typingAttributes[.backgroundColor] as? NSColor)?.sRGBColorCode == pink.fill.sRGBColorCode)
        view.insertText(" appended", replacementRange: view.selectedRange())
        let appended = (view.string as NSString).range(of: "appended")
        precondition(background(appended) == pink.fill.sRGBColorCode, "A chip at the caret applies to newly typed text")
        await settle()
        let saved = try! ManuscriptDocument.linking(model.documentContents(), to: nil, page: model.pageColors, styles: model.styles)
        precondition(ManuscriptDocument.pageColors(in: saved)?.highlight == nil, "Swatches never change the manuscript palette")
        let document = MarkdownRichText(baseURL: nil, style: .editor(.paper(model.pageColors)))
        let reopened = try! ManuscriptDocument.decode(saved, using: document)
        precondition(MarkdownInlineStyle(reopened.attributes(at: appended.location, effectiveRange: nil)).contains(.highlight))
        precondition((reopened.attribute(.backgroundColor, at: appended.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == pink.fill.sRGBColorCode)
        select(plain)
        session.toggleHighlight(blue)
        select(appended)
        precondition(session.selectedHighlightColor == pink.fill.sRGBColorCode)
        precondition(background(plain) == blue.fill.sRGBColorCode)
        select(NSRange(location: 0, length: storage.length))
        precondition(session.selectedHighlightColor == nil, "Mixed colors do not select a swatch")
        var palette = ManuscriptPalette.paper()
        palette.highlightColor = .green
        view.updatePalette(palette)
        precondition(background(plain) == blue.fill.sRGBColorCode && background(appended) == pink.fill.sRGBColorCode,
                     "Palette refreshes retain per-selection colors")
        session.setTextZoom(2)
        precondition(background(plain) == blue.fill.sRGBColorCode && background(appended) == pink.fill.sRGBColorCode)
        let settings = ManuscriptManual.apa.settings
        let exported = ManuscriptPDF.manuscriptText(storage, baseURL: nil, style: .export(settings.style), settings: settings, citations: nil).text
        precondition((exported.attribute(.backgroundColor, at: plain.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == blue.fill.sRGBColorCode)
        precondition((exported.attribute(.backgroundColor, at: appended.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == pink.fill.sRGBColorCode)
        let roundTrip = try! ManuscriptDocument.decode(ManuscriptDocument.encode(storage), using: document)
        precondition((roundTrip.attribute(.backgroundColor, at: plain.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == blue.fill.sRGBColorCode)
        precondition((roundTrip.attribute(.backgroundColor, at: appended.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == pink.fill.sRGBColorCode)
        window.close()
        print("PASS: selection-local colors, legacy preservation, toggle, undo/redo, mixed removal, typing, zoom, export and save/reopen")
    }
}
