//
//  CommentReply.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/5/26.
//

import AppKit
import Foundation

extension NSAttributedString.Key {
    /// The `DocumentComment.id`s a run is anchored to, oldest first, as `[String]`:
    /// comments can overlap. Read it with `DocumentComment.ids(_:)`. The style
    /// sheet tints anchored text in the editor.
    static let commentID = NSAttributedString.Key("WriterTex.commentID")
}

/// Who new comments, replies and tracked changes are signed by: the name set
/// in Settings, else the account's full name. `ignoringCustomName` gives the
/// fallback, which Settings shows as the field's placeholder.
nonisolated func commentAuthorName(ignoringCustomName: Bool = false) -> String {
    if !ignoringCustomName,
       let customName = UserDefaults.standard.string(forKey: DefaultKey<String>.userName.rawValue)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
       !customName.isEmpty {
        return customName
    }
    let name = NSFullUserName()
    return name.isEmpty ? NSUserName() : name
}

/// The avatar new comments and replies carry, or nil when none is set (Settings
/// stores an empty value once one is removed).
nonisolated func userAvatar() -> Data? {
    guard let icon = UserDefaults.standard.data(forKey: DefaultKey<Data>.userAvatar.rawValue),
          !icon.isEmpty else { return nil }
    return icon
}


nonisolated struct CommentReply: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var author: String
    var authorIcon: Data?
    var body: String
    var createdAt: Date

    init(id: UUID = UUID(), author: String = commentAuthorName(), authorIcon: Data? = userAvatar(), body: String, createdAt: Date = Date()) {
        self.id = id
        self.author = author
        self.authorIcon = authorIcon
        self.body = body
        self.createdAt = createdAt
    }
}

/// A comment thread, saved with the manuscript. The text it's about carries
/// its id (`.commentID`); a thread whose anchor is gone was deleted and isn't
/// saved. Resolving keeps the anchor. `authorIcon` is the writer's avatar as it
/// was when they wrote it, so readers of a shared document see it too.
nonisolated struct DocumentComment: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var author: String
    var authorIcon: Data?
    var body: String
    var createdAt: Date
    var isResolved: Bool
    var replies: [CommentReply]

    init(
        id: String = UUID().uuidString,
        author: String = commentAuthorName(),
        authorIcon: Data? = userAvatar(),
        body: String = "",
        createdAt: Date = Date(),
        isResolved: Bool = false,
        replies: [CommentReply] = []
    ) {
        self.id = id
        self.author = author
        self.authorIcon = authorIcon
        self.body = body
        self.createdAt = createdAt
        self.isResolved = isResolved
        self.replies = replies
    }

    /// What a manuscript saves: the anchored threads, open or resolved. One
    /// without an anchor was deleted.
    static func saved(_ comments: [DocumentComment], anchored: Set<String>) -> [DocumentComment] {
        comments.filter { anchored.contains($0.id) }
    }

    /// The comment ids a `.commentID` value holds.
    static func ids(_ value: Any?) -> [String] {
        if let ids = value as? [String] { return ids }
        if let id = value as? String { return [id] }
        return []
    }

    /// Every comment id anchored in `text`.
    @MainActor static func anchors(in text: NSAttributedString) -> Set<String> {
        var ids: Set<String> = []
        text.enumerateAttribute(.commentID, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            ids.formUnion(Self.ids(value))
        }
        return ids
    }
}

// MARK: - Comment anchors

extension MarkdownRichTextView {

