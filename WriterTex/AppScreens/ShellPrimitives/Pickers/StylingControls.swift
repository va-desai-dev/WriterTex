//
//  StylingControls.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/31/26.
//

import SwiftUI
import AppKit

// MARK: - Descriptions

/// One on/off editor command, independent of where it's shown. The Format menu,
/// the editor toolbar, and the inspector all draw the same description, so the
/// rule for when it's on, what it does, and when it's available lives here once.
/// Surfaces only decide presentation (toggle, label, and button styles).
@MainActor
struct EditorToggle: Identifiable {
    /// Stable identity; doubles as the toolbar customization id.
    let id: String
    let title: LocalizedStringResource
    var symbol: String? = nil
    /// Applied by the Format menu only, so each shortcut is registered once.
    var shortcut: KeyboardShortcut? = nil
    let isOn: (EditorSession) -> Bool
    let set: (EditorSession, Bool) -> Void
    var isEnabled: (EditorSession) -> Bool = { _ in true }
}

/// One momentary editor command. See `EditorToggle`.
@MainActor
struct EditorAction: Identifiable {
    let id: String
    let title: LocalizedStringResource
    var symbol: String? = nil
    var image: String? = nil
    var shortcut: KeyboardShortcut? = nil
    let perform: (EditorSession) -> Void
    var isEnabled: (EditorSession) -> Bool = { _ in true }
}

// MARK: Paragraph styles

extension EditorToggle {
    /// Heading `level` (1–6). On only for a plain heading paragraph, not a quote,
    /// code block, or list at that level.
    static func heading(_ level: Int) -> EditorToggle {
        EditorToggle(
            id: "heading-\(level)",
            title: "Heading \(level)",
            shortcut: KeyboardShortcut(KeyEquivalent(Character("\(level)")), modifiers: [.command, .option]),
            isOn: { !$0.isBlockQuote && !$0.isCodeBlock && $0.selectedListKind == nil && $0.selectedHeadingLevel == level },
            set: { $0.setHeadingLevel($1 ? level : 0) },
            isEnabled: { $0.canSetHeadingLevel }
        )
    }

    static var body: EditorToggle {
        EditorToggle(
            id: "body",
            title: "Body",
            shortcut: KeyboardShortcut("0", modifiers: [.command, .option]),
            isOn: { !$0.isBlockQuote && !$0.isCodeBlock && !$0.selectionContainsList && $0.selectedHeadingLevel == 0 },
            set: { session, _ in session.setBodyStyle() },
            isEnabled: { $0.canSetBodyStyle || $0.selectedStyle == .body }
        )
    }

    static var blockQuote: EditorToggle {
        EditorToggle(
            id: "block-quote",
            title: "Block Quote",
            symbol: "text.quote",
            shortcut: KeyboardShortcut("9", modifiers: [.command, .shift]),
            isOn: { $0.isBlockQuote },
            set: { $0.setBlockQuote($1) },
            isEnabled: { $0.canSetBlockQuote }
        )
    }

    static var codeBlock: EditorToggle {
        EditorToggle(
            id: "code-block",
            title: "Code Block",
            symbol: "curlybraces",
            isOn: { $0.isCodeBlock },
            set: { $0.setCodeBlock($1) },
            isEnabled: { $0.canSetCodeBlock }
        )
    }

    /// Headings 1–6, then Body.
    static var headingStyles: [EditorToggle] { (1...6).map(heading) + [body] }

    /// The toggle that applies a paragraph style key.
    static func paragraph(_ key: ParagraphStyleKey) -> EditorToggle {
        switch key {
            case .body: body
            case .quote: blockQuote
            case .code: codeBlock
            default: heading(key.level)
        }
    }
}

// MARK: Lists

extension EditorToggle {
    static func list(_ kind: MarkdownListKind) -> EditorToggle {
        EditorToggle(
            id: "list-\(kind)",
            title: kind.markedTitle,
            symbol: kind.symbol,
            isOn: { $0.selectedListKind == kind },
            set: { session, _ in session.setListKind(kind) },
            isEnabled: { $0.canSetListKind }
        )
    }

    static var lists: [EditorToggle] { MarkdownListKind.allCases.map(list) }
}

extension MarkdownListKind {
    /// The kind's title led by its marker, as list menus show it.
    var markedTitle: LocalizedStringResource {
        switch self {
            case .bulleted: "• \(title)"
            case .dashed: "– \(title)"
            case .numbered: "1. \(title)"
        }
    }

    var symbol: String {
        switch self {
            case .bulleted: "list.bullet"
            case .dashed: "list.dash"
            case .numbered: "list.number"
        }
    }
}

// MARK: Inline styles

