import AppKit
import SwiftUI

/// How a manuscript's levels look: body text and headings 1–6. The editor shows
/// the screen preset; export applies the author's own.
struct ManuscriptStyle: Codable, Equatable {
    nonisolated enum Capitalization: String, Codable, CaseIterable, Sendable {
        case asTyped, upper, lower, title

        var label: String {
            switch self {
            case .asTyped: String(localized: "As Written")
            case .upper: String(localized: "UPPERCASE")
            case .lower: String(localized: "lowercase")
            case .title: String(localized: "Title Case")
            }
        }
    }

    enum TextAlignment: String, Codable, CaseIterable {
        case left, center, right, justified

        var title: String {
            switch self {
            case .left: String(localized: "Left", comment: "Text alignment.")
            case .center: String(localized: "Center", comment: "Text alignment.")
            case .right: String(localized: "Right", comment: "Text alignment.")
            case .justified: String(localized: "Justified", comment: "Text alignment.")
            }
        }

        var symbol: String {
            switch self {
            case .left: "text.alignleft"
            case .center: "text.aligncenter"
            case .right: "text.alignright"
            case .justified: "text.justify"
            }
        }

        /// Left is natural so the editor's untouched paragraphs already match it.
        var native: NSTextAlignment {
            switch self {
            case .left: .natural
            case .center: .center
            case .right: .right
            case .justified: .justified
            }
        }
    }

    struct Level: Codable, Equatable {
        var size: CGFloat
        var capitalization = Capitalization.asTyped
        /// Applies to prose and headings; lists, quotes, code and tables keep their own.
        var alignment = TextAlignment.left
        var bold = false
        var italic = false
        var underline = false
        /// Points of space above and below the paragraph, as in a word
        /// processor's paragraph spacing.
        var spaceBefore: CGFloat = 0
        var spaceAfter: CGFloat = 0
        var subScript = false
        var superScript = false

        init(size: CGFloat, capitalization: Capitalization = .asTyped, alignment: TextAlignment = .left, bold: Bool = false, italic: Bool = false,
             underline: Bool = false, spaceBefore: CGFloat = 0, spaceAfter: CGFloat = 0, subScript: Bool = false, superScript: Bool = false) {
            self.size = size
            self.capitalization = capitalization
            self.alignment = alignment
            self.bold = bold
            self.italic = italic
            self.underline = underline
            self.spaceBefore = spaceBefore
            self.spaceAfter = spaceAfter
            self.subScript = subScript
            self.superScript = superScript
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = try container.decode(CGFloat.self, forKey: .size)
            capitalization = try container.decodeIfPresent(Capitalization.self, forKey: .capitalization) ?? .asTyped
            alignment = try container.decodeIfPresent(TextAlignment.self, forKey: .alignment) ?? .left
            bold = try container.decodeIfPresent(Bool.self, forKey: .bold) ?? false
            italic = try container.decodeIfPresent(Bool.self, forKey: .italic) ?? false
            underline = try container.decodeIfPresent(Bool.self, forKey: .underline) ?? false
            spaceBefore = try container.decodeIfPresent(CGFloat.self, forKey: .spaceBefore) ?? 0
            spaceAfter = try container.decodeIfPresent(CGFloat.self, forKey: .spaceAfter) ?? 0
            subScript = try container.decodeIfPresent(Bool.self, forKey: .subScript) ?? false
            superScript = try container.decodeIfPresent(Bool.self, forKey: .superScript) ?? false
        }
    }

    /// Font family for body and headings; nil is the system font.
    var fontFamily: String?
    var monoFontFamily: String?
    /// Whether fonts the author chose in the editor survive export. The manuals
    /// leave it off, so APA and the rest always set their own type.
    var keepsEditorFonts = false
    var keepsEditorMonoFonts = false
    var keepsEditorParagraphStyles = false
    var body: Level
    /// Headings 1–6, in order.
    var headings: [Level]
    /// Points the first line of each body paragraph is indented; the manuals ask for 36 (half an inch).
    var firstLineIndent: CGFloat = 0
    /// Points a reference's second and later lines hang in, when the citation style hangs them.
    var referencesHanging: CGFloat = 36
    /// Line spacing as a multiple of single spacing: 1, 1.15, 1.5, 2.
    var lineSpacing: CGFloat = 1.0

    /// 0 is body; 1–6 are headings.
    func level(_ heading: Int) -> Level {
        headings.indices.contains(heading - 1) ? headings[heading - 1] : body
    }

    init(fontFamily: String? = "Georgia", monoFontFamily: String? = "Courier New", body: Level, headings: [Level], firstLineIndent: CGFloat = 0,
         referencesHanging: CGFloat = 36, lineSpacing: CGFloat) {
        self.fontFamily = fontFamily
        self.body = body
        self.monoFontFamily = monoFontFamily
        self.headings = headings
        self.firstLineIndent = firstLineIndent
        self.referencesHanging = referencesHanging
        self.lineSpacing = lineSpacing
    }

