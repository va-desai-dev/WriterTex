//
//  StylingInspector.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/28/26.
//

import SwiftUI
import AppKit

struct StylingInspector: View {
    let undoManager: UndoManager?
    let session: ManuscriptSession
    let editor: EditorSession


    var body: some View {
        List {
            VStack(spacing: 12) {
                InBodyWordFontMenu(session: editor)
                HStack {
                    InlineStylePicker(session: editor)
                    FontSizeField(session: editor)
                }
                AlignmentPicker(session: editor)
            }
            VStack(spacing: 12) {
                Divider()
                SelectionColorPicker(
                    session: editor,
                    roleColor: styleSheet.color(of: editor.selectedStyle ?? .body)
                )
                Divider()
            }
            VStack(spacing: 12) {
                let palette = ManuscriptPalette.paper(session.editor.pageColors)
                colorPicker("Page Background", selection: binding(\.page, showing: palette.page), supportsOpacity: false)
            }
            .frame(alignment: .center)
            .contextMenu {
                Button("Use Default Page Color") {
                    session.editor.setPageColors(PageColors(), undoManager: undoManager)
                }
                .disabled(session.editor.pageColors.isEmpty)
            }
        }
        .listStyle(.sidebar)
        .dynamicTypeSize(.medium)
        .scrollContentBackground(.hidden)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar {
                VStack {
                    ParagraphTypeStyles(session: editor)
                    Divider()
                }
            }
        }
    }
    @ViewBuilder
    private func colorPicker(_ label: String, selection: Binding<Color>, supportsOpacity: Bool) -> some View {
        HStack {
            Text(label)
                .font(.headline)
                .fontWeight(.semibold)
            Spacer()
            ColorPicker(label, selection: selection, supportsOpacity: supportsOpacity)
                .help(label)
                .labelsHidden()
        }
    }

    /// The document's sheet, for the colors its styles draw in.
    private var styleSheet: MarkdownStyleSheet {
        MarkdownStyleSheet.editor(.paper(session.editor.pageColors), styles: session.editor.styles)
    }

    private func binding(_ slot: WritableKeyPath<PageColors, String?>, showing color: NSColor) -> Binding<Color> {
        Binding {
            Color(nsColor: color)
        } set: { newValue in
            var colors = session.editor.pageColors
            colors[keyPath: slot] = NSColor(newValue).sRGBColorCode
            session.editor.setPageColors(colors, undoManager: undoManager)
        }
    }
}

/// The selection's own text color, drawn over its role's color the way a
/// highlight is drawn over the page. Saved with the manuscript.
struct SelectionColorPicker: View {
    let session: EditorSession
    /// Shown while the selection keeps its role's color.
    let roleColor: NSColor

    var body: some View {
        HStack {
            if session.selectionMixesColors {
                Text("Multiple Colors")
                    .foregroundStyle(.secondary)
            }
            Group {
                Text("Font Color")
                    .font(.headline)
                    .fontWeight(.semibold)
                Spacer()
                TextColorPicker(selectedColor: selection)
                    .labelsHidden()
                    .help("Font Color")
            }
        }
        .disabled(!session.hasManuscriptEditor)
    }

    private var selection: Binding<NSColor> {
        Binding {
            let chosen = session.selectedTextColor.flatMap { NSColor.sRGB(colorCode: $0) }
            return chosen ?? roleColor
        } set: { newValue in
            session.setTextColor(newValue.sRGBColorCode)
        }
    }
}

struct InlineStylePicker: View {
    let session: EditorSession

    private func inlineBinding(for inline: MarkdownInlineStyle) -> Binding<Bool> {
        Binding(
            get: { session.selectedInlineStyle.contains(inline) },
            set: { session.setInlineStyle(inline, enabled: $0) }
        )
    }

    /// Each inline style, in the order the label names them.
    private static let named: [(style: MarkdownInlineStyle, name: String, icon: String)] = [
        (.strong, String(localized: "Bold", comment: "Inline style."), "bold"),
        (.emphasis, String(localized: "Italic", comment: "Inline style."), "italic"),
        (.strikethrough, String(localized: "Strikethrough", comment: "Inline style."), "strikethrough"),
        (.highlight, String(localized: "Highlight", comment: "Inline style."), "highlighter"),
        (.code, String(localized: "Inline Code", comment: "Inline style."), "chevron.left.forwardslash.chevron.right"),
    ]

