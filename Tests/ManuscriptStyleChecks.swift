import AppKit
@testable import WriterTex

@main struct ManuscriptStyleChecks {
    @MainActor final class TransactionObserver: NSObject, NSTextViewDelegate, @preconcurrency NSTextStorageDelegate {
        let history = UndoManager()
        var edits = 0
        func undoManager(for view: NSTextView) -> UndoManager? { history }
        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) { edits += 1 }
    }

    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        let sheet = MarkdownStyleSheet.editor(.screen)
        let view = MarkdownRichTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view.document = MarkdownRichText(baseURL: nil, style: sheet)
        view.textStorage!.setAttributedString(manuscript("# First heading\n# Second heading\nBody words here."))
        func select(_ needle: String) {
            view.setSelectedRange((view.string as NSString).range(of: needle))
        }
        select("First")
        precondition(view.selectedInlineStyle.contains(.strong), "Inherited bold is checked")
        view.setInlineStyle(.strong, enabled: false)
        precondition(!view.selectedInlineStyle.contains(.strong), "A heading word can turn bold off")
        precondition(view.styleSelection.isModified, "Negative overrides mark the style modified")
        select("heading")
        precondition(view.selectedInlineStyle.contains(.strong), "Unselected words keep inherited bold")
        select("First")
        let reopened = try ManuscriptDocument.decode(ManuscriptDocument.encode(view.textStorage!), using: view.document)
        let font = reopened.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        precondition(!NSFontManager.shared.traits(of: font).contains(.boldFontMask), "Negative overrides survive save/reopen")
        view.updateStyleFromSelection()
        precondition(view.document.style.styles[.heading1].bold == false, "Update Style adopts the selection's disabled bold")
        precondition(!view.styleSelection.isModified, "Promoted formatting follows the style")
        select("Second")
        precondition(!view.selectedInlineStyle.contains(.strong), "The other heading follows the updated level")
        select("Body")
        view.setInlineStyle(.emphasis, enabled: true)
        precondition(view.styleSelection.isModified, "Inline italic offers Update Style")
        select("Body words")
        precondition(!view.canUpdateStyleFromSelection, "Mixed traits cannot silently redefine a level")
        select("words")
        precondition(!view.styleSelection.isModified, "Nearby formatting does not mark selected plain text modified")
        view.setInlineStyle(.strong, enabled: true)
        select("Body")
        view.revertToStyle()
        precondition(!view.selectedInlineStyle.contains(.emphasis), "Revert clears selected traits")
        select("words")
        precondition(view.selectedInlineStyle.contains(.strong), "Revert leaves other words untouched")
        view.updateStyleFromSelection()
        select("here")
        precondition(view.selectedInlineStyle.contains(.strong), "Promoted bold applies across the body style")
        select("First")
        precondition(view.selectedFontSize == 26, "Legacy headings retain their preset size")
        view.setFontSize(32.5)
        precondition(view.selectedFontSize == 32.5 && view.styleSelection.isModified)
        let sized = try ManuscriptDocument.decode(ManuscriptDocument.encode(view.textStorage!), using: view.document)
        precondition((sized.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 32.5,
                     "Fractional size survives save and reopen")
        select("First heading")
        precondition(view.selectedFontSize == nil && !view.canUpdateStyleFromSelection,
                     "Mixed sizes are shown as mixed and cannot redefine the level")
        select("First")
        view.updateStyleFromSelection()
        select("Second")
        precondition(view.selectedFontSize == 32.5, "Promoted size updates other headings")
        let saved = try ManuscriptDocument.linking(ManuscriptDocument.encode(view.textStorage!), to: nil,
                                                   page: PageColors(), styles: view.document.style.styles)
        precondition(ManuscriptDocument.styles(in: saved)?[.heading1].fontSize == 32.5,
                     "Level sizes are persisted in document styles")
        view.setFontSize(18)
        view.revertToStyle()
        precondition(view.selectedFontSize == 32.5, "Revert restores the level size")
        view.setFontSize(.nan)
        view.setFontSize(0)
        precondition(view.selectedFontSize == 32.5, "Invalid sizes are ignored")
        select("Body")
        precondition(view.selectedFontSize == 14, "Other levels keep their preset")
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.setFontSize(21)
        view.insertText("Sized", replacementRange: view.selectedRange())
        select("Sized")
        precondition(view.selectedFontSize == 21, "Caret size applies to newly typed text")
        let exported = MarkdownStyleSheet.export(ManuscriptManual.apa.settings.style)
        let attributes = view.textStorage!.attributes(at: view.selectedRange().location, effectiveRange: nil)
        precondition(exported.font(for: attributes).pointSize == 12, "Manual exports keep prescribed sizes")
        var custom = ManuscriptManual.apa.settings.style
        custom.keepsEditorFonts = true
        precondition(MarkdownStyleSheet.export(custom).font(for: attributes).pointSize == 21,
                     "Keep Editor Fonts honors local size")
        // Setting an already inherited size must not pin those glyphs forever.
        view.textStorage!.setAttributedString(manuscript("alpha beta gamma"))
        view.document.style = sheet
        select("beta")
        view.setFontSize(14)
        select("alpha")
        view.setFontSize(30)
        view.updateStyleFromSelection()
        select("beta")
        precondition(view.selectedFontSize == 30, "Redundant old size must follow a promoted style")
        // Cover explicit redundant sizes already persisted by older editors,
        // plus a genuinely different local size that must stay local.
        view.document.style = sheet
        view.textStorage!.setAttributedString(manuscript("alpha beta gamma"))
        view.textStorage!.addAttribute(.manuscriptFontSize, value: CGFloat(14), range: (view.string as NSString).range(of: "beta"))
        select("gamma")
        view.setFontSize(19)
        select("alpha")
        view.setFontSize(30)
        let observer = TransactionObserver()
        observer.history.groupsByEvent = false
        view.delegate = observer
        view.textStorage!.delegate = observer
        view.allowsUndo = true
        let model = FileBrowserModel()
        view.onStylesChange = { model.setStyles($0, undoManager: observer.history, coalescing: false) }
        observer.edits = 0
        view.updateStyleFromSelection()
        precondition(observer.edits == 1, "Style promotion publishes one TextKit edit")
        select("beta")
        precondition(view.selectedFontSize == 30, "Persisted redundant sizes follow the level")
        select("gamma")
        precondition(view.selectedFontSize == 19, "Intentional local sizes survive promotion")
        observer.history.undo()
        view.updateStyles(model.styles)
        select("beta")
        precondition(view.selectedFontSize == 14, "One Undo restores the old level and text")
        select("alpha")
        precondition(view.selectedFontSize == 30 && view.styleSelection.isModified, "Undo restores the source override")
        observer.history.redo()
        view.updateStyles(model.styles)
        select("beta")
        precondition(view.selectedFontSize == 30, "One Redo restores the full style update")
        // Scrubbing the size field previews each step, then records one undo step.
        view.textStorage!.setAttributedString(manuscript("scrub these words"))
        select("scrub")
        observer.history.beginUndoGrouping()
        view.setFontSize(30)
        observer.history.endUndoGrouping()
        observer.history.removeAllActions()
        select("these")
        let unscrubbed = view.selectedFontSize
        precondition(view.beginLiveFontSize() == unscrubbed)
        view.previewFontSize(20)
        view.previewFontSize(24)
        precondition(view.selectedFontSize == 24 && !observer.history.canUndo, "Scrub steps add no undo")
        observer.history.beginUndoGrouping()
        view.endLiveFontSize(commit: 24)
        observer.history.endUndoGrouping()
        precondition(view.selectedFontSize == 24 && observer.history.canUndo)
        observer.history.undo()
        select("these")
        precondition(view.selectedFontSize == unscrubbed && !observer.history.canUndo, "One Undo reverts a whole scrub")
        select("scrub these")
        precondition(view.selectedFontSize == nil && view.beginLiveFontSize() == 30, "A mixed scrub starts at its first run")
        view.previewFontSize(40)
        view.endLiveFontSize(commit: nil)
        select("scrub")
        precondition(view.selectedFontSize == 30, "A cancelled scrub restores mixed sizes")
        select("these")
        precondition(view.selectedFontSize == unscrubbed && !observer.history.canUndo, "A cancelled scrub leaves no undo")
        print("PASS: scrubbed sizes preview without undo, commit as one step, and cancel cleanly")
        print("PASS: redundant size cleanup, preserved local sizes, one TextKit transaction, and grouped undo/redo")
        print("PASS: size defaults, local edits, mixed selection, promotion, persistence, revert, typing, and export")
        print("PASS: selection traits, style promotion, mixed selections, scoped revert, and persistence")
    }
}
