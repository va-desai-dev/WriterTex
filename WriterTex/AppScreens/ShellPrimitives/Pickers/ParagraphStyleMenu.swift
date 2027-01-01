//
//  ParagraphStyleMenu.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/10/26.
//

import SwiftUI

/// One paragraph style as the picker previews it: drawn the way the
/// selection is when it's in this style, else as the document defines it.
struct ParagraphStyleItem: Identifiable, Equatable {
    let key: ParagraphStyleKey
    let font: NSFont
    let inline: MarkdownInlineStyle
    let textColor: NSColor
    let highlightColor: NSColor?
    let textCase: ManuscriptStyle.Capitalization

    var id: ParagraphStyleKey { key }

    /// The style's name, set in its own capitalization.
    var displayName: String {
        let name = key.title
        return switch textCase {
            case .asTyped: name
            case .upper: name.uppercased()
            case .lower: name.lowercased()
            case .title: name.capitalized
        }
    }

    /// Every paragraph style. The selection's own takes its attributes, each
    /// falling back to the style's where the selection doesn't set (or mixes) it.
    static func items(for session: EditorSession) -> [ParagraphStyleItem] {
        let sheet = MarkdownStyleSheet.editor(session.documentPalette, styles: session.documentStyles)
        return ParagraphStyleKey.allCases.map { key in
            key == session.selectedStyle ? selected(key, session: session, sheet: sheet) : defined(key, sheet: sheet)
        }
    }

    /// The selection's style as the selection draws it.
    static func current(for session: EditorSession) -> ParagraphStyleItem {
        let sheet = MarkdownStyleSheet.editor(session.documentPalette, styles: session.documentStyles)
        return selected(session.selectedStyle ?? .body, session: session, sheet: sheet)
    }

    /// The style as the document defines it.
    private static func defined(_ key: ParagraphStyleKey, sheet: MarkdownStyleSheet) -> ParagraphStyleItem {
        let own = sheet.styles[key]
        let traits = sheet.traits(of: key)
        return ParagraphStyleItem(
            key: key,
            font: font(family: defaultFamily(key, sheet: sheet), size: defaultSize(key, sheet: sheet), traits: traits),
            inline: traits,
            textColor: sheet.color(of: key),
            highlightColor: nil,
            textCase: own.capitalization ?? .asTyped
        )
    }

    /// The style as the selection draws it.
    private static func selected(_ key: ParagraphStyleKey, session: EditorSession, sheet: MarkdownStyleSheet) -> ParagraphStyleItem {
        let inline = session.selectedInlineStyle
        // Code reads its own family; prose its chosen one, then its style's.
        let isCode = key == .code || inline.contains(.code)
        let chosenFamily = session.selectionMixesFonts ? nil
        : isCode ? session.selectedMonoFontFamily : session.selectedFontFamily
        let color = session.selectionMixesColors ? nil : session.selectedTextColor.flatMap { NSColor.sRGB(colorCode: $0) }
        let highlight = inline.contains(.highlight)
        ? session.selectedHighlightColor.flatMap { NSColor.sRGB(colorCode: $0) } ?? sheet.theme.highlightColor
        : nil
        return ParagraphStyleItem(
            key: key,
            font: font(
                family: chosenFamily ?? defaultFamily(key, sheet: sheet),
                size: session.selectedFontSize ?? defaultSize(key, sheet: sheet),
                traits: inline
            ),
            inline: inline,
            textColor: color ?? sheet.color(of: key),
            highlightColor: highlight,
            textCase: session.selectedCapitalization ?? sheet.styles[key].capitalization ?? .asTyped
        )
    }

    private static func defaultFamily(_ key: ParagraphStyleKey, sheet: MarkdownStyleSheet) -> String? {
        sheet.styles[key].fontFamily ?? (key == .code ? sheet.manuscript.monoFontFamily : sheet.manuscript.fontFamily)
    }