    /// How the selection looks: its own inline styles and those its paragraph
    /// style applies, so a heading reads as bold.
    private var shown: [(style: MarkdownInlineStyle, name: String, icon: String)] {
        let effective = session.selectedInlineStyle
        return Self.named.filter { effective.contains($0.style) }
    }

    private var inlineIcon: String {
        switch shown.count {
        case 0: "character"
        case 1: shown[0].icon
        default: "textformat"
        }
    }

    private var inlineName: String {
        shown.isEmpty ? String(localized: "Regular", comment: "No inline style.")
            : shown.map(\.name).joined(separator: ", ")
    }


    var body: some View {
        Menu {
            Toggle(isOn: inlineBinding(for: .strong)) {
                Label("Bold", systemImage: "bold")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.strong) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.strong) ? Color.accentColor
                        : Color.foreground)
            }
            .toggleStyle(.button)
            .help("Bold (⌘B)")

            Toggle(isOn: inlineBinding(for: .emphasis)) {
                Label("Italics", systemImage: "italic")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.emphasis) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.emphasis) ? Color.accentColor
                        : Color.foreground)
            }
            .toggleStyle(.button)
            .help("Italic (⌘I)")

            Toggle(isOn: inlineBinding(for: .strikethrough)) {
                Label("Strikethrough", systemImage: "strikethrough")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.strikethrough) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.strikethrough) ? Color.accentColor
                        : Color.foreground)
            }
            .toggleStyle(.button)
            .help("Strikethrough")
            Toggle(isOn: inlineBinding(for: .highlight)) {
                Label("Highlight", systemImage: "highlighter")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.highlight) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.highlight) ? Color.accentColor
                        : Color.foreground)
            }
            .toggleStyle(.button)
            .help("Highlight")

            Toggle(isOn: inlineBinding(for: .code)) {
                Label("Inline Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.code) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.code) ? Color.accentColor
                        : Color.foreground)
            }
            .toggleStyle(.button)
            .help("Inline Code")
        } label: {
            HStack {
                Label(inlineName, systemImage: inlineIcon)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }
}

struct AlignmentPicker: View {
    let session: EditorSession

    private func alignmentBinding(for alignment: NSTextAlignment) -> Binding<Bool> {
        Binding(
            get: { session.paragraphAlignment == alignment },
            set: { isOn in
                if isOn { session.alignParagraph(alignment) }
            }
        )
    }

    private var alignmentImage: String {
        switch session.paragraphAlignment {
            case .left: "text.alignleft"
            case .right: "text.alignright"
            case .center: "text.aligncenter"
            case .justified: "text.justify"
            default: "text.alignleft"
        }
    }


