//
//  SelectionFormattingStrip.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//

import SwiftUI

struct SelectionFormattingStrip: View {
    let onBold: () -> Void
    let onItalic: () -> Void
    let onStrikethrough: () -> Void
    let onCode: () -> Void
    let onSuper: () -> Void
    let onSub: () -> Void
    /// Nil is Automatic: the text keeps its role's color.
    @Binding var selectedTextColor: NSColor?
    let automaticTextColor: NSColor
    let onAddComment: () -> Void
    let isOn: (MarkdownInlineStyle) -> Bool

    var body: some View {
        DynamicLiquidGlassStrip {
            stripButton("Bold", symbol: "bold", action: onBold, isOn: isOn(.strong))
            stripButton("Italic", symbol: "italic", action: onItalic, isOn: isOn(.emphasis))
            stripButton(
                "Strikethrough",
                symbol: "strikethrough",
                action: onStrikethrough,
                isOn: isOn(.strikethrough)
            )
            stripButton(
                "Code",
                symbol: "chevron.left.forwardslash.chevron.right",
                action: onCode,
                isOn: isOn(.code)
            )
            stripButton(
                "Subscript",
                symbol: "textformat.subscript",
                action: onSub,
                isOn: isOn(.subScript)
            )
            stripButton(
                "Superscript",
                symbol: "textformat.superscript",
                action: onSuper,
                isOn: isOn(.superScript)
            )
            TextColorPicker(color: $selectedTextColor, automaticColor: automaticTextColor, labelStyle: .circle)
                .help("Text Color")
                .accessibilityLabel("Text Color")
            stripButton("Add Comment", symbol: "plus.bubble.fill", action: onAddComment, isOn: false)
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }

    private func stripButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void, isOn: Bool) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .fontWeight(.semibold)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
                .foregroundStyle(isOn ? AppTheme.shared.accent : AppTheme.shared.foreground)
        }
        .buttonStyle(.glassSegment)
        .help(title)
        .accessibilityLabel(title)
    }
}

@MainActor
final class SelectionToolbarController {
    private var popover: NSPopover?
    private weak var anchoredTextView: NSTextView?
    /// Dismissal and scroll-tracking observers for `anchoredTextView`.
    private var observers: [NSObjectProtocol] = []

    /// Shows, re-anchors, or hides the strip for the text view's selection.
    /// The actions shouldn't capture the text view or its owner strongly: the
    /// popover keeps them for as long as this controller lives.
    func update(
        for textView: NSTextView,
        selectedTextColor: Binding<NSColor?>,
        automaticTextColor: NSColor,
        onBold: @escaping () -> Void,
        onItalic: @escaping () -> Void,
        onStrikethrough: @escaping () -> Void,
        onCode: @escaping () -> Void,
        onSuper: @escaping () -> Void,
        onSub: @escaping () -> Void,
        onAddComment: @escaping () -> Void,
        isOn: @escaping (MarkdownInlineStyle) -> Bool
    ) {
        guard isEditorFocused(textView), let localRect = anchorRect(in: textView) else {
            hide()
            return
        }

        let pop = ensurePopover(
            selectedTextColor: selectedTextColor,
            automaticTextColor: automaticTextColor,
            onBold: onBold,
            onItalic: onItalic,
            onStrikethrough: onStrikethrough,
            onCode: onCode,
            onSuper: onSuper,
            onSub: onSub,
            onAddComment: onAddComment, isOn: isOn
        )

        installObservers(for: textView)

        if pop.isShown {
            pop.positioningRect = localRect
        } else {
            pop.appearance = textView.interfaceAppearance
            pop.show(relativeTo: localRect, of: textView, preferredEdge: .minY)
        }
    }

    func hide() {
        removeObservers()
        anchoredTextView = nil
        popover?.close()
    }

    /// Whether the editor still has the user's attention: its window is key with
    /// the text view focused, or the key window is the strip itself or a popover
    /// opened from it (the color swatches), so using the strip doesn't dismiss it.
    private func isEditorFocused(_ textView: NSTextView) -> Bool {
        guard let window = textView.window, window.firstResponder === textView,
              let keyWindow = NSApp.keyWindow else { return false }
        if keyWindow === window { return true }
        guard let stripWindow = popover?.contentViewController?.view.window else { return false }
        var candidate: NSWindow? = keyWindow
        while let current = candidate {
            if current === stripWindow { return true }
            candidate = current.parent
        }
        return false
    }

