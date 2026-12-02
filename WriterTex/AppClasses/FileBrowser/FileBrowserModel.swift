//
//  Item.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 9/12/26.
//
import AppKit
import Observation

/// An editor that keeps edits in native text storage and encodes only on request.
@MainActor protocol PendingMarkdownSource: AnyObject {
    /// The text as shown, one paragraph per line.
    var readableText: String { get }
    /// The edited document as RTFD, or nil when nothing changed since the last call.
    func takeRichText() throws -> Data?
    var richTextSnapshot: NSAttributedString? { get }
}

extension PendingMarkdownSource {
    var richTextSnapshot: NSAttributedString? { nil }
}

/// A manuscript window's document as its editor shows it. The system saves
/// it, asking `documentContents()`; nothing here writes the file.
@MainActor
@Observable
final class FileBrowserModel {
    /// Where the manuscript is saved; nil while it's untitled.
    private(set) var selectedFile: URL?
    /// The manuscript as RTFD, as opened or as the editor last handed it over.
    var richData: Data { hosted.data }
    /// Bumped by each `hostDocument`, so hosting the same bytes again still
    /// replaces what the editor shows. Observed with `richData`, as one value.
    var hostRevision: Int { hosted.revision }
    private var hosted = (revision: 0, data: Data())
    private(set) var hasUnsavedChanges = false
    private(set) var saveError: String?
    private var savedRichData: Data?
    /// The page color saved with the manuscript; empty is WriterTex's paper.
    var pageColors: PageColors { formatting.pageColors }
    /// The paragraph styles the manuscript redefined; empty is WriterTex's own.
    var styles: DocumentStyles { formatting.styles }
    /// Whether edits are tracked as changes; saved with the manuscript.
    var tracksChanges: Bool { formatting.tracksChanges }
    /// Comment threads; saved with the manuscript, anchored in its text.
    var comments: [DocumentComment] { formatting.comments }
    /// What the manuscript saves about its look, apart from the text.
    private struct Formatting: Equatable {
        var pageColors = PageColors()
        var styles = DocumentStyles()
        var tracksChanges = false
        var comments: [DocumentComment] = []
    }
    private var formatting = Formatting()
    private var savedFormatting = Formatting()
    /// The formatting before a run of picker changes, so one drag undoes in one step.
    private var formattingBeforeEdit: Formatting?
    private var formattingUndoTask: Task<Void, Never>?

    func reportDocumentError(_ error: Error) { saveError = error.localizedDescription }

    /// Live native edits. Observed, so writing counts appear once the editor attaches.
    private weak var pendingMarkdown: (any PendingMarkdownSource)?

    /// The Formatted editor registers here once it has loaded the document.
    func attachPendingMarkdown(_ source: any PendingMarkdownSource) {
        if pendingMarkdown !== source { pendingMarkdown = source }
    }

    func detachPendingMarkdown(_ source: any PendingMarkdownSource) {
        if pendingMarkdown === source { pendingMarkdown = nil }
    }

    /// The Formatted editor's first edit since it last handed over its document.
    func markPendingMarkdownEdited() {
        if !hasUnsavedChanges { hasUnsavedChanges = true }
    }

    /// Commits native edits, as RTFD, for saving or a view handoff.
    @discardableResult func commitPendingMarkdown() -> Bool {
        guard let source = pendingMarkdown else { return true }
        do {
            if let data = try source.takeRichText() {
                hosted.data = data
                hasUnsavedChanges = data != savedRichData || formatting != savedFormatting
            }
            return true
        } catch {
            reportDocumentError(error)
            return false
        }
    }

    /// Exports read the live rich text, or the opened document when no editor is attached.
    func manuscriptSnapshot() throws -> NSAttributedString {
        if let text = pendingMarkdown?.richTextSnapshot { return text }
        let document = MarkdownRichText(baseURL: selectedFile?.deletingLastPathComponent(), style: MarkdownStyleSheet.editor(.screen))
        return try ManuscriptDocument.decode(richData, using: document)
    }

    /// The Formatted editor's visible text, for writing counts; nil until it attaches.
    var pendingReadableText: String? { pendingMarkdown?.readableText }

    /// Shows a manuscript window's document, untitled when `url` is nil.
    func hostDocument(_ data: Data, at url: URL?) {
        pendingMarkdown = nil
        selectedFile = url
        hosted = (hosted.revision + 1, data)
        savedRichData = data
        formatting = Formatting(pageColors: ManuscriptDocument.pageColors(in: data) ?? PageColors(),
                                styles: ManuscriptDocument.styles(in: data) ?? DocumentStyles(),
                                tracksChanges: ManuscriptDocument.tracksChanges(in: data),
                                comments: ManuscriptDocument.comments(in: data))
        savedFormatting = formatting
        formattingBeforeEdit = nil
        formattingUndoTask?.cancel()
        hasUnsavedChanges = false
        saveError = nil
    }

    /// Changes the page color. The color panel sends a change for every step
    /// of a drag, so Undo is registered once the changes settle.
    func setPageColors(_ colors: PageColors, undoManager: UndoManager?) {
        var changed = formatting
        changed.pageColors = colors
        setFormatting(changed, undoManager: undoManager, coalescing: true)
    }