    var body: some View {
        HStack(spacing: 0) {
            Toggle(isOn: alignmentBinding(for: .left)) {
                Label("Align Left", systemImage: "text.alignleft")
                    .fontWeight(
                        session.paragraphAlignment == .left ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.paragraphAlignment == .left ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            Divider()
            Toggle(isOn: alignmentBinding(for: .center)) {
                Label("Align Center", systemImage: "text.aligncenter")
                    .fontWeight(
                        session.paragraphAlignment == .center ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.paragraphAlignment == .center ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            Divider()

            Toggle(isOn: alignmentBinding(for: .right)) {
                Label("Align Right", systemImage: "text.alignright")
                    .fontWeight(
                        session.paragraphAlignment == .right ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.paragraphAlignment == .right ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }

            .toggleStyle(.button)
            .buttonStyle(.plain)
            Divider()

            Toggle(isOn: alignmentBinding(for: .justified)) {
                Label("Justify Text", systemImage: "text.justify")
                    .fontWeight(
                        session.paragraphAlignment == .justified ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.paragraphAlignment == .justified ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }

            .toggleStyle(.button)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
    }
}


struct ParagraphTypeStyles: View {
    let session: EditorSession
    private let style = MarkdownStyleSheet(theme: .screen, manuscript: .screen, medium: .editor)
    private static let families = NSFontManager.shared.availableFontFamilies

    private func blockQuoteBarImage() -> NSImage {
        let size = NSSize(width: 6, height: 14)
        let image = NSImage(size: size, flipped: false) { _ in
            let barRect = NSRect(x: 1, y: 1, width: 2.5, height: 12)
            let path = NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25)
            NSColor.secondaryLabelColor.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true // Adapts automatically to Light Mode, Dark Mode, and menu hover highlight
        return image
    }

    var body: some View {
        Menu {
            ForEach(1...6, id: \.self) { level in
                Toggle(isOn: Binding(
                    get: { !session.isBlockQuote && session.selectedListKind == nil && session.selectedHeadingLevel == level },
                    set: { isOn in
                        session.setHeadingLevel(isOn ? level : 0)
                    }
                )) {
                    Text("Heading \(level)")
                }
                .disabled(!session.canSetHeadingLevel)
            }
            Toggle("Body", isOn: Binding(
                get: { !session.isBlockQuote && !session.selectionContainsList && session.selectedHeadingLevel == 0 },
                set: { _ in
                    session.setBodyStyle()
                }
            ))
            .disabled(!session.canSetHeadingLevel && !(session.selectionContainsList && session.canSetListKind))
            Divider()
            Toggle(isOn: Binding(get: { session.isBlockQuote }, set: { session.setBlockQuote($0) })) {
                Label {
                    Text("Block Quote")
                } icon: {
                    Image(nsImage: blockQuoteBarImage())
                        .foregroundStyle(Color.secondary)
                }
                .labelStyle(.titleAndIcon)
            }
            .disabled(!session.canSetBlockQuote)
            Divider()
            // Unchecking the current list style turns it back into body text.
            ForEach(MarkdownListKind.allCases, id: \.self) { kind in
                Toggle(isOn: Binding(get: {
                    session.selectedListKind == kind
                }, set: { _ in
                    session.setListKind(kind)
                })) {
                    switch kind {
                        case .bulleted: Text("• \(kind.title)")
                        case .dashed: Text("– \(kind.title)")
                        case .numbered: Text("1. \(kind.title)")
                    }
                }
            }
            .disabled(!session.canSetListKind)
            if session.selectionModifiesStyle {
                Divider()
                Button("Update Style to Match Selection") { session.updateStyleFromSelection() }
                    .disabled(session.selectedStyle == nil || !session.canUpdateStyleFromSelection)
                Button("Revert to Style") { session.revertToStyle() }
            }
        } label: {
            HStack {
                // A `*` marks a selection that overrides its style.
                Text((session.isBlockQuote ? "Block Quote" : session.selectedListKind?.title
                     ?? session.selectedHeadingLevel.map { $0 == 0 ? "Body" : "Heading \($0)" } ?? "Mixed")
                     + (session.selectionModifiesStyle ? "*" : ""))
                .foregroundStyle(Color(style.theme.bodyText))
                .font(Font(stylePickerFont))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
                    .foregroundStyle(.black)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .frame(height: 45)
            .background(.white)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help("Paragraph Style")
    }

    private var stylePickerFont: NSFont {
        let headinglevel = session.selectedHeadingLevel
        if let headinglevel {
            let nsFont = style.font(for: [.markdownHeading: headinglevel])
            return nsFont
        }
        return NSFont.systemFont(ofSize: 14)
    }
}

/// The family the selection is set in, saved with the manuscript. Export keeps
/// it only when the export sheet says to; the manuals set their own type.
struct InBodyWordFontMenu: View {
    let session: EditorSession
    private static let families = NSFontManager.shared.availableFontFamilies

    var body: some View {
        Menu {
            // Following the style: its font, or the system font when it sets none.
            Toggle(
                session.selectedStyleFontFamily.map {
                    String(localized: "Style Font (\($0))", comment: "Follow the paragraph style's font, named.")
                } ?? String(localized: "System Font", comment: "The system font."),
                isOn: Binding(
                    get: { !session.selectionMixesFonts && session.selectedFontFamily == nil },
                    set: { if $0 { session.setFontFamily(nil) } }
                )
            )

            Divider()

            ForEach(Self.families, id: \.self) { family in
                Toggle(
                    family,
                    isOn: Binding(
                        get: { !session.selectionMixesFonts && session.selectedFontFamily == family },
                        set: { if $0 { session.setFontFamily(family) } }
                    )
                )
            }
        } label: {
            HStack {
                Text(
                    session.selectionMixesFonts
                    ? String(localized: "Multiple Fonts", comment: "The selection is set in more than one font.")
                    : displayedFamily ?? String(localized: "System Font", comment: "The system font.")
                )
                .font(
                    .custom(displayedFamily ?? "System", size: 14)
                )
                .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .disabled(!session.hasManuscriptEditor)
    }

    /// The family the selection is drawn in: its own, else its style's.
    private var displayedFamily: String? {
        session.selectedFontFamily ?? session.selectedStyleFontFamily
    }
}