    /// Styles saved before spacing existed keep the spacing exports had then.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = try container.decodeIfPresent(String.self, forKey: .fontFamily)
        if fontFamily == nil || fontFamily?.hasPrefix(".") == true {
            fontFamily = "Georgia"
        }
        monoFontFamily = try container.decodeIfPresent(String.self, forKey: .monoFontFamily)
        if monoFontFamily == nil || monoFontFamily?.hasPrefix(".") == true {
            monoFontFamily = "Courier New"
        }
        keepsEditorFonts = try container.decodeIfPresent(Bool.self, forKey: .keepsEditorFonts) ?? false
        keepsEditorMonoFonts = try container
            .decodeIfPresent(Bool.self, forKey: .keepsEditorMonoFonts) ?? false
        keepsEditorParagraphStyles = try container.decodeIfPresent(Bool.self, forKey: .keepsEditorParagraphStyles) ?? false
        body = try container.decode(Level.self, forKey: .body)
        headings = try container.decode([Level].self, forKey: .headings)
        firstLineIndent = try container.decodeIfPresent(CGFloat.self, forKey: .firstLineIndent) ?? 0
        referencesHanging = try container.decodeIfPresent(CGFloat.self, forKey: .referencesHanging) ?? 36
        if let lineSpacing = try container.decodeIfPresent(CGFloat.self, forKey: .lineSpacing) {
            self.lineSpacing = lineSpacing
        } else {
            let screen = Self.screen
            body.spaceAfter = screen.body.spaceAfter
            for index in headings.indices where screen.headings.indices.contains(index) {
                headings[index].spaceBefore = screen.headings[index].spaceBefore
                headings[index].spaceAfter = screen.headings[index].spaceAfter
            }
        }
    }

    static let screen = ManuscriptStyle(
        fontFamily: "Georgia",
        monoFontFamily: "Courier New",
        body: Level(size: 12, spaceAfter: 6),
        headings: [
            Level(size: 16, capitalization: .upper, bold: true, spaceAfter: 6),
            Level(size: 14, capitalization: .title, bold: true, spaceAfter: 6),
            Level(size: 14, capitalization: .title, bold: true, italic: true, spaceAfter: 6),
            Level(size: 12, capitalization: .title, bold: true, spaceAfter: 6),
            Level(size: 12, bold: true, italic: true, spaceAfter: 6),
            Level(size: 12, italic: true, spaceAfter: 6),
            ],
        lineSpacing: 1.0)

    /// A bare academic manuscript, as APA 7 asks: one size throughout, levels told
    /// apart by emphasis, double-spaced with no extra space between paragraphs,
    /// body paragraphs and references indented half an inch. Level 4 and 5
    /// headings are run-in in APA; here they stand on their own line.
    static let manuscript = ManuscriptStyle(
        fontFamily: "Times New Roman",
        body: Level(size: 12),
        headings: [
            Level(size: 12, capitalization: .title, alignment: .center, bold: true),
            Level(size: 12, capitalization: .title, bold: true),
            Level(size: 12, capitalization: .title, bold: true, italic: true),
            Level(size: 12, capitalization: .title, bold: true),
            Level(size: 12, capitalization: .title, bold: true, italic: true),
            Level(size: 12, italic: true),
        ],
        firstLineIndent: 36,
        lineSpacing: 2)

    /// MLA 9: its recommended heading levels, Works Cited hung half an inch.
    static let mla = ManuscriptStyle(
        fontFamily: "Times New Roman",
        body: Level(size: 12),
        headings: [
            Level(size: 12, bold: true),
            Level(size: 12, italic: true),
            Level(size: 12, alignment: .center, bold: true),
            Level(size: 12, alignment: .center, italic: true),
            Level(size: 12, underline: true),
            Level(size: 12, italic: true),
        ],
        firstLineIndent: 36,
        lineSpacing: 2)

    /// Chicago 17 / Turabian: centered upper levels, headline-style capitalization.
    static let chicago = ManuscriptStyle(
        fontFamily: "Times New Roman",
        body: Level(size: 12),
        headings: [
            Level(size: 12, capitalization: .title, alignment: .center, bold: true),
            Level(size: 12, capitalization: .title, alignment: .center),
            Level(size: 12, capitalization: .title, bold: true),
            Level(size: 12, capitalization: .title),
            Level(size: 12, bold: true, italic: true),
            Level(size: 12, italic: true),
        ],
        firstLineIndent: 36,
        lineSpacing: 2)
}

/// The colors a manuscript is drawn in: the app's on screen, ink on paper for
/// export.
struct ManuscriptPalette: Equatable {
    var bodyText: NSColor
    var mutedText: NSColor
    var link: NSColor
    var strikethroughColor: NSColor
    var highlightColor: NSColor
    /// The paper background painted by the editor's text view.
    var page: NSColor

    struct HighlightSwatch: Identifiable, Equatable {
        let id = UUID()
        let name: String
        let nsColor: NSColor
        /// What the swatch paints behind text: translucent, so the text stays legible.
        var fill: NSColor { nsColor.withAlphaComponent(0.32) }

