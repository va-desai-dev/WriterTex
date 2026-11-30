import AppKit
import SwiftUI
@testable import WriterTex

@main struct UIFormattingExportChecks {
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
    @MainActor static func run() async {
        let sheet = MarkdownStyleSheet.editor(.screen)
        var ink = sheet.bodyAttributes
        ink[.manuscriptFontSize] = CGFloat(27)
        ink[.manuscriptColor] = "#123456FF"
        ink[.manuscriptHighlightColor] = "#FF000080"
        MarkdownInlineStyle([.underline, .highlight]).store(in: &ink)
        sheet.apply(to: &ink)
        let source = NSAttributedString(string: "Formatted run", attributes: ink)
        var settings = ManuscriptManual.apa.settings
        settings.style.keepsEditorFonts = true
        let printed = ManuscriptPDF.manuscriptText(source, baseURL: nil, style: .export(settings.style), settings: settings, citations: nil).text
        precondition((printed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#123456FF")
        let word = String(decoding: ManuscriptDOCX.render(source, baseURL: nil, title: "Formatting", settings: settings, citations: nil).data, as: UTF8.self)
        precondition(word.contains("<w:sz w:val=\"54\"/>"))
        precondition(word.contains("<w:color w:val=\"123456\"/>"))
        precondition(word.contains("<w:u w:val=\"single\"/>"))
        precondition(word.contains("w:fill=\"FF7F7F\""), "Highlight alpha is composited on white, not replaced with yellow")
        settings.style.keepsEditorFonts = false
        let prescribed = String(decoding: ManuscriptDOCX.render(source, baseURL: nil, title: "Formatting", settings: settings, citations: nil).data, as: UTF8.self)
        precondition(!prescribed.contains("<w:sz w:val=\"54\"/>"), "Manual font size wins unless Keep Editor Fonts is on")
        print("PASS: UI-selected color, underline, highlight and optional font size survive export")

        let model = FileBrowserModel(), session = EditorSession()
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 900, height: 550), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WorkspacePane(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(200))
        let view = session.findTextView as! MarkdownRichTextView
        session.insertTable()
        session.alignParagraph(.right)
        let grid = view.document.tableGrid(at: view.selectedRange().location, in: view.textStorage!)!
        precondition(grid.alignments[grid.column] == .right && session.selectedColumnAlignment == .right,
                     "Inspector alignment updates the same table column as the toolbar")
        let before = NSAttributedString(attributedString: view.textStorage!)
        session.alignParagraph(.justified)
        precondition(view.textStorage!.isEqual(to: before), "Unsupported table justification does not create a hidden override")
        precondition(!session.canSetBodyStyle, "Body is unavailable inside a table")
        window.close()
        print("PASS: table alignment routing and Body eligibility")
    }
}
