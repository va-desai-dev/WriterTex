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
                HStack {
                    textCaseMenu
                    HighlightToggle(session: editor)
                }
                .frame(maxWidth: .infinity)
                HStack {
                    AlignmentPicker(session: editor)
                    InlineStylePicker(session: editor).baselineToggle
                }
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
                    var colors = session.editor.pageColors
                    colors.page = nil
                    session.editor.setPageColors(colors, undoManager: undoManager)
                }
                .disabled(session.editor.pageColors.page == nil)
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
    private func colorPicker(_ label: LocalizedStringKey, selection: Binding<Color>, supportsOpacity: Bool) -> some View {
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

    @ViewBuilder
    private var textCaseMenu: some View {
        let textCases = ManuscriptStyle.Capitalization.allCases
        Menu {
            ForEach(textCases.lazy, id: \.rawValue) { c in
                Toggle(c.label, isOn: caseBinding(for: c))
            }
        } label: {
            HStack {
                if let cap = editor.selectedCapitalization {
                    Text(cap.label)
                        .lineLimit(1)
                } else {
                    Text("Multiple")
                        .lineLimit(1)
                }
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
    }

    private func caseBinding(for textCase: ManuscriptStyle.Capitalization) -> Binding<Bool> {
        Binding(
            get: {
                editor.selectedCapitalization == textCase
            },
            set: { isOn in
                editor.setCapitalization(isOn ? textCase : .asTyped)
            }
        )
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
                TextColorPicker(selectedColor: selection, labelStyle: .capsule)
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
        (.underline, String(localized: "Underline", comment: "Inline style."), "underline"),
        (.strikethrough, String(localized: "Strikethrough", comment: "Inline style."), "strikethrough"),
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


    @ViewBuilder
    var baselineToggle: some View {
        HStack(alignment: .center, spacing: 0) {
            Toggle(isOn: inlineBinding(for: .subScript)) {
                Label("Subscript", systemImage: "textformat.subscript")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.subScript) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.subScript) ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 10)
                    .frame(width: 32)
                    .contentShape(.rect)
            }
            .toggleStyle(.button)
            .help("Subscript")
            .buttonStyle(.plain)
            Divider()
            Toggle(isOn: inlineBinding(for: .superScript)) {
                Label("Superscript", systemImage: "textformat.superscript")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.superScript) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.superScript) ? Color.accentColor
                        : Color.foreground)
                    .labelStyle(.iconOnly)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 10)
                    .frame(width: 32)
                    .contentShape(.rect)
            }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            .help("Superscript")
        }
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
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
            .labelStyle(.titleAndIcon)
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
            .labelStyle(.titleAndIcon)
            .toggleStyle(.button)
            .help("Italic (⌘I)")
            Toggle(isOn: inlineBinding(for: .underline)) {
                Label("Underline", systemImage: "underline")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.underline) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.underline) ? Color.accentColor
                        : Color.foreground)
            }
            .labelStyle(.titleAndIcon)
            .toggleStyle(.button)
            .help("Underline")

            Toggle(isOn: inlineBinding(for: .strikethrough)) {
                Label("Strikethrough", systemImage: "strikethrough")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.strikethrough) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.strikethrough) ? Color.accentColor
                        : Color.foreground)
            }
            .labelStyle(.titleAndIcon)
            .toggleStyle(.button)
            .help("Strikethrough")

            Toggle(isOn: inlineBinding(for: .code)) {
                Label("Inline Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    .fontWeight(
                        session.selectedInlineStyle.contains(.code) ? .bold
                        : .regular)
                    .foregroundStyle(
                        session.selectedInlineStyle.contains(.code) ? Color.accentColor
                        : Color.foreground)
            }
            .labelStyle(.titleAndIcon)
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


/// Highlight on or off, with swatches for the selected text's highlight color.
struct HighlightToggle: View {
    let session: EditorSession
    @State private var showingHighlightPopover = false