        static let highlightSwatches: [HighlightSwatch] = [
            HighlightSwatch(name: String(localized: "Yellow"), nsColor: .systemYellow),
            HighlightSwatch(name: String(localized: "Pink"), nsColor: .systemPink),
            HighlightSwatch(name: String(localized: "Purple"), nsColor: .systemPurple),
            HighlightSwatch(name: String(localized: "Blue"), nsColor: .systemBlue),
            HighlightSwatch(name: String(localized: "Mint"), nsColor: .systemMint),
            HighlightSwatch(name: String(localized: "Orange"), nsColor: .systemOrange)
        ]
    }

    /// The editor's page in its default colors: black on white in Light mode,
    /// white on near-black in Dark mode, like Word's dark page. These resolve
    /// with the editor's appearance when drawn, so the page flips with the app,
    /// or with View ▸ Paper when the author pins the page Light or Dark.
    /// Interface themes never reach the page: it's a plain word processor's.
    static let defaultPage = NSColor.adaptive(light: .white, dark: .hex("#1E1E1E"))
    static let defaultText = NSColor.adaptive(light: .black, dark: .white)
    static let defaultMutedText = NSColor.adaptive(light: NSColor.black.withAlphaComponent(0.68),
                                                   dark: NSColor.white.withAlphaComponent(0.68))

    /// The editor's page: the defaults above, or the page color the author
    /// chose and saved in the document. Text colors the author chose come from
    /// the document's styles, over these.
    static func paper(_ colors: PageColors = PageColors()) -> ManuscriptPalette {
        ManuscriptPalette(
            bodyText: defaultText,
            mutedText: defaultMutedText,
            link: .linkColor,
            strikethroughColor: defaultText,
            highlightColor: colors.highlight.flatMap { NSColor.sRGB(colorCode: $0) } ?? AppTheme.highlightColor,
            page: colors.page.flatMap { NSColor.sRGB(colorCode: $0) } ?? defaultPage)
    }

    /// The default page, for styling done away from a document's own colors.
    static var screen: ManuscriptPalette { paper() }

    /// Ink on paper: fixed colors, whatever the app's appearance.
    static let print = ManuscriptPalette(
        bodyText: .black,
        mutedText: NSColor(white: 0.35, alpha: 1),
        link: .black,
        strikethroughColor: .black,
        highlightColor: NSColor(srgbRed: 1, green: 0.93, blue: 0.55, alpha: 1),
        page: .white)
}

/// What a run means inline. Stored as `.markdownInline`; the font and decorations
/// a run shows are derived from it, never read back from them.
struct MarkdownInlineStyle: OptionSet, Hashable {
    let rawValue: Int
    static let strong = MarkdownInlineStyle(rawValue: 1 << 0)
    static let emphasis = MarkdownInlineStyle(rawValue: 1 << 1)
    static let strikethrough = MarkdownInlineStyle(rawValue: 1 << 2)
    static let highlight = MarkdownInlineStyle(rawValue: 1 << 3)
    static let code = MarkdownInlineStyle(rawValue: 1 << 4)
    static let underline = MarkdownInlineStyle(rawValue: 1 << 5)
    static let subScript = MarkdownInlineStyle(rawValue: 1 << 6)
    static let superScript = MarkdownInlineStyle(rawValue: 1 << 7)



    /// Explicitly disabled inherited traits, persisted with the existing inline mask.
    var suppressedTraits: Self { Self(rawValue: rawValue >> 8).intersection(.paragraphTraits) }
    static let paragraphTraits: Self = [
        .strong,
        .emphasis,
        .strikethrough,
        .underline,
        .subScript,
        .superScript
    ]

    func effective(inherited: Self) -> Self {
        var effective = union(inherited).subtracting(suppressedTraits).intersection([.paragraphTraits, .highlight, .code])
        if contains(.superScript) { effective.remove(.subScript) }
        else if contains(.subScript) { effective.remove(.superScript) }
        else if effective.contains(.superScript) { effective.remove(.subScript) }
        return effective
    }

    init(rawValue: Int) { self.rawValue = rawValue }
    init(_ attributes: [NSAttributedString.Key: Any]) { self.init(rawValue: attributes[.markdownInline] as? Int ?? 0) }

    /// Writes the style into `attributes`, leaving no key for plain text so
    /// untouched runs compare equal to freshly loaded ones.
    func store(in attributes: inout [NSAttributedString.Key: Any]) {
        attributes[.markdownInline] = isEmpty ? nil : rawValue
    }
}

/// Turns what text means into how it looks. Fonts, decorations and block
/// geometry in the editor's storage all come from here, so the same document can
/// be restyled for another theme or a manuscript without reparsing.
@MainActor struct MarkdownStyleSheet: Equatable {
    /// Who the text is laid out for. The two never share line metrics: the
    /// editor and the exporters each derive their own from the same meaning.
    enum Medium {
        /// The live editor: whole-point line heights and spacing, so line
        /// fragments land on pixel boundaries and fills and the selection
        /// don't leave antialiased ghosts between lines.
        case editor
        /// PDF and Word: the style's exact line spacing multiple, as a word
        /// processor sets it. Clears every metric the editor stored.
        case export
    }

