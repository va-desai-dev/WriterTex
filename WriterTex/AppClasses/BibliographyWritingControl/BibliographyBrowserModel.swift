import AppKit
import Observation
import SwiftUI
import Combine


/// Presentation state and citation actions; BibLibrary owns file access and captures.
@MainActor @Observable
final class BibliographyBrowserModel {
    var search: String = "" {
        didSet { applyFilter() }
    }

    var selection = Set<String>()
    var pendingRemoval = Set<String>()
    /// The keys the manuscript cites, when the list shows only those; nil shows every entry.
    var citedKeys: Set<String>?

    enum Column: Int, CaseIterable {
        case authors, year, title, venue, key, kind

        var title: String {
            switch self {
            case .authors: String(localized: "Author(s)", comment: "Bibliography column header.")
            case .year: String(localized: "Year", comment: "Bibliography column header.")
            case .title: String(localized: "Title", comment: "Bibliography column header.")
            case .venue: String(localized: "Journal/Publisher", comment: "Bibliography column header.")
            case .kind: String(localized: "Type", comment: "Bibliography column header.")
            case .key: String(localized: "Key", comment: "Bibliography column header: the citation key.")
            }
        }
    }

    /// One entry's display strings, indexed by `Column.rawValue`.
    struct Row: Equatable, Identifiable {
        let id: String
        let line: Int
        let cells: [String]
    }

    /// Derived once per document, not per cell: `Citation`'s accessors rebuild
    /// names and dates from its JSON fields on every read.

    private var allRows: [Row] = []
    private(set) var rows: [Row] = []
    private var sortColumn: Column?
    private var sortAscending = true

    private func applyFilter() {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            rows = allRows
            return
        }
        rows = allRows.filter { row in
            row.cells.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }


    func load(_ document: BibDocument?) {
        allRows = (document?.entries ?? []).map { entry in
            let citation = entry.citation
            return Row(id: entry.id, line: entry.line,
                       cells: [citation.nameClean, citation.year ?? String(localized: "n.d.", comment: "Abbreviation for no date in reference metadata."), citation.title,
                               citation.publisher ?? citation.containerTitle ?? "", entry.key,
                               entry.entryType])
        }
        sortRows()
        applyFilter()
    }

    func sort(by column: Column, ascending: Bool) {
        sortColumn = column
        sortAscending = ascending
        sortRows()
        applyFilter()
    }


    private func sortRows() {
        guard let column = sortColumn?.rawValue else { return }
        let ascending = sortAscending
        allRows.sort { lhs, rhs in
            let order = lhs.cells[column].localizedStandardCompare(rhs.cells[column])
            // Ties keep file order, in either direction.
            if order == .orderedSame { return lhs.line < rhs.line }
            return ascending == (order == .orderedAscending)
        }
    }


    func entries(in library: BibLibrary) -> [BibEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = citedKeys.map { keys in library.entries.filter { keys.contains($0.key) } } ?? library.entries
        guard !query.isEmpty else { return entries }
        return entries.filter { entry in
            let citation = entry.citation
            return ([entry.key, citation.title, citation.containerTitle ?? ""]
                    + citation.authors.map(\.display) + citation.editors.map(\.display))
                .contains { $0.localizedStandardContains(query) }
        }
    }

    func citation(ids: Set<String>, in library: BibLibrary) -> String? {
        var seen = Set<String>()
        let keys = library.entries.filter { ids.contains($0.id) }
            .map(\.key).filter { seen.insert($0).inserted }
        return keys.isEmpty ? nil : "[" + keys.map { "@\($0)" }.joined(separator: "; ") + "]"
    }

    @MainActor
    func copyFormattedCitation(ids: Set<String>, in library: BibLibrary) {
        let entries = library.entries.filter { ids.contains($0.id) }
        guard !entries.isEmpty else { return }

        // Always read the latest saved citationStyle ID ("apa", "chicago-author-date", "mla", etc.)
        let activeStyleID = ManuscriptExportSettings.saved.citationStyle
        guard let csl = (try? CitationStyleLibrary.shared.style(activeStyleID))
            ?? (try? CitationStyleLibrary.shared.style("apa")) else { return }

        let citeMarkers = entries.map { "[@\($0.key)]" }.joined(separator: " ")
        let source = NSAttributedString(string: citeMarkers)
        let settings = ManuscriptExportSettings()

        let citationSource = ManuscriptCitationSource(
            style: csl,
            items: entries.map(\.citation),
            referencesTitle: ""
        )

        let (renderedText, _) = ManuscriptPDF.manuscriptText(
            source,
            baseURL: nil,
            style: MarkdownStyleSheet.export(settings.style),
            settings: settings,
            citations: citationSource
        )

        // 5. Strip the inline "[@key]" paragraph at the top so only the bibliography entries remain
        let fullString = renderedText.string as NSString
        let firstNewline = fullString.range(of: "\n")
        let bibRange = firstNewline.location != NSNotFound
            ? NSRange(location: firstNewline.location + 1, length: fullString.length - (firstNewline.location + 1))
            : NSRange(location: 0, length: renderedText.length)
        let bibliographyAttributed = renderedText.attributedSubstring(from: bibRange)

        // 6. Write Zotero-style Rich Text (.rtf) + plain text (.string) to NSPasteboard.general
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        if let rtfData = try? bibliographyAttributed.data(
            from: NSRange(location: 0, length: bibliographyAttributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pasteboard.setData(rtfData, forType: .rtf)
        }

        let plain = bibliographyAttributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
        pasteboard.setString(plain, forType: .string)
    }



    func copy(ids: Set<String>, in library: BibLibrary, source: Bool = false) {
        let text: String?
        if source, let document = library.document {
            let entries = document.entries.filter { ids.contains($0.id) }
            text = entries.isEmpty ? nil : entries.map { document.source(of: $0) }.joined(separator: "\n\n") + "\n"
        } else {
            text = citation(ids: ids, in: library)
        }
        guard let text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }


    func remove(from library: BibLibrary) {
        library.delete(ids: pendingRemoval)
        selection.subtract(pendingRemoval)
        pendingRemoval.removeAll()
    }

    func reset() {
        search = ""
        citedKeys = nil
        selection.removeAll()
        pendingRemoval.removeAll()
    }
}