extension EditorToggle {
    static func inline(_ style: MarkdownInlineStyle) -> EditorToggle {
        let (id, title, symbol, shortcut): (String, LocalizedStringResource, String, KeyboardShortcut?) = switch style {
            case .strong: ("bold", "Bold", "bold", KeyboardShortcut("b", modifiers: .command))
            case .emphasis: ("italic", "Italic", "italic", KeyboardShortcut("i", modifiers: .command))
            case .underline: ("underline", "Underline", "underline", KeyboardShortcut("u", modifiers: .command))
            case .strikethrough: ("strikethrough", "Strikethrough", "strikethrough",
                                  KeyboardShortcut("x", modifiers: [.command, .shift]))
            case .code: ("inline-code", "Inline Code", "chevron.left.forwardslash.chevron.right",
                         KeyboardShortcut("m", modifiers: [.command, .shift]))
            case .highlight: ("highlight", "Highlight", "highlighter", KeyboardShortcut("h", modifiers: [.command, .shift]))
            case .subScript: ("subscript", "Subscript", "textformat.subscript",
                              KeyboardShortcut("-", modifiers: [.command, .shift]))
            case .superScript: ("superscript", "Superscript", "textformat.superscript",
                                KeyboardShortcut("+", modifiers: [.command, .shift]))
            default: ("inline-\(style.rawValue)", "Style", "textformat", nil)
        }
        return EditorToggle(
            id: id, title: title, symbol: symbol, shortcut: shortcut,
            isOn: { $0.selectedInlineStyle.contains(style) },
            set: { $0.setInlineStyle(style, enabled: $1) }
        )
    }
}

// MARK: Alignment

extension EditorToggle {
    /// Paragraph alignment. Unavailable in a table, where columns align instead.
    static func align(_ alignment: NSTextAlignment) -> EditorToggle {
        let (id, title, symbol): (String, LocalizedStringResource, String) = switch alignment {
            case .center: ("align-center", "Align Center", "text.aligncenter")
            case .right: ("align-right", "Align Right", "text.alignright")
            case .justified: ("justify", "Justify Text", "text.justify")
            default: ("align-left", "Align Left", "text.alignleft")
        }
        return EditorToggle(
            id: id, title: title, symbol: symbol,
            isOn: { $0.paragraphAlignment == alignment },
            set: { session, isOn in if isOn { session.alignParagraph(alignment) } },
            isEnabled: { !$0.selectionInTable }
        )
    }

    static var paragraphAlignments: [EditorToggle] { [.left, .center, .right, .justified].map(align) }

    /// The caret's table column alignment.
    static func alignColumn(_ alignment: MarkdownRichText.TableAlignment) -> EditorToggle {
        let (id, title, symbol): (String, LocalizedStringResource, String) = switch alignment {
            case .center: ("align-column-center", "Align Column Center", "text.aligncenter")
            case .right: ("align-column-right", "Align Column Right", "text.alignright")
            default: ("align-column-left", "Align Column Left", "text.alignleft")
        }
        return EditorToggle(
            id: id, title: title, symbol: symbol,
            isOn: { $0.selectedColumnAlignment == alignment },
            set: { session, _ in session.alignColumn(alignment) },
            isEnabled: { $0.selectionInTable }
        )
    }

    static var columnAlignments: [EditorToggle] { [.left, .center, .right].map(alignColumn) }
}

// MARK: Actions

extension EditorAction {
    static var indent: EditorAction {
        EditorAction(id: "indent", title: "Indent", symbol: "increase.indent",
                     shortcut: KeyboardShortcut("]", modifiers: .command),
                     perform: { $0.adjustIndent(true) }, isEnabled: { !$0.selectionInTable })
    }

    static var outdent: EditorAction {
        EditorAction(id: "outdent", title: "Outdent", symbol: "decrease.indent",
                     shortcut: KeyboardShortcut("[", modifiers: .command),
                     perform: { $0.adjustIndent(false) }, isEnabled: { !$0.selectionInTable })
    }

    static var insertCitation: EditorAction {
        EditorAction(id: "insert-citation", title: "Insert Citation…", symbol: "quote.bubble",
                     shortcut: KeyboardShortcut("k", modifiers: [.command, .shift]),
                     perform: { $0.insertCitation() })
    }

    static var insertFigure: EditorAction {
        EditorAction(id: "add-figure", title: "Insert Figure", symbol: "photo.badge.plus",
                     perform: { $0.promptInsertFigure() }, isEnabled: { $0.canInsertTable })
    }

    static var insertTable: EditorAction {
        EditorAction(id: "add-table", title: "Insert Table", image: "table.fill.plus",
                     perform: { $0.insertTable() }, isEnabled: { $0.canInsertTable })
    }

    static var insertEquation: EditorAction {
        EditorAction(id: "add-equation", title: "Insert Equation", symbol: "function",
                     perform: { $0.promptInsertEquation() }, isEnabled: { $0.canInsertTable })
    }
}

// MARK: - Primitive views

/// Draws an `EditorToggle` as a plain `Toggle`; the surface's toggle, label,
/// and button styles decide how it looks. Its own view, so the state it reads
/// only updates this control. Disabled while there's no editor.
struct EditorToggleView<Title: View>: View {
    let toggle: EditorToggle
    let session: EditorSession?
    let label: () -> Title