    let theme: ManuscriptPalette
    let manuscript: ManuscriptStyle
    let medium: Medium
    /// Fill behind code; nil is a tint of the theme's muted text.
    var codeBackground: NSColor?
    /// The paragraph styles the manuscript redefined. Only the editor shows
    /// them; exports set the type their manual asks for.
    var styles = DocumentStyles()
    /// Per-editor accessibility scale; never part of document styles or export.
    var textZoom: CGFloat = 1
    /// Comments marked resolved. Their text keeps its anchor and margin bubble
    /// but isn't tinted. Editor only; the editor keeps it current.
    var resolvedComments: Set<String> = []

    init(theme: ManuscriptPalette, manuscript: ManuscriptStyle, medium: Medium, codeBackground: NSColor? = nil) {
        self.theme = theme
        self.manuscript = manuscript
        self.medium = medium
        self.codeBackground = codeBackground
    }

    /// The editor's sheet: the screen preset in `palette`, as `styles` redefine it.
    static func editor(_ palette: ManuscriptPalette, styles: DocumentStyles = DocumentStyles()) -> Self {
        var sheet = Self(theme: palette, manuscript: .screen, medium: .editor)
        sheet.styles = styles
        return sheet
    }

    /// The paragraph style a run belongs to: a quote, else its heading level or body.
    static func styleKey(for attributes: [NSAttributedString.Key: Any]) -> ParagraphStyleKey {
        let blocks = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks ?? []
        if blocks.contains(where: { $0 is MarkdownQuoteBlock }) { return .quote }
        if blocks.contains(where: { $0 is MarkdownCodeBlock }) { return .code }
        return ParagraphStyleKey(heading: attributes[.markdownHeading] as? Int ?? 0)
    }

    /// How the document redefined the run's paragraph style; nothing outside the editor.
    func paragraphStyle(for attributes: [NSAttributedString.Key: Any]) -> ParagraphStyleOverride {
        medium == .editor ? styles[Self.styleKey(for: attributes)] : ParagraphStyleOverride()
    }

    /// The inline styles a paragraph style applies to all its text: the
    /// document's choice, else the manuscript level's weight and slant.
    func traits(of key: ParagraphStyleKey) -> MarkdownInlineStyle {
        let level = manuscript.level(key.level)
        let own = medium == .editor ? styles[key] : ParagraphStyleOverride()
        var traits: MarkdownInlineStyle = []
        if own.bold ?? level.bold { traits.insert(.strong) }
        if own.italic ?? level.italic { traits.insert(.emphasis) }
        if own.strikethrough ?? false { traits.insert(.strikethrough) }
        if own.underline ?? level.underline { traits.insert(.underline) }
        if own.subScript ?? level.subScript { traits.insert(.subScript) }
        if own.superScript ?? level.superScript { traits.insert(.superScript) }
        return traits
    }

    /// The Body style's color: the document's text color.
    var bodyColor: NSColor {
        (medium == .editor ? styles[.body].color : nil).flatMap { NSColor.sRGB(colorCode: $0) } ?? theme.bodyText
    }

    /// Code is plain monospaced text on a fill, as in Notes: a writing document
    /// never runs the code editor's parsers.
    var codeFont: NSFont { baseMonoFont(size: manuscript.body.size - 1) }
    var codeFill: NSColor { codeBackground ?? theme.mutedText.withAlphaComponent(0.12) }

    /// An export's sheet: the author's style in ink on paper.
    static func export(_ manuscript: ManuscriptStyle, codeBackground: NSColor? = nil) -> Self {
        Self(theme: .print, manuscript: manuscript, medium: .export, codeBackground: codeBackground)
    }

    /// Fonts by family, size and emphasis. Making them was most of the cost of
    /// styling a run, and a document asks for the same handful thousands of times.
    private struct FontKey: Hashable {
        let family: String?, size: CGFloat, traits: UInt?
    }
    private static var fonts: [FontKey: NSFont] = [:]

    func baseFont(size: CGFloat) -> NSFont { font(size: size, traits: [], family: manuscript.fontFamily) }

    func baseMonoFont(size: CGFloat) -> NSFont {
        font(size: size, traits: [], family: manuscript.monoFontFamily)
    }

    /// The family a run is set in: the author's choice wherever this medium
    /// honors it, else its paragraph style's, else the manuscript's. The editor
    /// always shows the author's.
    func fontFamily(for attributes: [NSAttributedString.Key: Any]) -> String? {
        let chosen = medium == .editor || manuscript.keepsEditorFonts ? attributes[.manuscriptFont] as? String : nil
        return chosen ?? paragraphStyle(for: attributes).fontFamily ?? manuscript.fontFamily
    }

    func monoFontFamily(for attributes: [NSAttributedString.Key: Any]) -> String? {
        let chosen = medium == .editor || manuscript.keepsEditorMonoFonts ? attributes[.manuscriptMonoFont] as? String : nil
        // Only the Code Block style's own font speaks for code; inline code in a
        // body paragraph would otherwise take the body's serif.
        let style = Self.styleKey(for: attributes) == .code ? paragraphStyle(for: attributes).fontFamily : nil
        return chosen ?? style ?? manuscript.monoFontFamily
    }

