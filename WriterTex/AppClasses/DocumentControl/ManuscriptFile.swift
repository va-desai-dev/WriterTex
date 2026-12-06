import SwiftUI
import UniformTypeIdentifiers
import Combine

/// A `.wrtx` manuscript: one per window. The open editor holds the live text,
/// so saving asks it; `contents` is only what the window opened with.
///
/// It is also where its `BibLibrary` keeps the .bib choice, so the one
/// bibliography a manuscript cites from travels inside the manuscript.
final class ManuscriptFile: ReferenceFileDocument, BibSelectionStoring {
    static var readableContentTypes: [UTType] { [.writerTexManuscript] }

    let contents: Data
    private(set) var bibliography: BibliographyLink?
    /// Who made and saved the file; restamped at each save.
    private(set) var provenance: DocumentProvenance?
    /// The linked .bib's name when this Mac can't reach it, for the relink prompt.
    @Published private(set) var unreachableBibliography: String?

    /// Asked for the text when the system saves.
    weak var editor: FileBrowserModel?
    /// Re-attached on Undo, so the library follows the restored choice.
    weak var library: BibLibrary?
    /// The window's, so choosing a bibliography marks the manuscript edited.
    weak var undoManager: UndoManager?
    var libraryStore: BibLibraryStore?
    /// The .bib this window is reading, held open for the sandbox.
    private var accessed: URL?

    /// Empty for a new manuscript.
    nonisolated init(contents: Data = Data()) {
        self.contents = contents
        bibliography = ManuscriptDocument.bibliography(in: contents)
        provenance = ManuscriptDocument.provenance(in: contents)
    }

    nonisolated convenience init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.init(contents: data)
    }



    func snapshot(contentType: UTType) throws -> Data {
        let text = try editor?.documentContents() ?? contents
        guard !text.isEmpty else { return text }
        // Without an editor, the colors and styles the window opened with are kept.
        let page = editor?.pageColors ?? ManuscriptDocument.pageColors(in: contents) ?? PageColors()
        let styles = editor?.styles ?? ManuscriptDocument.styles(in: contents) ?? DocumentStyles()
        let tracksChanges = editor?.tracksChanges ?? ManuscriptDocument.tracksChanges(in: contents)
        let comments = editor?.comments ?? ManuscriptDocument.comments(in: contents)
        let stamped = DocumentProvenance.stamped(provenance, by: commentAuthorName())
        let saved = try ManuscriptDocument.linking(text, to: bibliography, page: page, styles: styles,
                                                   tracksChanges: tracksChanges, comments: comments,
                                                   provenance: stamped)
        provenance = stamped
        return saved
    }

    nonisolated func fileWrapper(snapshot: Data, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: snapshot)
    }

    isolated deinit {
        accessed?.stopAccessingSecurityScopedResource()
    }

    // MARK: BibSelectionStoring

    var managedLibraryID: UUID? { bibliography?.libraryID }

    func setManagedLibrary(_ id: UUID, name: String) {
        guard !isRestoring else { return }
        let previous = bibliography
        bibliography = BibliographyLink(libraryID: id, name: name)
        access(nil)
        unreachableBibliography = nil
        registerUndo(restoring: previous, named: String(localized: "Choose Bibliography"))
    }

    func bibURL(forProject id: UUID, root: URL) -> URL? { resolveLink() }

    /// Links `url`, or no bibliography, as one undoable change.
    func setBibURL(_ url: URL?, forProject id: UUID, root: URL) {
        guard !isRestoring else { return }
        let previous = bibliography
        if let url {
            guard let link = try? BibliographyLink(url) else {
                library?.lastMessage = String(localized: "WriterTex can’t keep access to \(url.lastPathComponent). Choose it again.")
                return
            }
            bibliography = link
        } else {
            bibliography = nil
        }
        access(url)
        unreachableBibliography = nil
        registerUndo(restoring: previous, named: url == nil ? String(localized: "Remove Bibliography") : String(localized: "Choose Bibliography"))
    }

    /// Set while Undo hands the library a restored choice, which it echoes back.
    private var isRestoring = false

    private func restore(_ link: BibliographyLink?) {
        let current = bibliography
        bibliography = link
        unreachableBibliography = nil
        let url = resolveLink()
        if url == nil { access(nil) }
        isRestoring = true
        library?.restoreSelection()
        isRestoring = false
        registerUndo(restoring: current, named: String(localized: "Choose Bibliography"))
    }

    private func registerUndo(restoring link: BibliographyLink?, named name: String) {
        undoManager?.registerUndo(withTarget: self) { $0.restore(link) }
        undoManager?.setActionName(name)
    }

    /// The linked file, opened for the sandbox, or nil when this Mac can't reach it.
    private func resolveLink() -> URL? {
        guard let bibliography else { return nil }
        if let id = bibliography.libraryID {
            unreachableBibliography = (libraryStore ?? .shared).library(id) == nil ? bibliography.fileName : nil
            return nil
        }
        guard let (url, isStale) = bibliography.resolve() else {
            unreachableBibliography = bibliography.fileName
            return nil
        }
        access(url)
        if isStale, let renewed = try? BibliographyLink(url) { self.bibliography = renewed }
        return url
    }

    private func access(_ url: URL?) {
        guard url != accessed else { return }
        accessed?.stopAccessingSecurityScopedResource()
        accessed = url
        _ = url?.startAccessingSecurityScopedResource()
    }
}

