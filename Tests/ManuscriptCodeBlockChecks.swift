import AppKit
import SwiftUI
@testable import WriterTex

@main struct ManuscriptCodeBlockChecks {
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
    @MainActor static func settle() async { try? await Task.sleep(for: .milliseconds(150)) }
    @MainActor static func run() async {
        let model = FileBrowserModel(), session = EditorSession()
        model.hostDocument(try! ManuscriptDocument.encode(manuscript("# let answer = 42\n\nOutside paragraph")), at: nil)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 950, height: 650), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Fixture(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        await settle()
        let view = session.findTextView as! MarkdownRichTextView
        let storage = view.textStorage!
        func select(_ range: NSRange) {
            view.setSelectedRange(range)
            session.updateFormattingState(from: view)
        }
        func code(_ attributes: [NSAttributedString.Key: Any]) -> MarkdownCodeBlock? {
            (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last as? MarkdownCodeBlock
        }
        select(NSRange(location: 4, length: 6))
        let selection = view.selectedRange(), original = view.string
        session.setCodeBlock(true)
        precondition(view.string == original && view.selectedRange() == selection)
        let attributes = storage.attributes(at: 0, effectiveRange: nil)
        precondition(code(attributes) != nil && attributes[.markdownHeading] == nil)
        let font = attributes[.font] as! NSFont
        precondition(font == NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular), "Code immediately uses system mono")
        precondition((attributes[.paragraphStyle] as! NSParagraphStyle).lineHeightMultiple == 0)
        precondition(session.isCodeBlock && session.selectedStyle == .code && !session.isBlockQuote)
        let outside = (view.string as NSString).range(of: "Outside").location
        precondition(code(storage.attributes(at: outside, effectiveRange: nil)) == nil)
        await settle()
        view.undoManager!.undo()
        await settle()
        precondition(code(storage.attributes(at: 0, effectiveRange: nil)) == nil)
        precondition(storage.attribute(.markdownHeading, at: 0, effectiveRange: nil) as? Int == 1)
        view.undoManager!.redo()
        await settle()
        precondition(code(storage.attributes(at: 0, effectiveRange: nil)) != nil)
        select(NSRange(location: 0, length: 0))
        session.setTextZoom(2)
        precondition(abs((storage.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize - font.pointSize * 2) < 0.01)
        session.setBodyStyle()
        precondition(!session.isCodeBlock && code(storage.attributes(at: 0, effectiveRange: nil)) == nil)
        precondition((storage.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).fontName != font.fontName, "Body restores the prose font")
        select(NSRange(location: 0, length: storage.length))
        session.setCodeBlock(true)
        precondition(code(storage.attributes(at: 0, effectiveRange: nil)) === code(storage.attributes(at: storage.length - 1, effectiveRange: nil)), "Selected paragraphs share one block")
        let document = MarkdownRichText(baseURL: nil, style: .editor(.screen))
        code(storage.attributes(at: 0, effectiveRange: nil))!.language = "swift"
        let reopened = try! ManuscriptDocument.decode(ManuscriptDocument.encode(storage), using: document)
        precondition(code(reopened.attributes(at: 0, effectiveRange: nil))?.language == "swift")
        let settings = ManuscriptExportSettings()
        let exported = ManuscriptPDF.manuscriptText(storage, baseURL: nil, style: .export(settings.style), settings: settings, citations: nil).text
        precondition(code(exported.attributes(at: 0, effectiveRange: nil))?.language == "swift")
        let exportedFont = exported.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        precondition(exportedFont == NSFont.monospacedSystemFont(ofSize: exportedFont.pointSize, weight: .regular))
        select(NSRange(location: storage.length, length: 0))
        view.insertNewline(nil)
        precondition(code(view.typingAttributes) != nil, "Return after code continues the block")
        view.insertText("next()", replacementRange: view.selectedRange())
        precondition(code(storage.attributes(at: storage.length - 1, effectiveRange: nil)) != nil)
        view.insertNewline(nil)
        view.insertNewline(nil)
        precondition(code(view.typingAttributes) == nil, "Return on an empty code line exits to Body")
        view.insertText("Prose", replacementRange: view.selectedRange())
        precondition(code(storage.attributes(at: storage.length - 1, effectiveRange: nil)) == nil)
        for source in ["- list item", "> quote", "| A | B |\n| --- | --- |\n| 1 | 2 |"] {
            let text = manuscript(source)
            precondition(!document.codeSelection(in: text).canApply)
            precondition(document.applyingCode(true, to: text).isEqual(to: text), "Unsupported blocks are left intact")
        }
        window.close()
        print("PASS: immediate mono styling, paragraph selection, heading conversion, Body, undo/redo, zoom, typing, block boundaries, metadata and export")
    }
}