    static let fontSizeRange: ClosedRange<CGFloat> = 1...512

    func capitalization(for attributes: [NSAttributedString.Key: Any]) -> ManuscriptStyle.Capitalization {
        guard medium == .editor else { return manuscript.level(attributes[.markdownHeading] as? Int ?? 0).capitalization }
        return (attributes[.manuscriptCapitalization] as? String).flatMap(ManuscriptStyle.Capitalization.init(rawValue:))
            ?? styles[Self.styleKey(for: attributes)].capitalization ?? .asTyped
    }

    func fontSize(for attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        let block = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last
        let code = MarkdownInlineStyle(attributes).contains(.code) || block is MarkdownCodeBlock
        // Code keeps its size under the code-font switch, as it keeps its family.
        let keeps = code ? manuscript.keepsEditorMonoFonts : manuscript.keepsEditorFonts
        let chosen = medium == .editor || keeps ? attributes[.manuscriptFontSize] as? CGFloat : nil
        if let size = chosen ?? paragraphStyle(for: attributes).fontSize,
           size.isFinite, Self.fontSizeRange.contains(size) { return size }
        if code { return codeFont.pointSize }
        return manuscript.level(attributes[.markdownHeading] as? Int ?? 0).size
    }

    private func font(size: CGFloat, traits: NSFontTraitMask, family: String?) -> NSFont {
        let key = FontKey(family: family, size: size, traits: traits.rawValue)
        if let font = Self.fonts[key] { return font }
        // A family no longer installed falls back to the system font, never to nothing.
        let base = family.flatMap { NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: size) }
            ?? GlobalSerifAppearance.unstyledSystemFont(ofSize: size)
        let font = traits.isEmpty ? base : NSFontManager.shared.convert(base, toHaveTrait: traits)
        Self.fonts[key] = font
        return font
    }


    var bodyParagraphStyle: NSParagraphStyle { spaced(.default, heading: nil) }


    /// Paragraph metrics for `medium`. Export hands TextKit the style's multiple
    /// and lets it lay out fractionally; the editor fixes each line to a whole
    /// number of points instead, as a minimum so figures still grow their line.
    func spaced(_ paragraph: NSParagraphStyle, heading: Int?, isReference: Bool = false, alignmentOverride: NSTextAlignment? = nil, isFigure: Bool = false, fontSize: CGFloat? = nil) -> NSParagraphStyle {
        let block = paragraph.textBlocks.last
        let level = manuscript.level(heading ?? 0)
        let code = block is MarkdownCodeBlock
        let multiple: CGFloat = code ? 1 : manuscript.lineSpacing
        // Cells, code and list items sit close; their blocks carry the margins.
        var before: CGFloat = code || block is NSTextTableBlock || !paragraph.textLists.isEmpty ? 0 : level.spaceBefore
        var after: CGFloat = code || block is NSTextTableBlock ? 0 : level.spaceAfter
        let lineMultiple: CGFloat, minimumHeight: CGFloat
        switch medium {
        case .editor:
                let font: NSFont = code || block is MarkdownCodeBlock ? baseMonoFont(size: fontSize ?? codeFont.pointSize) : block is MarkdownRuleBlock ? GlobalSerifAppearance.unstyledSystemFont(ofSize: 4) : baseFont(
                    size: fontSize ?? level.size
                )
            lineMultiple = 0
            minimumHeight = (ceil(font.ascender - font.descender + font.leading) * multiple).rounded()
            before = before.rounded()
            after = after.rounded()
        case .export:
            lineMultiple = multiple
            minimumHeight = 0
        }
        // Alignment and the first-line indent belong to prose and headings; lists,
        // blocks and references lay out their own lines.
        let prose = paragraph.textBlocks.isEmpty && paragraph.textLists.isEmpty && !isReference
        let alignment = prose ? (alignmentOverride ?? level.alignment.native) : paragraph.alignment
        // An indented paragraph's first line moves with the rest of it.
        let firstLine = prose ? paragraph.headIndent + (heading == nil && !isFigure ? manuscript.firstLineIndent : 0) : paragraph.firstLineHeadIndent
        // Every line metric is compared, so one the other medium stored (or an
        // older file carried) never survives into this one.
        guard paragraph.minimumLineHeight != minimumHeight || paragraph.maximumLineHeight != 0 || paragraph.lineSpacing != 0
                || paragraph.lineHeightMultiple != lineMultiple
                || paragraph.paragraphSpacingBefore != before || paragraph.paragraphSpacing != after
                || paragraph.alignment != alignment || paragraph.firstLineHeadIndent != firstLine else { return paragraph }
        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
        style.lineHeightMultiple = lineMultiple
        style.minimumLineHeight = minimumHeight
        style.maximumLineHeight = 0
        style.lineSpacing = 0
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        style.alignment = alignment
        style.firstLineHeadIndent = firstLine
        return style.copy() as! NSParagraphStyle
    }

    var bodyAttributes: [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: bodyColor,
            .paragraphStyle: bodyParagraphStyle
        ]
        apply(to: &attributes)
        return attributes
    }

    func font(for attributes: [NSAttributedString.Key: Any]) -> NSFont {
        let block = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last
        let inline = MarkdownInlineStyle(attributes)
        if block is MarkdownRuleBlock { return GlobalSerifAppearance.unstyledSystemFont(ofSize: 4) }
        if inline.contains(.code) || block is MarkdownCodeBlock {
            return font(size: fontSize(for: attributes), traits: [], family: monoFontFamily(for: attributes))
        }
        let styled = inline.effective(inherited: traits(of: Self.styleKey(for: attributes)))
        var traits: NSFontTraitMask = []
        // Header cells are bold by position.
        if styled.contains(.strong) || (block as? NSTextTableBlock)?.startingRow == 0 { traits.insert(.boldFontMask) }
        if styled.contains(.emphasis) { traits.insert(.italicFontMask) }
        return font(size: fontSize(for: attributes), traits: traits, family: fontFamily(for: attributes))
    }

    /// Derives a run's font and decorations from its meaning.
    func apply(to attributes: inout [NSAttributedString.Key: Any]) {
        let inline = MarkdownInlineStyle(attributes)
        let base = font(for: attributes)
        attributes[.font] = base
        attributes[.manuscriptUnscaledFont] = nil
        attributes[.manuscriptUnscaledParagraph] = nil
        attributes[.manuscriptUnscaledBaseline] = nil
        let effective = inline.effective(inherited: traits(of: Self.styleKey(for: attributes)))
        let strike = effective.contains(.strikethrough)
        let under = effective.contains(.underline)
        let sub = effective.contains(.subScript)
        let sup = effective.contains(.superScript)
        if sup || sub {
            let small = NSFont(descriptor: base.fontDescriptor, size: base.pointSize * 0.72) ?? base
            attributes[.font] = small
            // Keep the smaller glyphs within the original font's vertical metrics.
            // A fixed em shift otherwise forces TextKit to expand the whole line.
            attributes[.baselineOffset] = sup
                ? min(base.pointSize * 0.35, max(0, base.ascender - small.ascender))
                : max(-base.pointSize * 0.2, min(0, base.descender - small.descender))
        } else {
            attributes[.baselineOffset] = nil
        }
        attributes[.underlineStyle] = under ? NSUnderlineStyle.single.rawValue : nil
        attributes[.underlineColor] = under ? theme.strikethroughColor : nil
        attributes[.strikethroughStyle] = strike ? NSUnderlineStyle.single.rawValue : nil
        attributes[.strikethroughColor] = strike ? theme.strikethroughColor : nil
        // Pending changes draw over the run's own decorations in the editor
        // only; exports decide for themselves how to show them.
        if medium == .editor, attributes[.trackedDeletion] != nil {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = Self.trackedDeletionColor
        } else if medium == .editor, attributes[.trackedInsertion] != nil {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = Self.trackedInsertionColor
        }
        // Code paints its own background, so it wins over a highlight.
        // A comment's text is tinted in the editor, unless the author highlighted it.
        attributes[.backgroundColor] = inline.contains(.code) ? codeFill
            : inline.contains(.highlight) ? highlightColor(for: attributes)
            : commentTint(for: attributes)
        let heading = attributes[.markdownHeading] as? Int

        if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
            // The paragraph's own alignment, else its style's.
            let chosen = medium == .editor || manuscript.keepsEditorParagraphStyles ? attributes[.manuscriptAlignment] as? Int : nil
            let alignment = chosen ?? paragraphStyle(for: attributes).alignment
            let normal = spaced(paragraph, heading: heading, isReference: attributes[.manuscriptReference] != nil,
                alignmentOverride: alignment.flatMap(NSTextAlignment.init(rawValue:)),
                isFigure: attributes[.attachment] != nil, fontSize: base.pointSize)
            attributes[.paragraphStyle] = normal
        }
        applyTextZoom(to: &attributes)
    }

    /// Takes canonical attributes and adds only view-local rendering metrics.
    func applyTextZoom(to attributes: inout [NSAttributedString.Key: Any]) {
        let block = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last
        guard medium == .editor, textZoom != 1 else { return }
        let scalesText = attributes[.attachment] == nil && !(block is MarkdownRuleBlock)
        if scalesText, let font = attributes[.font] as? NSFont {
            attributes[.manuscriptUnscaledFont] = font
            attributes[.font] = NSFontManager.shared.convert(font, toSize: font.pointSize * textZoom)
        }
        if scalesText, let baseline = attributes[.baselineOffset] as? CGFloat {
            attributes[.manuscriptUnscaledBaseline] = baseline
            attributes[.baselineOffset] = baseline * textZoom
        }
        if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
            attributes[.manuscriptUnscaledParagraph] = paragraph
            let display = paragraph.mutableCopy() as! NSMutableParagraphStyle
            if scalesText {
                display.minimumLineHeight *= textZoom
                display.maximumLineHeight *= textZoom
            }
            attributes[.paragraphStyle] = display
        }
    }

    /// The color a run is drawn in: wiki links and missing figures in the link
    /// color, then the author's chosen color, then its paragraph style's, then
    /// quotes muted and the rest in the Body style's color. Files store no
    /// display colors, so reopening, page and style changes all go through here.
    func color(for attributes: [NSAttributedString.Key: Any]) -> NSColor {
        if medium == .editor {
            if attributes[.trackedDeletion] != nil { return Self.trackedDeletionColor }
            if attributes[.trackedInsertion] != nil { return Self.trackedInsertionColor }
        }
        let span = attributes[.markdownSpan] as? String ?? ""
        if span.hasPrefix("wiki:") || span.hasPrefix("image:") { return theme.link }
        // Overrides the role's color the way a highlight overrides its background.
        if let chosen = (attributes[.manuscriptColor] as? String).flatMap({ NSColor.sRGB(colorCode: $0) }) { return chosen }
        return color(of: Self.styleKey(for: attributes))
    }

    /// The color a paragraph style draws its text in: its own, else Body's.
    /// Quotes without their own mute toward Body's, so they stay legible on the page.
    func color(of key: ParagraphStyleKey) -> NSColor {
        let own = medium == .editor ? styles[key].color : nil
        if let styled = own.flatMap({ NSColor.sRGB(colorCode: $0) }) { return styled }
        guard key == .quote else {
            return bodyColor
        }
        return medium == .editor && styles[.body].color != nil
            ? bodyColor.blended(withFraction: 0.35, of: theme.page) ?? bodyColor : theme.mutedText
    }


    /// Ink for pending changes, the same on every page color.
    static let trackedInsertionColor = NSColor(srgbRed: 0.0, green: 0.42, blue: 0.85, alpha: 1)
    static let trackedDeletionColor = NSColor(srgbRed: 0.80, green: 0.13, blue: 0.13, alpha: 1)
    static let commentTint = NSColor(srgbRed: 1.0, green: 0.80, blue: 0.0, alpha: 0.28)
    /// The margin bubble of an open comment: the tint's ink, opaque.
    static let commentMarkerColor = NSColor(srgbRed: 0.93, green: 0.62, blue: 0.0, alpha: 1)
    /// Deeper where comments overlap, so the reader knows there is more than one.
    static let overlappingCommentTint = NSColor(srgbRed: 1.0, green: 0.72, blue: 0.0, alpha: 0.46)

    /// The tint behind text with open comments: deeper where they overlap.
    func commentTint(for attributes: [NSAttributedString.Key: Any]) -> NSColor? {
        guard medium == .editor else { return nil }
        let open = DocumentComment.ids(attributes[.commentID]).filter { !resolvedComments.contains($0) }
        return open.isEmpty ? nil : open.count > 1 ? Self.overlappingCommentTint : Self.commentTint
    }

    func highlightColor(for attributes: [NSAttributedString.Key: Any]) -> NSColor {
        (attributes[.manuscriptHighlightColor] as? String).flatMap { NSColor.sRGB(colorCode: $0) } ?? theme.highlightColor
    }

    func recolor(_ text: NSMutableAttributedString, in range: NSRange) {
        text.enumerateAttributes(in: range) { attributes, subrange, _ in
            text.addAttribute(.foregroundColor, value: color(for: attributes), range: subrange)
            let inline = MarkdownInlineStyle(attributes)
            if inline.contains(.highlight), !inline.contains(.code) {
                text.addAttribute(.backgroundColor, value: highlightColor(for: attributes), range: subrange)
            }
            let deleted = medium == .editor && attributes[.trackedDeletion] != nil
            let inserted = medium == .editor && !deleted && attributes[.trackedInsertion] != nil
            if attributes[.strikethroughColor] != nil {
                text.addAttribute(.strikethroughColor, value: deleted ? Self.trackedDeletionColor : theme.strikethroughColor, range: subrange)
            }
            if attributes[.underlineColor] != nil {
                text.addAttribute(.underlineColor, value: inserted ? Self.trackedInsertionColor : theme.strikethroughColor, range: subrange)
            }
        }
    }

    func restyle(_ text: NSMutableAttributedString, in range: NSRange) {
        text.enumerateAttributes(in: range) { attributes, subrange, _ in
            var updated = attributes
            apply(to: &updated)
            text.setAttributes(updated, range: subrange)
        }
    }

    // MARK: Blocks

    func headingParagraphStyle(_ level: Int, from base: NSParagraphStyle) -> NSParagraphStyle {
        let style = base.mutableCopy() as! NSMutableParagraphStyle
        style.headerLevel = level
        return spaced(style, heading: level == 0 ? nil : level)
    }

    func listParagraphStyle(_ lists: [NSTextList], from base: NSParagraphStyle) -> NSParagraphStyle {
        let step: CGFloat = 36
        let style = base.mutableCopy() as! NSMutableParagraphStyle
        let indent = CGFloat(lists.count) * step
        style.textLists = lists
        style.headIndent = indent
        style.firstLineHeadIndent = max(0, indent - step)
        style.tabStops = [
            NSTextTab(textAlignment: .right, location: max(0, indent - 8)),
            NSTextTab(textAlignment: .left, location: indent)
        ]
        return spaced(style, heading: nil)
    }


    func quoteBlock() -> MarkdownQuoteBlock {
        let block = MarkdownQuoteBlock()
        block.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
        block.setBorderColor(theme.mutedText.withAlphaComponent(0.5), for: .minX)
        block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
        return block
    }

    func codeBlock(language: String = "") -> MarkdownCodeBlock {
        let block = MarkdownCodeBlock()
        block.language = language
        block.backgroundColor = codeFill
        block.setWidth(10, type: .absoluteValueType, for: .padding)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return block
    }

    /// A rule is one non-breaking space in a bordered block.
    func ruleBlock() -> MarkdownRuleBlock {
        let block = MarkdownRuleBlock()
        block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
        block.setBorderColor(theme.mutedText.withAlphaComponent(0.4), for: .maxY)
        block.setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
        return block
    }

    /// A table spanning the text width, its columns sharing it evenly.
    /// A table spanning the text width, its columns sharing it evenly.
    func table(alignments: [PresentationIntent.TableColumn.Alignment]) -> MarkdownTable {
        let table = MarkdownTable()
        table.numberOfColumns = max(1, alignments.count)
        table.alignments = alignments
        // .automatic works reliably with .percentageValueType (unlike .fixed, which hallucinates widths)
        table.layoutAlgorithm = .automatic
        table.setValue(100, type: .percentageValueType, for: .width)
        table.collapsesBorders = false
        table.hidesEmptyCells = false
        return table
    }

    func cellBlock(_ table: MarkdownTable, row: Int, column: Int) -> NSTextTableBlock {
        let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        let cols = max(1, table.numberOfColumns)
        // Floor to 2 decimal places so column percentages NEVER exceed 100.0% (e.g. 33.33% x 3 = 99.99%)
        let pct = floor((100.0 / CGFloat(cols)) * 100.0) / 100.0
        block.setValue(pct, type: .percentageValueType, for: .width)
        block.setValue(24, type: .absoluteValueType, for: .minimumHeight)
        block.setWidth(1, type: .absoluteValueType, for: .border)
        block.setBorderColor(theme.mutedText.withAlphaComponent(0.35))
        block.setWidth(6, type: .absoluteValueType, for: .padding)
        if row == 0 { block.backgroundColor = theme.mutedText.withAlphaComponent(0.08) }
        return block
    }
}

