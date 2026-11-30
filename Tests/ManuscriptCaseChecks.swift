import AppKit
@testable import WriterTex

@main struct ManuscriptCaseChecks {
    @MainActor final class Delegate: NSObject, NSTextViewDelegate {
        let history = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { history }
    }
    @MainActor static func main() throws {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        let view = MarkdownRichTextView(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        let delegate = Delegate()
        view.delegate = delegate
        view.allowsUndo = true
        view.document = MarkdownRichText(baseURL: nil, style: .editor(.screen))
        view.textStorage!.setAttributedString(manuscript("# mixed Straße heading\n# other heading\nBody Mixed words.\n`keepCode()`"))
        func select(_ word: String) { view.setSelectedRange((view.string as NSString).range(of: word)) }
        select("Straße")
        delegate.history.beginUndoGrouping()
        view.setCapitalization(.upper)
        delegate.history.endUndoGrouping()
        precondition(view.string.contains("mixed STRASSE heading"))
        precondition(view.selectedRange().length == 7 && view.selectedCapitalization == .upper)
        delegate.history.undo()
        precondition(view.string.contains("mixed Straße heading"), "Undo restores original case and Unicode length")
        delegate.history.redo()
        precondition(view.string.contains("mixed STRASSE heading"))
        view.setCapitalization(.asTyped)
        precondition(view.string.contains("STRASSE"), "As Written keeps the current letters")
        select("mixed")
        view.setCapitalization(.upper)
        view.updateStyleFromSelection()
        precondition(view.string.contains("OTHER HEADING") && view.string.contains("Body Mixed words."),
                     "Promotion applies to the whole heading level, not the body")
        select("OTHER")
        precondition(view.selectedCapitalization == .upper)
        view.setCapitalization(.asTyped)
        precondition(view.styleSelection.isModified, "As Written can override an uppercase level")
        select("Body Mixed words.")
        view.setCapitalization(.lower)
        precondition(view.string.contains("body mixed words."))
        view.setCapitalization(.title)
        precondition(view.string.contains("Body Mixed Words."))
        select("keepCode()")
        view.setCapitalization(.upper)
        precondition(view.string.contains("keepCode()"), "Inline code is not rewritten")

        select("Body")
        view.setCapitalization(.upper)
        let encoded = try ManuscriptDocument.encode(view.textStorage!)
        let reopened = try ManuscriptDocument.decode(encoded, using: view.document)
        precondition(reopened.string == view.string)
        let body = (reopened.string as NSString).range(of: "BODY")
        precondition(reopened.attribute(.manuscriptCapitalization, at: body.location, effectiveRange: nil) as? String == "upper")
        var export = ManuscriptManual.apa.settings.style
        export.body.capitalization = .asTyped
        let output = NSMutableAttributedString(attributedString: reopened)
        ManuscriptPDF.capitalize(output, export)
        precondition(output.string.contains("BODY Mixed Words."), "As Written export preserves editor capitalization")
        print("PASS: local case, Unicode selection, Undo/Redo, style promotion, As Written, code protection and persistence/export")

        view.document.style = .editor(.screen)
        view.textStorage!.setAttributedString(manuscript("a splitWORD here"))
        select("WORD")
        view.setInlineStyle(.strong, enabled: true)
        view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count))
        view.setCapitalization(.title)
        precondition(view.string == "A Splitword Here", "Title case uses word boundaries across formatting runs")
        select("word")
        precondition(view.selectedInlineStyle.contains(.strong), "Case conversion retains inline formatting")
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.setCapitalization(.title)
        for character in " another WORD" { view.insertText(String(character), replacementRange: view.selectedRange()) }
        precondition(view.string.hasSuffix(" Another Word"), "Typing follows the active case rule")
        view.setCapitalization(.asTyped)
        view.insertText(" mIxEd", replacementRange: view.selectedRange())
        precondition(view.string.hasSuffix(" mIxEd"), "As Written stops case conversion for subsequent typing")
        let promoted = MarkdownRichTextView(frame: view.frame)
        let promotionDelegate = Delegate()
        promotionDelegate.history.groupsByEvent = false
        promoted.delegate = promotionDelegate
        promoted.allowsUndo = true
        promoted.document = MarkdownRichText(baseURL: nil, style: .editor(.screen))
        promoted.textStorage!.setAttributedString(manuscript("# first heading\n# Straße heading"))
        promoted.setSelectedRange(NSRange(location: 0, length: 5))
        promotionDelegate.history.beginUndoGrouping()
        promoted.setCapitalization(.upper)
        promotionDelegate.history.endUndoGrouping()
        promotionDelegate.history.removeAllActions()
        let model = FileBrowserModel()
        promoted.onStylesChange = { model.setStyles($0, undoManager: promotionDelegate.history, coalescing: false) }
        let before = promoted.string
        promoted.updateStyleFromSelection()
        let after = promoted.string
        precondition(after.contains("STRASSE HEADING"))
        let saved = try ManuscriptDocument.linking(ManuscriptDocument.encode(promoted.textStorage!), to: nil,
                                                  page: PageColors(), styles: promoted.document.style.styles)
        precondition(ManuscriptDocument.styles(in: saved)?[.heading1].capitalization == .upper)
        promotionDelegate.history.undo()
        promoted.updateStyles(model.styles)
        precondition(promoted.string == before, "Promotion Undo restores text even when Unicode lengths changed")
        promotionDelegate.history.redo()
        promoted.updateStyles(model.styles)
        precondition(promoted.string == after, "Promotion Redo restores all text and its rule")
        print("PASS: whole-level case promotion persists and undoes/redoes Unicode length changes")
        print("PASS: title case across formatting runs, inherited typing and stopping the rule")
    }
}