    /// Anchors comment `id` to the selection, or the word at the caret, as one
    /// undoable change. Text other comments are anchored to keeps them too.
    /// Returns the anchored range.
    func applyCommentAnchor(id: String) -> NSRange? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        var target = selectedRange()
        if target.length == 0 {
            target = selectionRange(forProposedRange: target, granularity: .selectByWord)
        }
        guard target.length > 0, NSMaxRange(target) <= storage.length,
              shouldChangeText(in: target, replacementString: nil) else { return nil }
        storage.beginEditing()
        rewriteCommentIDs(in: target) { $0.contains(id) ? $0 : $0 + [id] }
        storage.endEditing()
        didChangeText()
        undoManager?.setActionName(String(localized: "Add Comment", comment: "Undo action name."))
        return target
    }

    /// Removes the anchors of comments `ids`, leaving other comments on the
    /// same text and the text's own highlight, as one undoable change.
    func removeCommentAnchors(ids: Set<String>, actionName: String) {
        guard let storage = textStorage else { return }
        var ranges: [NSRange] = []
        storage.enumerateAttribute(.commentID, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard !ids.isDisjoint(with: DocumentComment.ids(value)) else { return }
            if let last = ranges.last, NSMaxRange(last) == range.location {
                ranges[ranges.count - 1].length += range.length
            } else {
                ranges.append(range)
            }
        }
        guard !ranges.isEmpty else { return }
        breakUndoCoalescing()
        undoManager?.beginUndoGrouping()
        for range in ranges where shouldChangeText(in: range, replacementString: nil) {
            storage.beginEditing()
            rewriteCommentIDs(in: range) { $0.filter { !ids.contains($0) } }
            storage.endEditing()
            didChangeText()
        }
        undoManager?.setActionName(actionName)
        undoManager?.endUndoGrouping()
        breakUndoCoalescing()
    }

    /// Sets each run's comment ids in `range` to `change` of its current ones, then redraws.
    private func rewriteCommentIDs(in range: NSRange, _ change: ([String]) -> [String]) {
        guard let storage = textStorage else { return }
        var runs: [(NSRange, [String])] = []
        storage.enumerateAttribute(.commentID, in: range) { value, subrange, _ in
            runs.append((subrange, change(DocumentComment.ids(value))))
        }
        for (subrange, ids) in runs {
            if ids.isEmpty {
                storage.removeAttribute(.commentID, range: subrange)
            } else {
                storage.addAttribute(.commentID, value: ids, range: subrange)
            }
        }
        document.style.restyle(storage, in: range)
    }

    /// The comments anchored at `index`, oldest first.
    func commentIDs(at index: Int) -> [String] {
        guard let storage = textStorage, index >= 0, index < storage.length else { return [] }
        return DocumentComment.ids(storage.attribute(.commentID, at: index, effectiveRange: nil))
    }

    /// Every comment anchored anywhere in `range`.
    func commentIDs(in range: NSRange) -> [String] {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length else { return [] }
        var ids: [String] = []
        storage.enumerateAttribute(.commentID, in: range) { value, _, _ in
            for id in DocumentComment.ids(value) where !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// Where comment `id` is anchored, in text order.
    func commentRanges(id: String) -> [NSRange] {
        guard let storage = textStorage else { return [] }
        var ranges: [NSRange] = []
        storage.enumerateAttribute(.commentID, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard DocumentComment.ids(value).contains(id) else { return }
            if let last = ranges.last, NSMaxRange(last) == range.location {
                ranges[ranges.count - 1].length += range.length
            } else {
                ranges.append(range)
            }
        }
        return ranges
    }

    var anchoredCommentIDs: Set<String> {
        textStorage.map(DocumentComment.anchors(in:)) ?? []
    }

    // MARK: Margin bubbles

    /// One bubble in the right margin per line that a comment starts on.
    struct CommentMarker {
        let rect: NSRect
        /// The comments starting on the line, oldest first.
        let ids: [String]
        /// Where the first of them is anchored.
        let range: NSRange
        /// Any of them unresolved.
        let isOpen: Bool
    }

    /// The bubbles for the comment threads in `commentThreads`, top to bottom,
    /// centered in the right margin beside the line each comment starts on.
    func commentMarkers() -> [CommentMarker] {
        guard let storage = textStorage, let layoutManager, storage.length > 0, !commentThreads.isEmpty else { return [] }
        var starts: [(id: String, range: NSRange)] = []
        var seen: Set<String> = []
        storage.enumerateAttribute(.commentID, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            for id in DocumentComment.ids(value) where commentThreads[id] != nil && seen.insert(id).inserted {
                starts.append((id, range))
            }
        }
        var lines: [(top: CGFloat, ids: [String], range: NSRange, open: Bool)] = []
        for start in starts {
            let glyph = layoutManager.glyphIndexForCharacter(at: start.range.location)
            // Centered on the line's text, leaving out paragraph spacing.
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let top = used.minY + (used.height - 16) / 2
            let open = commentThreads[start.id] == false
            if let index = lines.firstIndex(where: { $0.top == top }) {
                lines[index].ids.append(start.id)
                lines[index].open = lines[index].open || open
            } else {
                lines.append((top, [start.id], start.range, open))
            }
        }
        let size = NSSize(width: 18, height: 16)
        let centerX = bounds.maxX - textContainerInset.width / 2
        return lines.sorted { $0.top < $1.top }.map { line in
            CommentMarker(rect: NSRect(x: centerX - size.width / 2, y: line.top + textContainerOrigin.y,
                                       width: size.width, height: size.height),
                          ids: line.ids, range: line.range, isOpen: line.open)
        }
    }

    func commentMarker(at point: NSPoint) -> CommentMarker? {
        guard point.x > bounds.maxX - textContainerInset.width else { return nil }
        return commentMarkers().first { $0.rect.insetBy(dx: -6, dy: -4).contains(point) }
    }

    /// Open threads as a filled bubble in the comment ink, resolved ones as a
    /// gray outline with a check; a count where several start on one line.
    func drawCommentMarkers(in dirtyRect: NSRect) {
        let margin = NSRect(x: bounds.maxX - textContainerInset.width, y: dirtyRect.minY,
                            width: textContainerInset.width, height: dirtyRect.height)
        guard margin.intersects(dirtyRect) else { return }
        for marker in commentMarkers() where marker.rect.insetBy(dx: -12, dy: -4).intersects(dirtyRect) {
            let color = marker.isOpen ? MarkdownStyleSheet.commentMarkerColor : NSColor.secondaryLabelColor
            let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            let name = marker.isOpen ? "text.bubble.fill" : "checkmark.bubble"
            let label = marker.isOpen ? String(localized: "Comment") : String(localized: "Resolved Comment")
            NSImage(systemSymbolName: name, accessibilityDescription: label)?
                .withSymbolConfiguration(configuration)?
                .draw(in: marker.rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            if marker.ids.count > 1 {
                let count = NSAttributedString(string: "\(marker.ids.count)", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: color])
                count.draw(at: NSPoint(x: marker.rect.maxX + 1, y: marker.rect.minY - 2))
            }
        }
    }

    /// Follows the comment threads: resolved ones lose their tint, and the
    /// margin bubbles redraw. Display only, so nothing is edited or undoable.
    func updateCommentThreads(_ comments: [DocumentComment]) {
        let threads = Dictionary(comments.map { ($0.id, $0.isResolved) }, uniquingKeysWith: { $1 })
        guard threads != commentThreads, let storage = textStorage else { return }
        commentThreads = threads
        if commentMargin == nil, !threads.isEmpty {
            let margin = CommentMarginView(frame: bounds)
            margin.textView = self
            margin.autoresizingMask = [.width, .height]
            addSubview(margin)
            commentMargin = margin
        }
        let resolved = Set(comments.filter(\.isResolved).map(\.id))
        let changed = resolved.symmetricDifference(document.style.resolvedComments)
        if !changed.isEmpty {
            document.style.resolvedComments = resolved
            storage.beginEditing()
            for id in changed {
                for range in commentRanges(id: id) { document.style.restyle(storage, in: range) }
            }
            storage.endEditing()
        }
        setNeedsDisplay(visibleRect)
        commentMargin?.needsDisplay = true
    }
}

/// A transparent layer over the editor that draws the comment bubbles in the
/// page's right margin and takes clicks on them. Every other click goes
/// through to the text. It shares the text view's coordinates.
final class CommentMarginView: NSView {
    weak var textView: MarkdownRichTextView?

    override var isFlipped: Bool { true }

    var marginRect: NSRect {
        guard let textView else { return .zero }
        return NSRect(x: bounds.maxX - textView.textContainerInset.width, y: bounds.minY,
                      width: textView.textContainerInset.width, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        textView?.drawCommentMarkers(in: dirtyRect)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let textView, textView.commentMarker(at: convert(point, from: superview)) != nil else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        guard let textView, let marker = textView.commentMarker(at: convert(event.locationInWindow, from: nil)) else { return }
        textView.commentPopoverAnchor = marker.rect
        textView.onCommentMarkerClicked?(marker.ids, marker.range)
    }

    override func resetCursorRects() {
        for marker in textView?.commentMarkers() ?? [] {
            addCursorRect(marker.rect.insetBy(dx: -6, dy: -4), cursor: .pointingHand)
        }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
        window?.invalidateCursorRects(for: self)
    }
}