    /// The selection's first-line rect in the text view's coordinates, or nil
    /// when the strip shouldn't show for it.
    private func anchorRect(in textView: NSTextView) -> NSRect? {
        let range = textView.selectedRange()
        guard range.length > 0,
              let window = textView.window,
              let storage = textView.textStorage,
              NSMaxRange(range) <= storage.length else { return nil }

        // Ignore blank lines / whitespace-only selections
        let selectedText = (storage.string as NSString).substring(with: range)
        guard !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // Do not overlap citation markers
        guard ManuscriptCitations.linkRange(in: storage, at: range.location) == nil else { return nil }

        // Convert selection screen rect into textView's local coordinates
        var actualRange = NSRange()
        let screenRect = textView.firstRect(forCharacterRange: range, actualRange: &actualRange)
        guard screenRect != .zero else { return nil }
        let localRect = textView.convert(window.convertFromScreen(screenRect), from: nil)

        // Hide if the selection has scrolled completely outside the visible scroll viewport
        guard textView.visibleRect.intersects(localRect) else { return nil }
        return localRect
    }

    private func installObservers(for textView: NSTextView) {
        guard anchoredTextView !== textView || observers.isEmpty, let window = textView.window else { return }
        removeObservers()
        anchoredTextView = textView
        let center = NotificationCenter.default

        // 1. Key status moved away (sheets, alerts, other windows, other apps).
        //    Checked on the next pass, once the new key window is known, so
        //    clicking into the strip itself doesn't count.
        observers.append(center.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.hideUnlessFocused() }
        })

        // 2. Any menu opens (menu bar or a right-click context menu)
        observers.append(center.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })

        // 3. Focus left the text view (sidebar, inspector, toolbar, comment popover)
        observers.append(center.addObserver(
            forName: NSWindow.didUpdateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.popover?.isShown == true else { return }
                self.hideUnlessFocused()
            }
        })

        // 4. Scrolling: follow the selection, or hide once it leaves the viewport
        if let clipView = textView.enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            observers.append(center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reposition() }
            })
        }
    }

    private func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    private func hideUnlessFocused() {
        if let textView = anchoredTextView, isEditorFocused(textView) { return }
        hide()
    }

    /// Re-anchors after a scroll, or hides once the selection leaves the viewport.
    private func reposition() {
        guard let textView = anchoredTextView, let popover, popover.isShown,
              let localRect = anchorRect(in: textView) else {
            hide()
            return
        }
        popover.positioningRect = localRect
    }

    private func ensurePopover(
        selectedTextColor: Binding<NSColor?>,
        automaticTextColor: NSColor,
        onBold: @escaping () -> Void,
        onItalic: @escaping () -> Void,
        onStrikethrough: @escaping () -> Void,
        onCode: @escaping () -> Void,
        onSuper: @escaping () -> Void,
        onSub: @escaping () -> Void,
        onAddComment: @escaping () -> Void,
        isOn: @escaping (MarkdownInlineStyle) -> Bool
    ) -> NSPopover {
        if let existing = popover {
            if let hosting = existing.contentViewController as? NSHostingController<SelectionFormattingStrip> {
                hosting.rootView = SelectionFormattingStrip(
                    onBold: onBold,
                    onItalic: onItalic,
                    onStrikethrough: onStrikethrough,
                    onCode: onCode,
                    onSuper: onSuper,
                    onSub: onSub,
                    selectedTextColor: selectedTextColor,
                    automaticTextColor: automaticTextColor,
                    onAddComment: onAddComment, isOn: isOn
                )
            }
            return existing
        }

        let strip = SelectionFormattingStrip(
            onBold: onBold,
            onItalic: onItalic,
            onStrikethrough: onStrikethrough,
            onCode: onCode,
            onSuper: onSuper,
            onSub: onSub,
            selectedTextColor: selectedTextColor,
            automaticTextColor: automaticTextColor,
            onAddComment: onAddComment, isOn: isOn
        )
        let hosting = NSHostingController(rootView: strip)
        hosting.view.layoutSubtreeIfNeeded()
        hosting.preferredContentSize = hosting.view.fittingSize

        let pop = NSPopover()
        pop.behavior = .semitransient
        pop.animates = false
        pop.contentViewController = hosting

        self.popover = pop
        return pop
    }
}

