import SwiftUI
import UniformTypeIdentifiers

/// Independent document workspaces for writing and analysis.
enum AppModes: String, CaseIterable, Hashable, Sendable, Identifiable {
    case files = "Manuscript"
    case notebook = "Analysis Notebook"

    var localizedLabel: LocalizedStringKey {
        switch self {
            case .files: "Manuscript"
            case .notebook: "Analysis Notebook"
        }
    }

    var id: String { rawValue }

    /// Remove only the retired document type, preserving other recent items and order.
    @MainActor static func removeLegacyWorkspaceRecents() {
        let controller = NSDocumentController.shared
        let recent = controller.recentDocumentURLs
        let retained = recent.filter { $0.pathExtension.lowercased() != "bibworkspace" }
        guard retained.count != recent.count else { return }
        controller.clearRecentDocuments(nil)
        for url in retained.reversed() { controller.noteNewRecentDocumentURL(url) }
    }

    var contentType: UTType {
        switch self {
            case .files: .writerTexManuscript
            case .notebook: .writerTexNotebook
        }
    }

    var newLabel: LocalizedStringKey {
        switch self {
            case .files: "New Manuscript"
            case .notebook: "New Analysis"
        }
    }

    var symbol: String {
        switch self {
            case .files: "doc.richtext"
            case .notebook: "function"
        }
    }

    var icon: Image { Image(systemName: symbol) }

    /// The custom document glyph (asset catalog symbol) for this mode's files.
    var fileIcon: Image {
        switch self {
            case .files: Image("wrtxfile")
            case .notebook:
                Image("wrstatxfile")
        }
    }

    /// Whether `url` is this kind of document.
    ///
    /// The lookup must name the supertype: it defaults to `public.data`, and the
    /// notebook is a package, so a bare lookup yields a dynamic type for `.wrstatx`.
    func opens(_ url: URL) -> Bool {
        let supertype: UTType = contentType.conforms(to: .package) ? .package : .data
        return UTType(filenameExtension: url.pathExtension, conformingTo: supertype)?
            .conforms(to: contentType) == true
    }
    var fileIconColor: Color {
        switch self {
            case .files: Color(NSColor.hex("F45B38"))
            case .notebook: Color(NSColor.hex("A68978"))
        }
    }
    /// A new, untitled document of this kind, in its own window.
    @MainActor func makeNew(with action: NewDocumentAction) {
        switch self {
            case .files: action { ManuscriptFile() }
            case .notebook: action { NotebookFile() }
        }
    }

    var emptyTitle: LocalizedStringKey {
        switch self {
        case .files: "No Recent Manuscripts"
        case .notebook: "No Recent Notebooks"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .files: "A manuscript is one .wrtx file that cites a bibliography from Research Library."
        case .notebook: "A notebook is one .wrstatx file that carries its own CSV datasets."
        }
    }
}
