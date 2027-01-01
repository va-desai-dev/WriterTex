//
//  FontSizePicker.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/28/26.
//

import AppKit
import SwiftUI

struct FontSizeField: View {
    let session: EditorSession

    var body: some View {
        // A mixed selection (nil) shows an empty field, as Pages does.
        PagesFontSizePicker(
            value: session.selectedFontSize,
            onCommit: { size, focusEditor in session.setFontSize(size, focusEditor: focusEditor) },
            scrubbing: FontSizeScrubbing(
                began: { session.beginLiveFontSize() },
                changed: { session.previewFontSize($0) },
                ended: { session.endLiveFontSize(commit: $0) }
            )
        )
    }
}

/// Live size changes while dragging across the field. Changes are previews
/// until `ended`, which records the final size as a single undo step.
struct FontSizeScrubbing {
    /// Returns the size the drag starts from; nil uses the field's value.
    var began: () -> CGFloat?
    var changed: (CGFloat) -> Void
    /// Passes the size to keep, or nil to restore the text as it was.
    var ended: (CGFloat?) -> Void
}

struct PagesFontSizePicker: View {
    let value: CGFloat?
    /// The new size, and whether focus should return to the editor.
    let onCommit: (CGFloat, Bool) -> Void
    let scrubbing: FontSizeScrubbing

    private static let presets: [CGFloat] = [9, 10, 11, 12, 13, 14, 18, 24, 36, 48, 64, 72, 96, 144]

    /// The field draws no ring of its own, so the whole control shows one.
    @State private var isFieldFocused = false