/// What a manuscript window works with: its file, the editor showing it and
/// the bibliography it cites.
@MainActor
@Observable
final class ManuscriptSession {
    let file: ManuscriptFile
    let editor = FileBrowserModel()
    let bibliography: BibLibrary
    private var citeTexTargetID: UUID?

    init(file: ManuscriptFile, fileURL: URL?, libraryStore: BibLibraryStore? = nil) {
        let libraryStore = libraryStore ?? .shared
        self.file = file
        file.libraryStore = libraryStore
        editor.hostDocument(file.contents, at: fileURL)
        file.editor = editor
        bibliography = BibLibrary(
            projectID: UUID(),
            root: fileURL?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser,
            selections: file,
            inbox: .writerTex,
            store: libraryStore
        )
        file.library = bibliography
        citeTexTargetID = CiteTexTargets.shared.register(bibliography, projectName: Self.name(fileURL))
    }

    var title: String { Self.name(editor.selectedFile) }

    private static func name(_ url: URL?) -> String {
        url?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled")
    }

    /// A new .bib at `url`, chosen in a save panel, linked as this manuscript's.
    /// A file already there is linked as it is, never emptied.
    func createBibliography(at url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            try Data().write(to: url, options: .withoutOverwriting)
        }
        bibliography.select(url)
    }

    func fileMoved(to url: URL?) {
        editor.documentMoved(to: url)
        if let citeTexTargetID { CiteTexTargets.shared.rename(citeTexTargetID, to: title) }
    }

    func close() {
        if let citeTexTargetID { CiteTexTargets.shared.unregister(citeTexTargetID) }
        citeTexTargetID = nil
    }
}

struct FlattenedHeading: Identifiable, Equatable {
    let id: Int
    let heading: DecodedHeading
    let depth: Int
    let hasChildren: Bool
    let isExpanded: Bool
}

struct HeadingNode: Identifiable, Equatable {
    let id: Int
    let heading: DecodedHeading
    var children: [HeadingNode]?

    static func buildTree(from flatHeadings: [DecodedHeading]) -> [HeadingNode] {
        var rootNodes: [HeadingNode] = []
        var stack: [HeadingNode] = []

        for heading in flatHeadings {
            let newNode = HeadingNode(id: heading.id, heading: heading, children: nil)

            while let last = stack.last, last.heading.level >= heading.level {
                let completed = stack.removeLast()
                appendNode(completed, to: &stack, roots: &rootNodes)
            }

            stack.append(newNode)
        }

        while let completed = stack.popLast() {
            appendNode(completed, to: &stack, roots: &rootNodes)
        }

        return rootNodes
    }

    private static func appendNode(_ node: HeadingNode, to stack: inout [HeadingNode], roots: inout [HeadingNode]) {
        if var parent = stack.popLast() {
            var kids = parent.children ?? []
            kids.append(node)
            parent.children = kids
            stack.append(parent)
        } else {
            roots.append(node)
        }
    }

    static func flatten(_ nodes: [HeadingNode], collapsedIDs: Set<Int>, depth: Int = 0) -> [FlattenedHeading] {
        var result: [FlattenedHeading] = []
        for node in nodes {
            let children = node.children ?? []
            let hasChildren = !children.isEmpty
            let isExpanded = !collapsedIDs.contains(node.id)

            result.append(
                FlattenedHeading(
                    id: node.id,
                    heading: node.heading,
                    depth: depth,
                    hasChildren: hasChildren,
                    isExpanded: isExpanded
                )
            )

            if hasChildren && isExpanded {
                result.append(contentsOf: flatten(children, collapsedIDs: collapsedIDs, depth: depth + 1))
            }
        }
        return result
    }
}


/// One heading in a manuscript's outline.
struct DecodedHeading: Identifiable, Equatable {
    let level: Int     // 1 through 6
    let text: String   // The heading string
    /// Where the heading starts in the text; unique, so repeated titles stay distinct rows.
    let location: Int
    var id: Int { location }

    /// The headings in editor text, which marks each heading paragraph with `.markdownHeading`.
    static func headings(in text: NSAttributedString) -> [DecodedHeading] {
        var found: [DecodedHeading] = []
        let string = text.string as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length),
                                   options: .byParagraphs) { paragraph, range, _, _ in
            guard range.length > 0,
                  let level = text.attribute(.markdownHeading, at: range.location, effectiveRange: nil) as? Int,
                  (1...6).contains(level),
                  let title = paragraph?.trimmingCharacters(in: .whitespaces), !title.isEmpty
            else { return }
            found.append(DecodedHeading(level: level, text: title, location: range.location))
        }
        return found
    }
}
