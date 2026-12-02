import AppKit
import SwiftUI
@testable import WriterTex

/// Comments in the Formatted editor: anchoring, saving and reopening,
/// resolving and deleting with Undo, typing at an anchor, copying, and export.
@main struct ManuscriptCommentChecks {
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
        func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }
        try await settle()
        var view = session.findTextView as! MarkdownRichTextView
        window.makeFirstResponder(view)
        // What the popover edits goes through the session here.
        /// What the workspace's onChange does on the next view update.
        func sync() { model.setComments(session.comments, undoManager: view.undoManager) }
        let none = NSRange(location: NSNotFound, length: 0)
        func type(_ string: String) {
            for char in string { view.insertText(String(char), replacementRange: none) }
        }
        /// Undo as a separate event would: close the run loop's group, undo it, and reopen one.
        func undoLastEvent() {
            guard let undo = view.undoManager else { return }
            let open = undo.groupingLevel == 1
            if open { undo.endUndoGrouping() }
            undo.undo()
            if open { undo.beginUndoGrouping() }
        }

        view.textStorage!.setAttributedString(NSAttributedString(string: "The quick brown fox", attributes: view.document.style.bodyAttributes))
        view.didChangeText()
        view.undoManager?.removeAllActions()

        // Adding anchors the selection and opens a thread.
        view.setSelectedRange(NSRange(location: 4, length: 5))
        session.addCommentAtSelection()
        guard let id = session.comments.first?.id else { throw CocoaError(.featureUnsupported) }
        check(view.commentRanges(id: id) == [NSRange(location: 4, length: 5)], "the selection is anchored")
        check(session.openComments.map(\.id) == [id] && session.activeCommentID == id, "the thread is open and active")
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint,
              "commented text is tinted")
        check(!view.isTrackingChanges, "adding a comment doesn't turn on Track Changes")
        session.setCommentBody("Too fast?", for: id)
        session.addReply(to: id, body: "  Agreed  ")
        sync()
        check(model.comments.first?.body == "Too fast?" && model.comments.first?.replies.first?.body == "Agreed",
              "the manuscript keeps the thread's wording and replies")

        // The tint survives restyling, as after Undo or a theme change.
        let all = NSRange(location: 0, length: view.textStorage!.length)
        view.document.style.restyle(view.textStorage!, in: all)
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint,
              "the tint survives restyling")

        // Typing at the anchor's edge isn't part of it; typing inside is.
        view.setSelectedRange(NSRange(location: 9, length: 0))
        type("ish")
        check(view.commentRanges(id: id) == [NSRange(location: 4, length: 5)], "typing after a comment doesn't extend it")
        view.setSelectedRange(NSRange(location: 6, length: 0))
        type("i")
        check(view.commentRanges(id: id) == [NSRange(location: 4, length: 6)], "typing inside a comment stays in it")

        // Saving and reopening keeps the thread and its anchor.
        let file = ManuscriptFile()
        file.editor = model
        let saved = try file.snapshot(contentType: .writerTexManuscript)
        let stored = ManuscriptDocument.comments(in: saved)
        check(stored.count == 1 && stored.first?.body == "Too fast?" && stored.first?.replies.count == 1, "saving writes the thread")
        model.hostDocument(saved, at: nil)
        try await settle()
        view = session.findTextView as! MarkdownRichTextView
        check(session.comments.first?.body == "Too fast?", "reopening restores the thread")
        check(view.commentRanges(id: id) == [NSRange(location: 4, length: 6)], "reopening restores the anchor")
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint,
              "reopened comments are tinted")
        session.updateFormattingState(from: view)
        check(session.openComments.count == 1, "the reopened thread is listed")

        // An open comment has a filled bubble in the right margin, beside its line.
        var markers = view.commentMarkers()
        check(markers.count == 1 && markers.first?.ids == [id] && markers.first?.isOpen == true, "an open comment has a margin bubble")
        if let rect = markers.first?.rect {
            let line = view.layoutManager!.lineFragmentUsedRect(forGlyphAt: view.layoutManager!.glyphIndexForCharacter(at: 4), effectiveRange: nil)
            check(rect.minX > view.bounds.maxX - view.textContainerInset.width && rect.maxX < view.bounds.maxX
                  && abs(rect.midY - (line.midY + view.textContainerOrigin.y)) < 1, "the bubble sits in the right margin, centered on its line")
        }

        // Clicking the bubble opens its comment.
        session.activeCommentID = nil
        session.commentStack = []
        if let rect = markers.first?.rect {
            let point = view.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            // hitTest takes the superview's coordinates: the window's, for the content view.
            let target = window.contentView!.hitTest(point)
            check(target is CommentMarginView, "the bubble takes the click")
            target?.mouseDown(with: click)
        }
        check(session.activeCommentID == id && session.commentStack == [id], "clicking the bubble opens its comment")
        let textPoint = view.convert(NSPoint(x: view.textContainerOrigin.x + 20, y: view.textContainerOrigin.y + 8), to: nil)
        check(window.contentView!.hitTest(textPoint) === view, "clicks on the text still reach the editor")

        // Resolving keeps the anchor and a gray bubble, without the tint; Undo reopens it.
        view.undoManager?.removeAllActions()
        session.resolveComment(id: id)
        sync()
        check(session.openComments.isEmpty && view.commentRanges(id: id) == [NSRange(location: 4, length: 6)],
              "resolving keeps the comment on its text")
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) == nil, "resolved text loses its tint")
        markers = view.commentMarkers()
        check(markers.count == 1 && markers.first?.isOpen == false, "a resolved comment keeps a resolved bubble")
        view.document.style.restyle(view.textStorage!, in: NSRange(location: 0, length: view.textStorage!.length))
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) == nil, "restyling doesn't tint resolved text")
        // Let SwiftUI deliver the resolve to the manuscript first, as the next event would.
        try await settle()
        undoLastEvent()
        try await settle()
        check(session.openComments.map(\.id) == [id] && view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor
              == MarkdownStyleSheet.commentTint, "Undo reopens a resolved comment, tinted")
        let reopened = try file.snapshot(contentType: .writerTexManuscript)
        check(ManuscriptDocument.comments(in: reopened).first?.isResolved == false, "a reopened comment saves as open")
        session.resolveComment(id: id)
        sync()
        let resolved = try file.snapshot(contentType: .writerTexManuscript)
        check(ManuscriptDocument.comments(in: resolved).first?.isResolved == true, "a resolved comment saves as resolved")
        model.hostDocument(resolved, at: nil)
        try await settle()
        view = session.findTextView as! MarkdownRichTextView
        check(view.commentRanges(id: id).count == 1 && view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) == nil
              && view.commentMarkers().first?.isOpen == false, "a reopened file shows resolved comments untinted, with their bubble")
        session.reopenComment(id: id)
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint
              && view.commentMarkers().first?.isOpen == true, "Reopen brings back the tint and the open bubble")
        session.resolveComment(id: id)
        sync()

        // Deleting removes the anchor, tint and bubble, and the thread from the file.
        view.setSelectedRange(NSRange(location: 0, length: 3))
        session.addCommentAtSelection()
        guard let second = session.comments.last?.id else { throw CocoaError(.featureUnsupported) }
        check(view.commentMarkers().count == 1 && Set(view.commentMarkers().first?.ids ?? []) == [id, second],
              "comments starting on one line share its bubble")
        session.deleteComment(id: second)
        sync()
        check(view.commentRanges(id: second).isEmpty && view.textStorage!.attribute(.backgroundColor, at: 1, effectiveRange: nil) == nil
              && view.commentMarkers().map(\.ids) == [[id]], "deleting removes the anchor, tint and bubble")
        let afterDelete = try file.snapshot(contentType: .writerTexManuscript)
        check(!ManuscriptDocument.comments(in: afterDelete).contains { $0.id == second }, "a deleted comment isn't saved")

        // A second open thread, for copying and export.
        view.setSelectedRange(NSRange(location: 0, length: 3))
        session.addCommentAtSelection()
        guard let third = session.comments.last?.id else { throw CocoaError(.featureUnsupported) }
        session.setCommentBody("Article?", for: third)
        sync()

        // Copies leave comments behind; Word export carries them.
        view.setSelectedRange(NSRange(location: 0, length: view.textStorage!.length))
        NSPasteboard.general.clearContents()
        _ = view.writeSelection(to: .general, type: .rtf)
        let rtf = try NSAttributedString(data: NSPasteboard.general.data(forType: .rtf) ?? Data(),
                                         options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        check(rtf.attribute(.backgroundColor, at: 1, effectiveRange: nil) == nil, "rich copies aren't tinted")
        view.setSelectedRange(NSRange(location: view.textStorage!.length, length: 0))
        let wrtx = try ManuscriptDocument.encode(view.textStorage!.attributedSubstring(from: NSRange(location: 0, length: 3)))
        let pasteboard = NSPasteboard(name: .init("WriterTexCommentChecks"))
        pasteboard.clearContents()
        pasteboard.setData(wrtx, forType: ManuscriptDocument.pasteboardType)
        _ = view.readSelection(from: pasteboard, type: ManuscriptDocument.pasteboardType)
        check(view.commentRanges(id: third).count == 1, "pasted WriterTex text doesn't duplicate a comment")
        let docx = ManuscriptDOCX.render(view.textStorage!, baseURL: nil, title: "Comments", settings: ManuscriptExportSettings(),
                                         citations: nil, comments: model.comments).data
        let xml = String(decoding: docx, as: UTF8.self)
        check(xml.contains("<w:commentRangeStart w:id=\"0\"/>") && xml.contains("<w:commentReference w:id=\"0\"/>")
              && xml.contains("word/comments.xml") && xml.contains("Article?"), "Word export writes the comment")
        check(!xml.contains("Too fast?"), "Word export leaves out resolved comments")

        // Overlapping comments: a sentence, and a word inside it.
        view.textStorage!.setAttributedString(NSAttributedString(string: "One two three four", attributes: view.document.style.bodyAttributes))
        view.didChangeText()
        view.setSelectedRange(NSRange(location: 0, length: 13))
        session.addCommentAtSelection()
        guard let outer = session.comments.last?.id else { throw CocoaError(.featureUnsupported) }
        session.setCommentBody("Outer note", for: outer)
        view.setSelectedRange(NSRange(location: 4, length: 3))
        session.addCommentAtSelection()
        guard let inner = session.comments.last?.id else { throw CocoaError(.featureUnsupported) }
        session.setCommentBody("Inner note", for: inner)
        sync()
        check(view.commentIDs(at: 5) == [outer, inner] && view.commentIDs(at: 1) == [outer], "overlapping text holds both comments")
        check(view.commentRanges(id: outer) == [NSRange(location: 0, length: 13)], "the outer comment stays whole")
        check(session.commentStack == [outer, inner] && session.activeCommentID == inner,
              "adding over a comment opens on the new one, with both to page through")
        check(view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.overlappingCommentTint
              && view.textStorage!.attribute(.backgroundColor, at: 1, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint,
              "overlaps are tinted deeper")
        session.showAdjacentComment(1)
        check(session.activeCommentID == outer, "Next wraps around the comments on the text")
        session.showAdjacentComment(-1)
        check(session.activeCommentID == inner, "Previous pages back")
        session.showComments(view.commentIDs(at: 1), at: NSRange(location: 0, length: 13))
        check(session.commentStack == [outer], "a single comment has nothing to page through")
        session.showComment(id: outer)
        check(session.commentStack == [outer, inner], "opening a comment includes those inside it")
        view.setSelectedRange(NSRange(location: 7, length: 0))
        type("X")
        check(view.commentIDs(at: 7) == [outer], "typing at the inner comment's end stays in the outer one only")
        let overlapped = try file.snapshot(contentType: .writerTexManuscript)
        model.hostDocument(overlapped, at: nil)
        try await settle()
        view = session.findTextView as! MarkdownRichTextView
        check(view.commentIDs(at: 5) == [outer, inner] && session.comments.contains { $0.id == inner && $0.body == "Inner note" },
              "overlapping comments survive saving")
        session.showComment(id: outer)
        session.resolveComment(id: inner)
        check(view.commentIDs(at: 5) == [outer, inner]
              && view.textStorage!.attribute(.backgroundColor, at: 5, effectiveRange: nil) as? NSColor == MarkdownStyleSheet.commentTint,
              "resolving one overlapping comment keeps both anchors, tinted for the open one")
        session.showComment(id: outer)
        session.deleteComment(id: inner)
        check(view.commentIDs(at: 5) == [outer] && session.activeCommentID == outer && session.commentStack == [outer],
              "deleting one overlapping comment keeps the other, and the popover moves to it")
        undoLastEvent()
        check(view.commentIDs(at: 5) == [outer, inner], "Undo restores the overlap")
        session.reopenComment(id: inner)
        let words = String(decoding: ManuscriptDOCX.render(view.textStorage!, baseURL: nil, title: "Overlap", settings: ManuscriptExportSettings(),
                                                           citations: nil, comments: session.comments).data, as: UTF8.self)
        check(words.contains("<w:commentRangeStart w:id=\"0\"/>") && words.contains("<w:commentRangeStart w:id=\"1\"/>")
              && words.contains("<w:commentReference w:id=\"1\"/>") && words.contains("Inner note") && words.contains("Outer note"),
              "Word export writes overlapping comments")

        // Authoring name and avatar, from Settings.
        let defaults = UserDefaults.standard
        let nameKey = DefaultKey<String>.userName.rawValue, avatarKey = DefaultKey<Data>.userAvatar.rawValue
        let savedName = defaults.object(forKey: nameKey), savedAvatar = defaults.object(forKey: avatarKey)
        defer { defaults.set(savedName, forKey: nameKey); defaults.set(savedAvatar, forKey: avatarKey) }
        defaults.set("  Ada Lovelace ", forKey: nameKey)
        check(DocumentComment().author == "Ada Lovelace" && CommentReply(body: "x").author == "Ada Lovelace"
              && view.trackedAuthorName == "Ada Lovelace", "comments, replies and tracked changes are signed with the Settings name, trimmed")
        defaults.set("   ", forKey: nameKey)
        check(commentAuthorName() == commentAuthorName(ignoringCustomName: true) && !commentAuthorName().isEmpty,
              "a blank Settings name falls back to the account name")
        defaults.set(Data(), forKey: avatarKey)
        check(userAvatar() == nil && DocumentComment().authorIcon == nil, "a removed avatar isn't saved into new comments")
        let photo = NSImage(size: NSSize(width: 1200, height: 800), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill(); return true
        }
        let avatar = AvatarCircularCropSheet.croppedAvatar(photo, zoom: 1.5, offset: .zero, cropSize: 220)
        let avatarRep = avatar.flatMap { NSBitmapImageRep(data: $0) }
        check(avatarRep?.pixelsWide == Int(AvatarCircularCropSheet.savedPixels) && avatarRep?.pixelsHigh == Int(AvatarCircularCropSheet.savedPixels)
              && (avatar?.count ?? .max) < 16_000, "a cropped avatar is saved small enough to ride along in every comment")
        defaults.set(avatar, forKey: avatarKey)
        let signed = DocumentComment(body: "Signed")
        check(signed.authorIcon == avatar, "new comments carry the writer's avatar")
        let reloaded = try PropertyListDecoder().decode([DocumentComment].self, from: PropertyListEncoder().encode([signed]))
        check(reloaded.first?.authorIcon == avatar, "the avatar survives saving the comment")

        let mine = Data([1, 2, 3])
        check(AuthorAvatarView.shownAvatar(saved: nil, author: "Ada Lovelace", ownAvatar: mine, ownName: "Ada Lovelace") == mine
              && AuthorAvatarView.shownAvatar(saved: Data(), author: "Ada Lovelace", ownAvatar: mine, ownName: " Ada Lovelace ") == mine
              && AuthorAvatarView.shownAvatar(saved: nil, author: "Grace Hopper", ownAvatar: mine, ownName: "Ada Lovelace") == nil
              && AuthorAvatarView.shownAvatar(saved: avatar, author: "Ada Lovelace", ownAvatar: mine, ownName: "Ada Lovelace") == avatar,
              "your older comments without a saved avatar show your current one; others' don't, and a saved one wins")
        let portrait = AvatarCircularCropSheet.filledSize(of: NSSize(width: 600, height: 900), side: 220)
        check(abs(portrait.width - 220) < 0.01 && abs(portrait.height - 330) < 0.01, "a portrait fills the crop by its width and overflows vertically, so it can be panned up")

        print(failures == 0 ? "All comment checks passed." : "\(failures) comment check(s) failed.")
        if failures > 0 { exit(1) }
    }
}