extension NSMutableAttributedString {
    /// Re-applies clean MarkdownStyleSheet table & cell block geometry to any NSTextTable loaded from RTF.
    func normalizeTablesOnLoad(using style: MarkdownStyleSheet) {
        let nsStr = self.string as NSString
        var index = 0

        while index < nsStr.length {
            let paraRange = nsStr.paragraphRange(for: NSRange(location: index, length: 0))
            guard let para = attribute(.paragraphStyle, at: paraRange.location, effectiveRange: nil) as? NSParagraphStyle,
                  let firstBlock = para.textBlocks.last as? NSTextTableBlock else {
                index = NSMaxRange(paraRange)
                continue
            }

            let oldTable = firstBlock.table
            let cols = max(1, oldTable.numberOfColumns)

            // 1. Collect column alignments from the loaded cells
            var alignments = Array(repeating: PresentationIntent.TableColumn.Alignment.left, count: cols)
            var scan = paraRange.location
            while scan < nsStr.length {
                let cellRange = nsStr.paragraphRange(for: NSRange(location: scan, length: 0))
                guard let cellPara = attribute(.paragraphStyle, at: cellRange.location, effectiveRange: nil) as? NSParagraphStyle,
                      let block = cellPara.textBlocks.last as? NSTextTableBlock,
                      block.table === oldTable else { break }

                if block.startingColumn < cols {
                    switch cellPara.alignment {
                    case .center: alignments[block.startingColumn] = .center
                    case .right: alignments[block.startingColumn] = .right
                    default: break
                    }
                }
                scan = NSMaxRange(cellRange)
            }

            // 2. Create a fresh, clean MarkdownTable using your stylesheet's exact rules
            let cleanTable = style.table(alignments: alignments)

            // 3. Swap the RTF-mangled NSTextTableBlocks for clean MarkdownStyleSheet cellBlocks
            var applyLoc = paraRange.location
            while applyLoc < nsStr.length {
                let cellRange = nsStr.paragraphRange(for: NSRange(location: applyLoc, length: 0))
                guard let cellPara = attribute(.paragraphStyle, at: cellRange.location, effectiveRange: nil) as? NSParagraphStyle,
                      let oldBlock = cellPara.textBlocks.last as? NSTextTableBlock,
                      oldBlock.table === oldTable else { break }

                let mutablePara = cellPara.mutableCopy() as! NSMutableParagraphStyle
                mutablePara.textBlocks = [style.cellBlock(cleanTable, row: oldBlock.startingRow, column: oldBlock.startingColumn)]
                addAttribute(.paragraphStyle, value: mutablePara, range: cellRange)

                applyLoc = NSMaxRange(cellRange)
            }

            index = applyLoc
        }
    }
}

