//
//  SelectionFontSizePicker.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/28/26.
//

import AppKit
import SwiftUI

struct FontSizeField: View {
    let session: EditorSession

    var body: some View {
        HStack(spacing: 4) {
            PagesFontSizeComboBox(
                value: session.selectedFontSize,
                placeholder: session.selectedFontSize == nil ? String(localized: "Multiple") : "",
                onCommit: { newValue in
                    session.setFontSize(newValue)
                }
            )
            .foregroundStyle(Color.foreground)
            .frame(width: 68)

            Stepper(
                "",
                value: Binding(
                    get: { Double(session.selectedFontSize ?? session.selectedFontSize ?? 12) },
                    set: { session.setFontSize(CGFloat($0)) }
                ),
                in: 1...512,
                step: 1
            )
            .foregroundStyle(Color.foreground)
            .labelsHidden()
            .controlSize(.mini)
        }
        .contextMenu {
            Button("Use Style Font Size") {
                session.setFontSize(nil)
            }
        }
    }
}

private struct PagesFontSizeComboBox: NSViewRepresentable {
    let value: CGFloat?
    let placeholder: String
    let onCommit: (CGFloat) -> Void

    private static let presets: [CGFloat] = [9, 10, 11, 12, 13, 14, 18, 24, 36, 48, 64, 72, 96, 144]

    func makeCoordinator() -> Coordinator {
        Coordinator(presets: Self.presets, onCommit: onCommit)
    }

    func makeNSView(context: Context) -> NSComboBox {
        let combo = NSComboBox()
        combo.controlSize = .small
        combo.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        combo.alignment = .right
        combo.usesDataSource = false
        combo.completes = false
        combo.numberOfVisibleItems = 12
        combo.addItems(withObjectValues: Self.presets.map { Self.format($0) })
        combo.delegate = context.coordinator
        combo.placeholderString = placeholder
        combo.stringValue = value.map { Self.format($0) } ?? ""
        return combo
    }

    func updateNSView(_ combo: NSComboBox, context: Context) {
        context.coordinator.onCommit = onCommit
        combo.placeholderString = placeholder

        // Never overwrite while the user is actively typing or browsing the dropdown
        if context.coordinator.isEditing {
            return
        }


        let targetText = value.map { Self.format($0) } ?? ""
        if combo.stringValue != targetText {
            combo.stringValue = targetText
        }
    }

    static func format(_ v: CGFloat) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f pt", v)
            : String(format: "%.2f pt", v)
    }

    final class Coordinator: NSObject, NSComboBoxDelegate {
        let presets: [CGFloat]
        var onCommit: (CGFloat) -> Void
        var isEditing = false

        init(presets: [CGFloat], onCommit: @escaping (CGFloat) -> Void) {
            self.presets = presets
            self.onCommit = onCommit
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            isEditing = true
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            isEditing = false
            guard let combo = obj.object as? NSComboBox else { return }
            commitString(in: combo)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let combo = control as? NSComboBox else { return false }

            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                combo.window?.makeFirstResponder(nil)
                return true
            }

            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                isEditing = false
                combo.abortEditing()
                combo.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let combo = notification.object as? NSComboBox else { return }
            let idx = combo.indexOfSelectedItem
            guard idx >= 0, idx < presets.count else { return }

            let chosen = presets[idx]
            isEditing = false
            combo.stringValue = PagesFontSizeComboBox.format(chosen)
            onCommit(chosen)
        }

        private func commitString(in combo: NSComboBox) {
            let raw = combo.stringValue
                .replacingOccurrences(of: "pt", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let num = Double(raw), num >= 1, num <= 512 else { return }
            let clamped = CGFloat(num)
            combo.stringValue = PagesFontSizeComboBox.format(clamped)
            onCommit(clamped)
        }
    }
}
