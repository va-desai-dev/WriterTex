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
                Divider()
            }
            VStack(spacing: 12) {
                alignmentRow
                indentPicker
                ListKindPicker(session: editor)
                Divider()
            }
            VStack(spacing: 12) {
                SelectionColorPicker(
                    session: editor,
                    roleColor: styleSheet.color(of: editor.selectedStyle ?? .body)
                )
                colorPicker("Page Color", selection: binding(\.page), automatic: ManuscriptPalette.defaultPage)
                Divider()
            }
        }
        .foregroundStyle(Color.foreground)
        .listStyle(.sidebar)
        .dynamicTypeSize(.medium)
        .scrollContentBackground(.hidden)
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.researchAndEditor(.editor3))
                .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.researchAndEditor(.editor2))
                .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.researchAndEditor(.editor1))
                .frame(maxWidth: .infinity)
        }
        .safeAreaBarOrInset(edge: .top) {
                PaneBar(showsDivider: true) {
                    ParagraphStylePickerView(session: editor)
            }
        }
    }

    @ViewBuilder private var indentPicker: some View {
        HStack(spacing: 0) {
            indentButton(.outdent)
            Divider()
            indentButton(.indent)
        }
        .buttonStyle(.inspectorButton(size: .large, pad: .vertical))
    }

    private func indentButton(_ action: EditorAction) -> some View {
        EditorActionView(action, session: editor) {
            EditorCommandLabel(title: action.title, symbol: action.symbol)
                .labelStyle(.iconOnly)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
    }

    @ViewBuilder
    private func colorPicker(_ label: LocalizedStringKey, selection: Binding<NSColor?>, automatic: NSColor) -> some View {
        HStack {
            Text(label)
                .font(.headline)
                .fontWeight(.semibold)
            Spacer()
            TextColorPicker(
                color: selection,
                automaticColor: automatic,
                labelStyle: .capsule
            )
            .labelsHidden()
            .help(label)
        }
    }

    private var alignmentRow: some View {
        HStack(spacing: 0) {
            InspectorSegments(toggles: EditorToggle.paragraphAlignments, session: editor)
                .toggleStyle(.inspectorSegment)
        }
        .inspectorControlStyle(size: .large, pad: .vertical)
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
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.inspectorButton(size: .large))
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

    /// A saved page color; nil is Automatic, the paper's own.
    private func binding(_ slot: WritableKeyPath<PageColors, String?>) -> Binding<NSColor?> {
        Binding {
            session.editor.pageColors[keyPath: slot].flatMap { NSColor.sRGB(colorCode: $0) }
        } set: { newValue in
            var colors = session.editor.pageColors
            colors[keyPath: slot] = newValue?.sRGBColorCode
            session.editor.setPageColors(colors, undoManager: undoManager)
        }
    }
}

/// The selection's own text color, drawn over its role's color the way a
/// highlight is drawn over the page. Saved with the manuscript.
struct SelectionColorPicker: View {
    let session: EditorSession
    /// Automatic: the selection's role color, drawn when it has none of its own.
    let roleColor: NSColor

    var body: some View {
        HStack {
            Text("Font Color")
                .font(.headline)
                .fontWeight(.semibold)
            Spacer()
            TextColorPicker(
                color: selection,
                automaticColor: roleColor,
                labelStyle: .capsule,
                selectedMultiple: session.selectionMixesColors
            )
            .labelsHidden()
            .help("Font Color")
        }
        .disabled(!session.hasManuscriptEditor)
    }

    /// Nil is Automatic: no color stored on the text.
    private var selection: Binding<NSColor?> {
        Binding {
            session.selectedTextColor.flatMap { NSColor.sRGB(colorCode: $0) }
        } set: { newValue in
            session.setTextColor(newValue?.sRGBColorCode)
        }
    }
}


struct InlineStylePicker: View {
    let session: EditorSession

    /// Each inline style, in the order the label names them.
    private static let named: [(style: MarkdownInlineStyle, name: String, icon: String)] = [
        (.strong, String(localized: "Bold", comment: "Inline style."), "bold"),
        (.emphasis, String(localized: "Italic", comment: "Inline style."), "italic"),
        (.underline, String(localized: "Underline", comment: "Inline style."), "underline"),
        (.strikethrough, String(localized: "Strikethrough", comment: "Inline style."), "strikethrough"),
        (.code, String(localized: "Inline Code", comment: "Inline style."), "chevron.left.forwardslash.chevron.right"),
        (.superScript, String(localized: "Superscript", comment: "Inline style."), "textformat.superscript"),
        (.subScript, String(localized: "Subscript", comment: "Inline style."), "textformat.subscript"),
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
            ForEach(
                [MarkdownInlineStyle.strong, .emphasis, .underline, .strikethrough, .code, .superScript, .subScript].map(
                    EditorToggle.inline
                )
            ) {
                EditorToggleView($0, session: session)
            }
            .labelStyle(.titleAndIcon)
        } label: {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: inlineIcon)
                        .frame(maxWidth: 18, maxHeight: 18)
                    Text(inlineName)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.inspectorButton(size: .large))
    }
}


/// Highlight on or off, with swatches for the selected text's highlight color.
struct HighlightToggle: View {
    let session: EditorSession
    @State private var showingHighlightPopover = false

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
            EditorToggleView(.inline(.highlight), session: session) {
                Label("Highlight", systemImage: "highlighter")
                    .foregroundStyle(isHighlighted ? activeHighlightColor : Color.foreground)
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
                    .foregroundStyle(Color.secondary)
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
                    .foregroundStyle(Color.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Remove Highlight")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct ListKindPicker: View {
    let session: EditorSession

    var body: some View {
        Menu {
            ListStyleToggles(session: session)
        } label: {
            HStack {
                Group {
                    if let kind = session.selectedListKind {
                        switch kind {
                            case .bulleted: Text("• \(kind.title)")
                            case .dashed: Text("– \(kind.title)")
                            case .numbered: Text("1. \(kind.title)")
                        }
                    } else {
                        Text("No List")
                    }
                }
                .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.inspectorButton(size: .large))
        .help("List Kinds")
    }
}



/// The family the selection is set in, saved with the manuscript. Export keeps
/// it only when the export sheet says to; the manuals set their own type.
struct InBodyWordFontMenu: View {
    let session: EditorSession

    var body: some View {
        // nil from the menu is its Style Font item: drop the selection's own family.
        AppKitFontMenuButton(
            selectedFamily: ownFamily,
            styleDefaultFamily: defaultFamily,
            mixesFonts: session.selectionMixesFonts,
            monoOnly: isCode,
            isGlass: false
        ) { setFamily($0) }
        .disabled(!session.hasManuscriptEditor)
    }

    /// Code (inline or a block) is set from its own family, so the menu reads
    /// and writes that one instead of the prose font.
    private var isCode: Bool {
        session.selectedInlineStyle.contains(.code) || session.isCodeBlock
    }

    /// The selection's own family; nil when it follows its default.
    private var ownFamily: String? {
        isCode ? session.selectedMonoFontFamily : session.selectedFontFamily
    }

    /// What the selection follows without one: its style's font, but for code
    /// only the Code Block style's, then the manuscript's mono font.
    private var defaultFamily: String? {
        guard isCode else { return session.selectedStyleFontFamily ?? session.documentFontFamily }
        return (session.isCodeBlock ? session.selectedStyleFontFamily : nil) ?? session.documentMonoFontFamily
    }

    private func setFamily(_ family: String?) {
        if isCode { session.setMonoFontFamily(family) } else { session.setFontFamily(family) }
    }
}