    private static func defaultSize(_ key: ParagraphStyleKey, sheet: MarkdownStyleSheet) -> CGFloat {
        if let size = sheet.styles[key].fontSize, MarkdownStyleSheet.fontSizeRange.contains(size) { return size }
        return key == .code ? sheet.codeFont.pointSize : sheet.manuscript.level(key.level).size
    }

    /// A family no longer installed falls back to the system font, as in the editor.
    private static func font(family: String?, size: CGFloat, traits: MarkdownInlineStyle) -> NSFont {
        var mask: NSFontTraitMask = []
        if traits.contains(.strong) { mask.insert(.boldFontMask) }
        if traits.contains(.emphasis) { mask.insert(.italicFontMask) }
        let base = family.flatMap { NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: size) }
        ?? .systemFont(ofSize: size)
        return mask.isEmpty ? base : NSFontManager.shared.convert(base, toHaveTrait: mask)
    }
}

enum ParagraphMenuType: String, CaseIterable, Identifiable, Sendable {
    case plain, styled
    var id: String { self.rawValue }
}

private func blockQuoteBarImage() -> NSImage {
    let size = NSSize(width: 6, height: 14)
    let image = NSImage(size: size, flipped: false) { _ in
        let barRect = NSRect(x: 1, y: 1, width: 2.5, height: 12)
        let path = NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25)
        NSColor.secondaryLabelColor.setFill()
        path.fill()
        return true
    }
    image.isTemplate = true
    return image
}

struct ParagraphStylePickerView: View {
    let session: EditorSession
    var isPlain: Bool = false
    @State private var isPresented = false
    @AppStorage(.paperMode) private var paperMode: PaperMode

    /// The selection as it's drawn: its own attributes, then its style's.
    /// A mixed selection previews as Body.
    var style: ParagraphStyleItem { ParagraphStyleItem.current(for: session) }

    /// The selection's style name; a `*` marks a selection that overrides it.
    private var title: String {
        (session.selectedStyle?.title ?? String(localized: "Mixed")) + (session.selectionModifiesStyle ? "*" : "")
    }

    var body: some View {
        if isPlain { plain } else { styled }
    }

    @ViewBuilder
    private var plain: some View {
        Menu {
            ForEach(EditorToggle.headingStyles) { toggle in
                EditorToggleView(toggle, session: session)
                    .font(Font(style.font))
            }
            Divider()
            EditorToggleView(.blockQuote, session: session) {
                Label {
                    Text(EditorToggle.blockQuote.title)
                } icon: {
                    Image(nsImage: blockQuoteBarImage())
                        .foregroundStyle(Color.secondary)
                }
                .labelStyle(.titleAndIcon)
            }
            EditorToggleView(.codeBlock, session: session) {
                Text(EditorToggle.codeBlock.title)
                    .monospaced()
            }
            Divider()
            ListStyleToggles(session: session)
        } label: {
            Text(session.isCodeBlock ? String(localized: "Code Block") : session.isBlockQuote ? String(localized: "Block Quote") : session.selectedListKind?.title
                 ?? session.selectedHeadingLevel.map { $0 == 0 ? String(localized: "Body") : String(localized: "Heading \($0)") } ?? String(localized: "Mixed"))
        }
        .help("Paragraph Style")
    }

    @ViewBuilder
    private var styled: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(Color(session.documentPalette.bodyText))
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(
                        Color(session.documentPalette.page),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .font(.custom(style.font.fontName, size: style.font.pointSize))
                    .italic(style.inline.contains(.emphasis) ? true : false)
                    .bold(style.inline.contains(.strong) ? true : false)
                    .strikethrough(style.inline.contains(.strikethrough) ? true : false)
                    .underline(style.inline.contains(.underline) ? true : false)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
                    .foregroundStyle(.black)
            }
            .environment(\.colorScheme, paperMode == .dark ? .dark : .light)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .frame(height: 45)
            .background(.white)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Paragraph Style")
        .popover(isPresented: $isPresented, arrowEdge: .none) {
            // Built when shown, so the rows match the selection at that moment.
            ParagraphStylesPopoverContent(
                session: session,
                styles: ParagraphStyleItem.items(for: session),
                isPresented: $isPresented
            )
            .environment(\.colorScheme, paperMode == .dark ? .dark : .light)
            .frame(width: 280, height: 420)
        }
        .padding(.vertical, 6)
    }
}

