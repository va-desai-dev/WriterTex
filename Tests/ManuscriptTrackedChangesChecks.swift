import AppKit
import SwiftUI
@testable import WriterTex

/// Track Changes in the Formatted editor: what each kind of edit records,
/// Undo, review commands, styling, saving, copying and export.
@main struct ManuscriptTrackedChangesChecks {
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApp.run()
    }

    @MainActor static func run() async throws {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL"): \(label)")
            if !condition { failures += 1 }
        }
        let model = FileBrowserModel(), session = EditorSession()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 550), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WorkspacePane(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(250))
        let view = session.findTextView as! MarkdownRichTextView
        window.makeFirstResponder(view)
        let storage = view.textStorage!
        let none = NSRange(location: NSNotFound, length: 0)

        func reset(_ string: String, tracking: Bool = true) {
            view.isTrackingChanges = false
            storage.setAttributedString(NSAttributedString(string: string, attributes: view.document.style.bodyAttributes))
            view.typingAttributes = view.document.style.bodyAttributes
            view.setSelectedRange(NSRange(location: string.utf16.count, length: 0))
            view.undoManager?.removeAllActions()
            view.isTrackingChanges = tracking
        }
        func type(_ string: String) {
            for char in string { view.insertText(String(char), replacementRange: none) }
        }
        func has(_ key: NSAttributedString.Key, _ range: NSRange) -> Bool {
            var all = range.length > 0
            storage.enumerateAttribute(key, in: range) { value, _, _ in if value == nil { all = false } }
            return all
        }
        func hasNone(_ key: NSAttributedString.Key) -> Bool {
            !TrackedChanges.contains(storage) || {
                var found = false
                storage.enumerateAttribute(key, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                    if value != nil { found = true }
                }
                return !found
            }()
        }
        var accepted: String { TrackedChanges.acceptedString(storage) }

        // Typing is one insertion, drawn as one.
        reset("Hello ")
        type("world")
        check(storage.string == "Hello world", "typing inserts the text")
        check(has(.trackedInsertion, NSRange(location: 6, length: 5)), "typed text is marked inserted")
        check(storage.attribute(.underlineStyle, at: 8, effectiveRange: nil) != nil, "inserted text is underlined")
        check(!has(.trackedInsertion, NSRange(location: 0, length: 6)), "untouched text isn't marked")
        check(view.trackedChangeRange(at: view.selectedRange()) == NSRange(location: 6, length: 5),
              "the caret just after typing finds the whole insertion")

        // Deleting your own insertion removes it; deleting original text marks it.
        view.deleteBackward(nil)
        check(storage.string == "Hello worl", "Backspace removes your own pending insertion")
        reset("Hello")
        view.deleteBackward(nil)
        check(storage.string == "Hello" && has(.trackedDeletion, NSRange(location: 4, length: 1)), "Backspace marks original text deleted")
        check(view.selectedRange().location == 4, "Backspace leaves the caret before the deletion")
        check(storage.attribute(.strikethroughStyle, at: 4, effectiveRange: nil) != nil, "deleted text is struck through")
        view.deleteBackward(nil)
        check(has(.trackedDeletion, NSRange(location: 3, length: 2)) && view.selectedRange().location == 3, "repeated Backspace walks backward")
        view.setSelectedRange(NSRange(location: 5, length: 0))
        view.deleteBackward(nil)
        check(has(.trackedDeletion, NSRange(location: 2, length: 3)) && view.selectedRange().location == 2,
              "Backspace after deleted text skips it and deletes the next character")

        // Forward Delete moves on instead of re-marking one character forever.
        reset("abc")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.deleteForward(nil)
        view.deleteForward(nil)
        check(has(.trackedDeletion, NSRange(location: 0, length: 2)) && view.selectedRange().location == 2, "Forward Delete advances")

        // Emoji are deleted whole.
        reset("ok 👍")
        view.deleteBackward(nil)
        check(has(.trackedDeletion, NSRange(location: 3, length: 2)) && view.selectedRange().location == 3, "Backspace marks a whole emoji")
        reset("x")
        type("👍")
        check(view.selectedRange().location == 3, "the caret lands after an inserted emoji")

        // New text never inherits a deletion from its neighbor.
        reset("Hello")
        view.deleteBackward(nil)
        type("p")
        check(storage.string == "Hellpo" || storage.string == "Hellop", "typing after a deletion inserts")
        let typed = (storage.string as NSString).range(of: "p")
        check(storage.attribute(.trackedDeletion, at: typed.location, effectiveRange: nil) == nil
              && storage.attribute(.trackedInsertion, at: typed.location, effectiveRange: nil) != nil,
              "text typed beside a deletion is only an insertion")

        // Typing over a selection: old text deleted, new text after it.
        reset("The cat sat")
        view.setSelectedRange(NSRange(location: 4, length: 3))
        type("dog")
        check(storage.string == "The catdog sat", "typing over a selection keeps the old text")
        check(has(.trackedDeletion, NSRange(location: 4, length: 3)) && has(.trackedInsertion, NSRange(location: 7, length: 3)),
              "the selection is deleted and the typing inserted")
        check(view.selectedRange() == NSRange(location: 10, length: 0), "the caret follows the new text")
        check(accepted == "The dog sat", "the accepted text reads as edited")

        // Undo restores exactly.
        while view.undoManager?.canUndo == true { view.undoManager?.undo() }
        check(storage.string == "The cat sat" && !TrackedChanges.contains(storage), "Undo restores the original text, unmarked")

        // Cut and Replace All are tracked too.
        reset("one two three")
        view.setSelectedRange(NSRange(location: 4, length: 4))
        view.cut(nil)
        check(storage.string == "one two three" && has(.trackedDeletion, NSRange(location: 4, length: 4)), "Cut marks the text deleted")
        reset("a b a")
        let ranges = [NSRange(location: 0, length: 1), NSRange(location: 4, length: 1)]
        let changed = view.shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: ["z", "z"])
        check(!changed && TrackedChanges.acceptedString(storage) == "z b z", "Replace All replaces as tracked changes")

        // Accept and reject, with Undo, keeping the author's own formatting.
        reset("Keep red text")
        let red = "#FF0000FF"
        view.isTrackingChanges = false
        storage.addAttribute(.manuscriptColor, value: red, range: NSRange(location: 5, length: 3))
        view.document.style.recolor(storage, in: NSRange(location: 0, length: storage.length))
        view.isTrackingChanges = true
        view.setSelectedRange(NSRange(location: 5, length: 3))
        type("blue")
        // Close the typing's undo group, as the next real event would.
        if let undo = view.undoManager, undo.groupingLevel == 1 { undo.endUndoGrouping(); undo.beginUndoGrouping() }
        view.acceptTrackedChanges()
        check(storage.string == "Keep blue text" && !TrackedChanges.contains(storage), "Accept All applies every change")
        check(storage.attribute(.underlineStyle, at: 6, effectiveRange: nil) == nil, "accepted text loses the insertion underline")
        view.undoManager?.undo()
        check(TrackedChanges.acceptedString(storage) == "Keep blue text" && TrackedChanges.contains(storage), "Undo brings the changes back")
        view.rejectTrackedChanges()
        check(storage.string == "Keep red text" && !TrackedChanges.contains(storage), "Reject All restores the original")
        check(storage.attribute(.manuscriptColor, at: 6, effectiveRange: nil) as? String == red
              && (storage.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor)?.sRGBColorCode == red,
              "a rejected deletion keeps the author's color")

        // Accept at the caret takes the whole change, even across stamps.
        reset("Start")
        type("ab")
        storage.addAttribute(.trackedInsertion, value: TrackedChanges.stamp(author: view.trackedAuthorName, date: .distantPast), range: NSRange(location: 5, length: 1))
        view.setSelectedRange(NSRange(location: 7, length: 0))
        view.acceptChangeAtSelection()
        check(storage.string == "Startab" && !TrackedChanges.contains(storage), "Accept Change takes the whole contiguous change")

        // Someone else's insertion is marked deleted, not erased.
        reset("Base")
        storage.insert(NSAttributedString(string: "X", attributes: view.document.style.bodyAttributes.merging([.trackedInsertion: "Other Reviewer|2026-01-01T00:00:00Z"]) { $1 }), at: 4)
        view.setSelectedRange(NSRange(location: 5, length: 0))
        view.deleteBackward(nil)
        check(storage.string == "BaseX" && has(.trackedDeletion, NSRange(location: 4, length: 1)), "another author's insertion is kept as a deletion")

        // Tracking off: typing beside pending changes is plain text.
        reset("Hi")
        type("!")
        view.isTrackingChanges = false
        type("?")
        check(storage.attribute(.trackedInsertion, at: 3, effectiveRange: nil) == nil, "with tracking off, new text isn't an insertion")
        reset("Hi")
        view.deleteBackward(nil)
        view.isTrackingChanges = false
        view.setSelectedRange(NSRange(location: 2, length: 0))
        type("x")
        check(storage.attribute(.trackedDeletion, at: 2, effectiveRange: nil) == nil, "with tracking off, new text isn't deleted")

        // Restyling (Undo, theme changes) keeps the change marks drawn.
        reset("Draw me")
        view.deleteBackward(nil)
        type("Q")
        let all = NSRange(location: 0, length: storage.length)
        view.document.style.restyle(storage, in: all)
        view.document.style.recolor(storage, in: all)
        // "Draw mQe": Q typed before the deleted e.
        check(storage.string == "Draw mQe", "typing lands before the deletion the caret sits at")
        check(storage.attribute(.strikethroughStyle, at: 7, effectiveRange: nil) != nil
              && (storage.attribute(.foregroundColor, at: 7, effectiveRange: nil) as? NSColor) == MarkdownStyleSheet.trackedDeletionColor,
              "a deletion stays struck and red after restyling")
        check(storage.attribute(.underlineStyle, at: 6, effectiveRange: nil) != nil, "an insertion stays underlined after restyling")

        // Input methods: composed text commits as one insertion.
        reset("Caf")
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        view.insertText("é", replacementRange: none)
        check(storage.string == "Café" && !view.hasMarkedText(), "composed input commits")
        check(has(.trackedInsertion, NSRange(location: 3, length: 1)) && hasNone(.trackedDeletion), "composed input is an insertion only")

        // Saving, copying, counting and export.
        reset("Old text")
        view.setSelectedRange(NSRange(location: 0, length: 3))
        type("New")
        let saved = try ManuscriptDocument.encode(storage)
        let reopened = try ManuscriptDocument.decode(saved, using: view.document)
        check(TrackedChanges.contains(reopened) && TrackedChanges.acceptedString(reopened) == "New text", "changes survive saving")
        check(reopened.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) != nil, "reopened deletions are drawn")
        let linked = try ManuscriptDocument.linking(saved, to: nil, page: PageColors(), styles: DocumentStyles(), tracksChanges: true)
        check(ManuscriptDocument.tracksChanges(in: linked) && !ManuscriptDocument.tracksChanges(in: saved), "the tracking setting is saved")
        view.setSelectedRange(NSRange(location: 0, length: storage.length))
        NSPasteboard.general.clearContents()
        _ = view.writeSelection(to: .general, type: .string)
        check(NSPasteboard.general.string(forType: .string) == "New text", "plain copies read as accepted")
        let style = MarkdownStyleSheet.export(ManuscriptExportSettings().style)
        let printed = ManuscriptPDF.manuscriptText(storage, baseURL: nil, style: style, settings: ManuscriptExportSettings(), citations: nil).text
        check(printed.string == "New text", "PDF export prints the accepted text")
        let word = ManuscriptDOCX.render(storage, baseURL: nil, title: "Changes", settings: ManuscriptExportSettings(), citations: nil).data
        let xml = String(decoding: word, as: UTF8.self)
        check(xml.contains("<w:del w:id=") && xml.contains("<w:delText xml:space=\"preserve\">Old</w:delText>")
              && xml.contains("<w:ins w:id="), "Word export writes revisions")

        print(failures == 0 ? "All tracked change checks passed." : "\(failures) tracked change check(s) failed.")
        if failures > 0 { exit(1) }
    }
}