    var body: some View {
        HStack(spacing: 2) {
            PagesFontSizeField(value: value, onCommit: onCommit, scrubbing: scrubbing) { focused in
                isFieldFocused = focused
            }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Menu {
                ForEach(Self.presets, id: \.self) { size in
                    Button(PagesFontSizeField.format(size)) {
                        onCommit(size, true)
                    }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(Text("Font Size Presets", comment: "VoiceOver label for the menu of preset font sizes"))
        }
        .frame(maxWidth: 64)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .overlay {
            if isFieldFocused {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

private final class VerticallyCenteredTextFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let newRect = super.drawingRect(forBounds: rect)
        let textSize = cellSize(forBounds: rect)
        let heightDelta = newRect.height - textSize.height
        if heightDelta > 0 {
            return NSRect(
                x: newRect.origin.x + 8,
                y: newRect.origin.y + (heightDelta / 2),
                width: newRect.width - 10,
                height: textSize.height
            )
        }
        return newRect
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(
            withFrame: drawingRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            event: event
        )
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        super.select(
            withFrame: drawingRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: selStart,
            length: selLength
        )
    }
}

private struct PagesFontSizeField: NSViewRepresentable {
    let value: CGFloat?
    let onCommit: (CGFloat, Bool) -> Void
    let scrubbing: FontSizeScrubbing
    var onFocusChange: (Bool) -> Void = { _ in }

    /// Whole sizes show no decimals; others show one, with the user's decimal separator.
    fileprivate static func format(_ v: CGFloat) -> String {
        Double(v).formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }

    /// Reads a typed size in the user's locale (so `10,5` works where comma is the separator).
    fileprivate static func parse(_ text: String) -> CGFloat? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let number = try? Double(trimmed, format: .number), number.isFinite else { return nil }
        return CGFloat(number)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(value: value, onCommit: onCommit)
    }

    func makeNSView(context: Context) -> ScrubbableFontSizeTextField {
        let field = ScrubbableFontSizeTextField()
        field.cell = VerticallyCenteredTextFieldCell()
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingTail
        if let cell = field.cell as? NSTextFieldCell {
            cell.usesSingleLineMode = true
            cell.isScrollable = true
            cell.wraps = false
        }
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.alignment = .right
        field.delegate = context.coordinator
        field.stringValue = value.map { Self.format($0) } ?? ""
        field.currentNumericValue = value
        field.scrubbing = scrubbing
        field.onFocusChange = onFocusChange
        field.setAccessibilityLabel(String(localized: "Font Size", comment: "VoiceOver label for the font size field"))
        field.setAccessibilityHelp(String(localized: "Type a size, use the Up and Down Arrow keys, or drag sideways to change it.",
                                          comment: "VoiceOver hint for the font size field"))
        return field
    }

    func updateNSView(_ field: ScrubbableFontSizeTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.value = value
        field.scrubbing = scrubbing
        field.onFocusChange = onFocusChange
        field.currentNumericValue = value

        guard !context.coordinator.isEditing, !field.isScrubbing else { return }
        let targetText = value.map { Self.format($0) } ?? ""
        if field.stringValue != targetText {
            field.stringValue = targetText
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var value: CGFloat?
        var onCommit: (CGFloat, Bool) -> Void
        var isEditing = false
        /// Set when Return ends editing, the one case that hands focus back to the editor.
        private var endedWithReturn = false
        /// Set when Escape ends editing, which discards what was typed.
        private var endedWithEscape = false

        init(value: CGFloat?, onCommit: @escaping (CGFloat, Bool) -> Void) {
            self.value = value
            self.onCommit = onCommit
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            isEditing = true
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            // Digits plus one decimal separator, in the user's locale.
            let separator = Locale.current.decimalSeparator ?? "."
            var hasSeparator = false
            let filtered = field.stringValue.filter { char in
                if char.wholeNumberValue != nil { return true }
                if String(char) == separator && !hasSeparator { hasSeparator = true; return true }
                return false
            }
            if field.stringValue != filtered {
                field.stringValue = filtered
                field.currentEditor()?.selectedRange = NSRange(location: filtered.count, length: 0)
            }
        }

        /// Sent even when nothing was typed, so only a real, valid change is
        /// committed; anything else puts the current size back in the field.
        func controlTextDidEndEditing(_ obj: Notification) {
            isEditing = false
            let focusEditor = endedWithReturn
            let cancelled = endedWithEscape
            endedWithReturn = false
            endedWithEscape = false
            (obj.object as? ScrubbableFontSizeTextField)?.onFocusChange?(false)
            guard let field = obj.object as? NSTextField else { return }
            guard !cancelled, let number = PagesFontSizeField.parse(field.stringValue),
                  MarkdownStyleSheet.fontSizeRange.contains(number) else {
                // Escape, empty, zero or out of range: the editor would ignore
                // it, so the field must not keep showing it.
                field.stringValue = value.map { PagesFontSizeField.format($0) } ?? ""
                return
            }
            field.stringValue = PagesFontSizeField.format(number)
            if number != value {
                onCommit(number, focusEditor)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let field = control as? NSTextField else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                endedWithReturn = true
                field.window?.makeFirstResponder(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                endedWithEscape = true
                field.window?.makeFirstResponder(nil)
                return true
            case #selector(NSResponder.moveUp(_:)):
                return step(field, textView: textView, by: 1)
            case #selector(NSResponder.moveDown(_:)):
                return step(field, textView: textView, by: -1)
            case #selector(NSResponder.moveUpAndModifySelection(_:)):
                return step(field, textView: textView, by: 10)
            case #selector(NSResponder.moveDownAndModifySelection(_:)):
                return step(field, textView: textView, by: -10)
            default:
                return false
            }
        }

        /// Up/Down Arrow change the size by 1 (10 with Shift), as in Pages,
        /// applying each press while the field keeps focus.
        private func step(_ field: NSTextField, textView: NSTextView, by delta: CGFloat) -> Bool {
            // A mixed selection with nothing typed has no size to step from.
            guard let base = PagesFontSizeField.parse(field.stringValue) ?? value else { return true }
            let range = MarkdownStyleSheet.fontSizeRange
            // Stepping from 10.5 lands on whole sizes (11 up, 10 down).
            let stepped = delta > 0 ? (base + delta).rounded(.down) : (base + delta).rounded(.up)
            let next = min(max(stepped, range.lowerBound), range.upperBound)
            field.stringValue = PagesFontSizeField.format(next)
            textView.selectAll(nil)
            if next != value {
                onCommit(next, false)
            }
            return true
        }
    }
}

private final class ScrubbableFontSizeTextField: NSTextField, NSGestureRecognizerDelegate {
    /// The selection's size; nil when it mixes sizes.
    var currentNumericValue: CGFloat?
    var scrubbing: FontSizeScrubbing?
    var onFocusChange: ((Bool) -> Void)?
    private(set) var isScrubbing = false
    private var scrubStartValue: CGFloat = 12
    private var lastCommittedStep: CGFloat = 12
    private var scrubStartedMixed = false
    private var scrubDidStep = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let pan = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    /// Whether the current press may scrub, decided once per mouse-down.
    private var press: (eventNumber: Int, allowsScrub: Bool)?
    /// The mouse-down that gave the field focus, if a click did.
    private var focusEventNumber: Int?

    /// Records whether the field was already being edited when this press
    /// began. The click itself starts editing, so the state must be read by
    /// whichever sees the mouse-down first, and not re-read on later events.
    private func notePress(_ event: NSEvent) {
        guard event.type == .leftMouseDown, press?.eventNumber != event.eventNumber else { return }
        // The window focuses the field before anyone sees the mouse-down, so
        // editing started by this very click still allows a scrub.
        press = (event.eventNumber, currentEditor() == nil || focusEventNumber == event.eventNumber)
    }

    /// While typing, drags select text instead of scrubbing.
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        notePress(event)
        return press?.allowsScrub ?? true
    }

    override func mouseDown(with event: NSEvent) {
        notePress(event)
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            // Remember which click focused the field (nil for Tab or code).
            let event = NSApp.currentEvent
            focusEventNumber = event?.type == .leftMouseDown ? event?.eventNumber : nil
            onFocusChange?(true)
        }
        return became
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }


    @objc private func handlePan(_ gesture: NSPanGestureRecognizer) {
        let range = MarkdownStyleSheet.fontSizeRange
        switch gesture.state {
        case .began:
            // End any typing first, so a typed size commits before the scrub
            // snapshots the text it may later restore.
            window?.makeFirstResponder(nil)
            scrubStartedMixed = currentNumericValue == nil
            // A mixed selection starts from its first run's size.
            let start = scrubbing?.began() ?? currentNumericValue ?? 12
            scrubStartValue = min(max(start, range.lowerBound), range.upperBound)
            lastCommittedStep = scrubStartValue
            scrubDidStep = false
            isScrubbing = true
            NSCursor.resizeLeftRight.push()

        case .changed:
            guard isScrubbing else { return }
            let dx = gesture.translation(in: self).x
            let step = (dx / 4).rounded()
            let next = min(max(scrubStartValue + step, range.lowerBound), range.upperBound)
            if next != lastCommittedStep {
                lastCommittedStep = next
                scrubDidStep = true
                stringValue = PagesFontSizeField.format(next)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                scrubbing?.changed(next)
            }

        case .ended, .cancelled, .failed:
            guard isScrubbing else { return }
            isScrubbing = false
            NSCursor.pop()
            // Returning to a uniform start size is no change; a mixed
            // selection scrubbed back to its first size was still flattened.
            let changed = scrubDidStep && (lastCommittedStep != scrubStartValue || scrubStartedMixed)
            // A restore changes the session's size, which refreshes the text.
            scrubbing?.ended(gesture.state == .ended && changed ? lastCommittedStep : nil)

        default:
            break
        }
    }
}