struct ParagraphStylesPopoverContent: View {
    let session: EditorSession
    let styles: [ParagraphStyleItem]
    @Binding var isPresented: Bool

    var body: some View {
        // Scrollable Style Rows
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(styles) { style in
                    popoverParagraphyStylesRow(style)
                }
            }
        }
        .safeAreaBarOrInset(edge: .top, alignment: .leading) {
            PaneBar(showsDivider: true, alignment: .leading) {
                Text("Paragraph Styles")
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
        }
        .safeAreaBarOrInset(edge: .bottom) {
            PaneBar(edge: .bottom, showsDivider: false) {
                Button("Update Style") { session.updateStyleFromSelection() }
                    .disabled(session.selectedStyle == nil || !session.canUpdateStyleFromSelection)
                Spacer()
                Button("Revert to Style") { session.revertToStyle() }
                    .disabled(!session.selectionModifiesStyle)
            }
        }
    }

    @ViewBuilder
    private func popoverParagraphyStylesRow(_ style: ParagraphStyleItem) -> some View {
        Button {
            apply(style.key)
            isPresented = false
        } label: {
            HStack(spacing: 10) {
                // Checkmark column (fixed width keeps text aligned)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                    .opacity(style.key == session.selectedStyle ? 1 : 0)
                    .frame(width: 16)

                ParagraphStylePreview(style: style, previewType: .styled)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canApply(style.key))
        Divider()
            .padding(.leading, 40)
    }

    private func canApply(_ key: ParagraphStyleKey) -> Bool {
        EditorToggle.paragraph(key).isEnabled(session)
    }

    private func apply(_ key: ParagraphStyleKey) {
        EditorToggle.paragraph(key).set(session, true)
    }
}


/// A style's name drawn in its font, color, decorations and highlight, on the
/// page color so light text stays as legible as it is in the manuscript.
private struct ParagraphStylePreview: View {
    let style: ParagraphStyleItem
    let previewType: ParagraphMenuType

    var body: some View {
        let size = style.font.pointSize
        let isShifted = style.inline.contains(.superScript) || style.inline.contains(.subScript)
        switch previewType {
            case .plain:
                Text(style.displayName)
                    .font(Font(style.font))
                    .lineLimit(1)
                    .underline(style.inline.contains(.underline))
                    .strikethrough(style.inline.contains(.strikethrough))
                    .overlay(alignment: .leading) {
                        if style.key == .quote {
                            Rectangle()
                                .fill(Color(ManuscriptPalette.screen.mutedText))
                                .frame(width: 2)
                                .padding(3)
                        }
                    }
            case .styled:
                Text(style.displayName)
                    .font(Font(isShifted ? NSFontManager.shared.convert(style.font, toSize: size * 0.75) : style.font))
                    .baselineOffset(style.inline.contains(.superScript) ? size * 0.33
                                    : style.inline.contains(.subScript) ? -size * 0.2 : 0)
                    .underline(style.inline.contains(.underline))
                    .strikethrough(style.inline.contains(.strikethrough))
                    .foregroundStyle(Color(nsColor: style.textColor))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical , 2)
                    .overlay(alignment: .leading) {
                        if style.key == .quote {
                            Rectangle()
                                .fill(Color(ManuscriptPalette.screen.mutedText))
                                .frame(width: 2)
                                .padding(3)
                        }
                    }
                    .background(
                        style.highlightColor.map { Color(nsColor: $0)
                        } ?? Color(ManuscriptPalette.screen.page))
        }
    }
}