    private func inlineBinding(for inline: MarkdownInlineStyle) -> Binding<Bool> {
        Binding(
            get: { session.selectedInlineStyle.contains(inline) },
            set: { session.setInlineStyle(inline, enabled: $0) }
        )
    }

    /// The selection's ink, or the last chosen ink when highlighting is off.
    private var activeHighlightColor: Color {
        let fill = (session.selectedHighlightColor ?? session.preferredHighlightColor)
            .flatMap { NSColor.sRGB(colorCode: $0) } ?? AppTheme.highlightColor
        return Color(nsColor: fill.withAlphaComponent(1))
    }

    var body: some View {
        let isHighlighted = session.selectedInlineStyle.contains(.highlight)

        HStack(spacing: 0) {
            // 1. Primary action: toggles highlight on/off using the active swatch color
            Toggle(isOn: inlineBinding(for: .highlight)) {
                Label("Highlight", systemImage: "highlighter")
                    .foregroundStyle(isHighlighted ? activeHighlightColor : Color.primary)
                    .padding(.leading, 10)
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)
            }
            .labelStyle(.iconOnly)
            .toggleStyle(.button)
            .buttonStyle(.plain)

            Divider()
                .frame(height: 14)

            // 2. Chevron trigger: opens the Apple Notes-style color swatch popover
            Button {
                showingHighlightPopover.toggle()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingHighlightPopover, arrowEdge: .bottom) {
                highlightColorPopover
            }
        }
        .background(.regularMaterial)
        .background(isHighlighted ? activeHighlightColor.opacity(0.25) : Color.clear)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .help("Highlight")
    }

    @ViewBuilder private var highlightColorPopover: some View {
        HStack(spacing: 10) {
            ForEach(ManuscriptPalette.HighlightSwatch.highlightSwatches) { swatch in
                let swiftUIColor = Color(nsColor: swatch.nsColor)

                let isSelected = session.selectedHighlightColor == swatch.fill.sRGBColorCode

                Button {
                    session.toggleHighlight(swatch)
                    showingHighlightPopover = false
                } label: {
                    Circle()
                        .fill(swiftUIColor.gradient)
                        .frame(width: 22, height: 22)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(.white, lineWidth: 2)
                                    .padding(2)
                            }
                        }
                        .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                }
                .buttonStyle(.plain)
                .help(swatch.name)
            }

            Divider()
                .frame(height: 18)

            // Remove highlight button
            Button {
                session.setInlineStyle(.highlight, enabled: false)
                showingHighlightPopover = false
            } label: {
                Image(systemName: "nosign")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Remove Highlight")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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
            .disabled(session.selectionInTable)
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
                    get: { !session.isBlockQuote && !session.isCodeBlock && session.selectedListKind == nil && session.selectedHeadingLevel == level },
                    set: { isOn in
                        session.setHeadingLevel(isOn ? level : 0)
                    }
                )) {
                    Text("Heading \(level)")
                }
                .disabled(!session.canSetHeadingLevel)
            }
            Toggle("Body", isOn: Binding(
                get: { !session.isBlockQuote && !session.isCodeBlock && !session.selectionContainsList && session.selectedHeadingLevel == 0 },
                set: { _ in
                    session.setBodyStyle()
                }
            ))
            .disabled(!session.canSetBodyStyle)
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
            Toggle(isOn: Binding(get: { session.isCodeBlock }, set: { session.setCodeBlock($0) })) {
                Text("Code Block").monospaced()
            }
            .disabled(!session.canSetCodeBlock)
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
                Text((session.isCodeBlock ? String(localized: "Code Block") : session.isBlockQuote ? String(localized: "Block Quote") : session.selectedListKind?.title
                     ?? session.selectedHeadingLevel.map { $0 == 0 ? String(localized: "Body") : String(localized: "Heading \($0)") } ?? String(localized: "Mixed"))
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