    init(_ toggle: EditorToggle, session: EditorSession?, @ViewBuilder label: @escaping () -> Title) {
        self.toggle = toggle
        self.session = session
        self.label = label
    }

    var body: some View {
        Toggle(isOn: Binding(
            get: { session.map(toggle.isOn) ?? false },
            set: { newValue in if let session { toggle.set(session, newValue) } }
        ), label: label)
        .disabled(!(session.map(toggle.isEnabled) ?? false))
        .help(Text(toggle.title))
    }
}

extension EditorToggleView where Title == EditorCommandLabel {
    /// The command's own title and symbol.
    init(_ toggle: EditorToggle, session: EditorSession?) {
        self.init(toggle, session: session) {
            EditorCommandLabel(title: toggle.title, symbol: toggle.symbol)
        }
    }
}

/// Draws an `EditorAction` as a plain `Button`. See `EditorToggleView`.
struct EditorActionView<Title: View>: View {
    let action: EditorAction
    let session: EditorSession?
    let label: () -> Title

    init(_ action: EditorAction, session: EditorSession?, @ViewBuilder label: @escaping () -> Title) {
        self.action = action
        self.session = session
        self.label = label
    }

    var body: some View {
        Button(action: { if let session { action.perform(session) } }, label: label)
            .disabled(!(session.map(action.isEnabled) ?? false))
            .help(Text(action.title))
    }
}

extension EditorActionView where Title == EditorCommandLabel {
    init(_ action: EditorAction, session: EditorSession?) {
        self.init(action, session: session) {
            EditorCommandLabel(title: action.title, symbol: action.symbol, image: action.image)
        }
    }
}

/// A command's title with its SF Symbol or asset image, if it has one.
struct EditorCommandLabel: View {
    let title: LocalizedStringResource
    var symbol: String? = nil
    var image: String? = nil

    var body: some View {
        if let symbol {
            Label { Text(title) } icon: { Image(systemName: symbol) }
        } else if let image {
            Label { Text(title) } icon: { Image(image) }
        } else {
            Text(title)
        }
    }
}

// MARK: - Inspector style

/// The inspector's segmented look: an icon that turns bold and accent-colored
/// while on, filling its segment (or a fixed width) so the whole cell is clickable.
struct InspectorSegmentToggleStyle: ToggleStyle {
    var width: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .labelStyle(.iconOnly)
                .fontWeight(configuration.isOn ? .bold : .regular)
                .foregroundStyle(configuration.isOn ? Color.accentColor : Color.foreground)
                .padding(.vertical, 0)
                .frame(maxWidth: width ?? .infinity)
                .frame(width: width ?? nil)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

enum InspectorButtonSize {
    case small, medium, large
}

enum Pad {
    case vertical, horizontal, both
}

struct InspectorControlStyle: ViewModifier {
    var sizeOption: InspectorButtonSize
    var pad: Pad

    private var vPadding: CGFloat {
        switch sizeOption {
            case .small: 3
            case .medium: 4
            case .large: 8
        }
    }
    private var hPadding: CGFloat {
        switch sizeOption {
            case .small: 6
            case .medium: 8
            case .large: 10
        }
    }
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, pad == .horizontal || pad == .both ? hPadding : 0)
            .padding(.vertical, pad == .vertical || pad == .both ? vPadding : 0)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
    }
}

extension View {
    func inspectorControlStyle(size: InspectorButtonSize, pad: Pad = .both) -> some View {
        modifier(InspectorControlStyle(sizeOption: size, pad: pad))
    }
}

struct InspectorButtonStyle: ButtonStyle {
    var size: InspectorButtonSize
    var pad: Pad

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .inspectorControlStyle(size: size, pad: pad)
    }
}
extension ButtonStyle where Self == InspectorButtonStyle {
    static func inspectorButton(size: InspectorButtonSize, pad: Pad = .both) -> InspectorButtonStyle {
        InspectorButtonStyle(size: size, pad: pad)
    }
}
extension ToggleStyle where Self == InspectorSegmentToggleStyle {
    static var inspectorSegment: InspectorSegmentToggleStyle { InspectorSegmentToggleStyle() }
    static func inspectorSegment(width: CGFloat) -> InspectorSegmentToggleStyle { InspectorSegmentToggleStyle(width: width) }
}

// MARK: - Shared groups

/// Every list kind as a menu toggle, titled with its marker.
struct ListStyleToggles: View {
    let session: EditorSession

    var body: some View {
        ForEach(EditorToggle.lists) { toggle in
            EditorToggleView(toggle, session: session) { Text(toggle.title) }
        }
    }
}

/// Toggles laid side by side with hairline dividers between them, for the
/// inspector's segmented controls.
struct InspectorSegments: View {
    let toggles: [EditorToggle]
    let session: EditorSession

    var body: some View {
        ForEach(Array(toggles.enumerated()), id: \.element.id) { index, toggle in
            if index > 0 { Divider() }
            EditorToggleView(toggle, session: session)
        }
    }
}