    /// Redefines the paragraph styles. Picker drags coalesce as page colors do;
    /// Update Style registers at once, so it undoes with the text it cleared.
    func setStyles(_ styles: DocumentStyles, undoManager: UndoManager?, coalescing: Bool = true) {
        var changed = formatting
        changed.styles = styles
        setFormatting(changed, undoManager: undoManager, coalescing: coalescing)
    }

    /// Turns change tracking on or off. It's saved with the manuscript, so it
    /// registers with Undo, which is also what marks the document edited.
    func setTracksChanges(_ tracks: Bool, undoManager: UndoManager?) {
        guard tracks != formatting.tracksChanges else { return }
        formatting.tracksChanges = tracks
        markPendingMarkdownEdited()
        undoManager?.registerUndo(withTarget: self) { $0.setTracksChanges(!tracks, undoManager: undoManager) }
        undoManager?.setActionName(String(localized: "Track Changes", comment: "Undo action name."))
    }

    /// Updates the comment threads. Rewording a comment or replying is coalesced
    /// like a color drag, so Undo takes back one edit; resolving and reopening
    /// are undoable too. Adding and deleting change the comment's anchor in the
    /// text, which Undo already covers and which marks the document edited.
    func setComments(_ comments: [DocumentComment], undoManager: UndoManager?) {
        guard comments != formatting.comments else { return }
        guard comments.map(\.id) == formatting.comments.map(\.id) else {
            formatting.comments = comments
            markPendingMarkdownEdited()
            return
        }
        var changed = formatting
        changed.comments = comments
        // Resolving or reopening is a step of its own.
        let resolving = comments.map(\.isResolved) != formatting.comments.map(\.isResolved)
        setFormatting(changed, undoManager: undoManager, coalescing: !resolving)
    }

    private func setFormatting(_ changed: Formatting, undoManager: UndoManager?, coalescing: Bool) {
        guard changed != formatting else { return }
        let previous = formattingBeforeEdit ?? formatting
        formatting = changed
        markPendingMarkdownEdited()
        formattingUndoTask?.cancel()
        guard coalescing else {
            formattingBeforeEdit = nil
            registerFormattingUndo(restoring: previous, undoManager: undoManager)
            return
        }
        formattingBeforeEdit = previous
        formattingUndoTask = Task { [weak self, weak undoManager] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let previous = formattingBeforeEdit else { return }
            formattingBeforeEdit = nil
            registerFormattingUndo(restoring: previous, undoManager: undoManager)
        }
    }

    private func restoreFormatting(_ restored: Formatting, undoManager: UndoManager?) {
        let current = formatting
        var restored = restored
        // Tracking has its own undo; a page color or style undo leaves it be.
        restored.tracksChanges = formatting.tracksChanges
        // Which comments exist follows their anchors in the text; this undo
        // only brings back wording, replies and whether each was resolved.
        let earlier = restored.comments
        restored.comments = formatting.comments.map { comment in
            guard let old = earlier.first(where: { $0.id == comment.id }) else { return comment }
            var reverted = comment
            reverted.body = old.body
            reverted.replies = old.replies
            reverted.isResolved = old.isResolved
            return reverted
        }
        formatting = restored
        markPendingMarkdownEdited()
        registerFormattingUndo(restoring: current, undoManager: undoManager)
    }

    private func registerFormattingUndo(restoring restored: Formatting, undoManager: UndoManager?) {
        undoManager?.registerUndo(withTarget: self) { $0.restoreFormatting(restored, undoManager: undoManager) }
        let name = restored.comments.map(\.isResolved) != formatting.comments.map(\.isResolved)
            ? String(localized: "Resolve Comment", comment: "Undo action name.")
            : restored.comments != formatting.comments
            ? String(localized: "Edit Comment", comment: "Undo action name.")
            : restored.styles != formatting.styles
            ? String(localized: "Style Change", comment: "Undo action name.")
            : String(localized: "Page Color", comment: "Undo action name.")
        undoManager?.setActionName(name)
    }

    /// The same document after Save As, a move or a rename.
    func documentMoved(to url: URL?) {
        selectedFile = url
    }

    /// The manuscript as it stands, edits included, encoded for saving. What
    /// it returns is the new saved baseline, so Save disables until the next edit.
    func documentContents() throws -> Data {
        guard commitPendingMarkdown() else { throw CocoaError(.fileWriteUnknown) }
        savedRichData = richData
        savedFormatting = formatting
        hasUnsavedChanges = false
        if richData.starts(with: Data("bplist".utf8)) { return richData }
        // A new or older plain-RTF manuscript is written in the current format.
        return try ManuscriptDocument.encode(manuscriptSnapshot())
    }

    /// The first nonempty line, which names an untitled manuscript's export.
    var writerTexDocTitle: String {
        guard let text = try? manuscriptSnapshot() else { return String(localized: "Untitled Document") }
        return text.string.components(separatedBy: .newlines).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? String(localized: "Untitled Document")
    }
}
