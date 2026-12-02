import Foundation
import UniformTypeIdentifiers

/// WriterTex document types, declared in Info.plist.
nonisolated extension UTType {
    /// One manuscript, with the link to its bibliography.
    static let writerTexManuscript = UTType(exportedAs: "VD.WriterTex.wrtx", conformingTo: .data)
    /// A package holding an analysis notebook and the datasets it reads.
    static let writerTexNotebook = UTType(exportedAs: "VD.WriterTex.wrstatx", conformingTo: .package)
    /// .bib has no system-declared type; this dynamic one still filters panels by extension.
    static let bibTeX = UTType(filenameExtension: "bib") ?? .plainText
}

/// The page color an author gives a manuscript, stored inside it as an sRGB
/// `#RRGGBBAA` code. Nil keeps WriterTex's paper, whatever the app's
/// appearance or theme. The text color is the Body style's; see `DocumentStyles`.
nonisolated struct PageColors: Codable, Hashable, Sendable {
    var page: String?
    var highlight: String?

    var isEmpty: Bool { page == nil && highlight == nil }
}

/// A paragraph style a manuscript can redefine, as in a word processor's
/// styles pane. Lists and tables are body text.
nonisolated enum ParagraphStyleKey: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case body, heading1, heading2, heading3, heading4, heading5, heading6, quote, code

    var title: String {
        switch self {
        case .body: String(localized: "Body", comment: "Paragraph style.")
        case .heading1: String(localized: "Heading 1", comment: "Paragraph style.")
        case .heading2: String(localized: "Heading 2", comment: "Paragraph style.")
        case .heading3: String(localized: "Heading 3", comment: "Paragraph style.")
        case .heading4: String(localized: "Heading 4", comment: "Paragraph style.")
        case .heading5: String(localized: "Heading 5", comment: "Paragraph style.")
        case .heading6: String(localized: "Heading 6", comment: "Paragraph style.")
        case .quote: String(localized: "Block Quote", comment: "Paragraph style.")
            case .code: String(localized: "Code Block", comment: "Paragraph style.")
        }
    }

    /// The `ManuscriptStyle` level the style's size and weight come from: 0 for
    /// body and quotes, 1–6 for headings.
    var level: Int {
        switch self {
        case .body, .quote: 0
        case .heading1: 1
        case .heading2: 2
        case .heading3: 3
        case .heading4: 4
        case .heading5: 5
        case .heading6: 6
            case .code:
                0
        }
    }

    /// 0 is body; 1–6 are headings.
    init(heading: Int) {
        self = switch heading {
        case 1: .heading1
        case 2: .heading2
        case 3: .heading3
        case 4: .heading4
        case 5: .heading5
        case 6: .heading6
        default: .body
        }
    }
}

/// What a manuscript changes about one paragraph style. Nil keeps WriterTex's
/// own: the system font, the role's color, left alignment.
nonisolated struct ParagraphStyleOverride: Codable, Hashable, Sendable {
    var capitalization: ManuscriptStyle.Capitalization?
    var fontFamily: String?
    /// Point size; absent keeps the level preset.
    var fontSize: CGFloat?
    /// An sRGB `#RRGGBBAA` code.
    var color: String?
    /// An `NSTextAlignment` raw value.
    var alignment: Int?
    /// Whether the style's text is bold, italic or struck through; nil keeps
    /// the screen preset's (headings bold, the rest plain). Runs add to these
    /// with their own inline styles, as `.strong` adds to a heading.
    var bold: Bool?
    var italic: Bool?
    var strikethrough: Bool?
    var underline: Bool?
    var subScript: Bool?
    var superScript: Bool?

    var isEmpty: Bool {
        capitalization == nil && fontFamily == nil && fontSize == nil && color == nil && alignment == nil && bold == nil && italic == nil && strikethrough == nil && underline == nil && subScript == nil && superScript == nil
    }

    /// Whether these, a run's own choices, set anything apart from `style`.
    func differs(from style: Self) -> Bool {
        (capitalization != nil && capitalization != (style.capitalization ?? .asTyped))
            || (fontFamily != nil && fontFamily != style.fontFamily)
            || (fontSize != nil && fontSize != style.fontSize)
            || (color != nil && color != style.color)
            || differsInAlignment(from: style)
    }

    /// Left and natural read the same, and a style without an alignment is left.
    func differsInAlignment(from style: Self) -> Bool {
        guard let alignment else { return false }
        func left(_ raw: Int?) -> Int {
            let raw = raw ?? 0
            return raw == 4 ? 0 : raw   // NSTextAlignment.natural reads as .left
        }
        return left(alignment) != left(style.alignment)
    }
}

/// The paragraph styles a manuscript redefined, saved inside it. The Body
/// style's color is the document's text color: headings take it unless they
/// set their own, and quotes mute toward it.
nonisolated struct DocumentStyles: Codable, Hashable, Sendable {
    private var overrides: [ParagraphStyleKey: ParagraphStyleOverride] = [:]

    subscript(key: ParagraphStyleKey) -> ParagraphStyleOverride {
        get { overrides[key] ?? ParagraphStyleOverride() }
        // Emptied styles leave the file, so an untouched one compares equal.
        set { overrides[key] = newValue.isEmpty ? nil : newValue }
    }

    var isEmpty: Bool { overrides.isEmpty }
}

/// A managed bibliography identity, or a legacy external .bib bookmark,
/// stored inside the manuscript.
///
/// The bookmark is app-scoped, so on this Mac the file reopens without asking
/// again even though the sandbox only granted it when it was chosen. Bookmarks
/// mean nothing on another Mac; there `path` still names the file and starts
/// the panel that relinks it.
nonisolated struct BibliographyLink: Codable, Hashable, Sendable {
    var bookmark: Data
    var path: String
    var libraryID: UUID? = nil

    var fileName: String { URL(fileURLWithPath: path).lastPathComponent }

    init(libraryID: UUID, name: String) {
        self.libraryID = libraryID
        bookmark = Data()
        path = name
    }

    /// Call while the sandbox grants `url`, such as right after an open panel.
    init(_ url: URL) throws {
        bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        path = url.standardizedFileURL.path
    }

    /// The file, if this Mac can still reach it. A stale bookmark still
    /// resolves; renew it once access has started.
    func resolve() -> (url: URL, isStale: Bool)? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &isStale) else { return nil }
        return (url, isStale)
    }
}

/// A refusal with a message written for the person who asked.
enum ProjectSetupError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self { case .invalid(let message): message }
    }
}
