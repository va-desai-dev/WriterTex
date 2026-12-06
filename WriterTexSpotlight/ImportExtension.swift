//
//  ImportExtension.swift
//  WriterTexSpotlight
//
//  Created by Vedant A. Desai on 12/5/26.
//

import AppKit
import CoreSpotlight
import UniformTypeIdentifiers

/// Indexes `.wrtx` manuscripts and `.wrstatx` notebooks: their text, and the
/// provenance WriterTex stamps into each file when it saves. The author comes
/// from the file, never this Mac's settings, so a file someone sent is credited
/// to them.
final class ImportExtension: CSImportExtension {
    override func update(_ attributes: CSSearchableItemAttributeSet, forFileAt contentURL: URL) throws {
        attributes.title = contentURL.deletingPathExtension().lastPathComponent
        let type = (try? contentURL.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        let provenance: DocumentProvenance?
        if type?.conforms(to: .package) == true || contentURL.pathExtension.lowercased() == "wrstatx" {
            provenance = try indexNotebook(at: contentURL, into: attributes)
        } else {
            provenance = try indexManuscript(at: contentURL, into: attributes)
        }
        guard let provenance else { return }
        attributes.authorNames = [provenance.author]
        attributes.contributors = provenance.contributors
        attributes.editors = [provenance.lastModifiedBy]
        attributes.contentCreationDate = provenance.created
        attributes.contentModificationDate = provenance.modified
        attributes.creator = provenance.application
    }

    /// The fields of a `ManuscriptDocument` the index needs, so the text runs
    /// and styles are skipped.
    private struct Manuscript: Decodable {
        let rtfd: Data
        let provenance: DocumentProvenance?
    }

    private func indexManuscript(at url: URL, into attributes: CSSearchableItemAttributeSet) throws -> DocumentProvenance? {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.starts(with: Data("bplist".utf8)) else { return nil }
        let manuscript = try PropertyListDecoder().decode(Manuscript.self, from: data)
        attributes.textContent = NSAttributedString(rtfd: manuscript.rtfd, documentAttributes: nil)?.string
        attributes.keywords = ["manuscript"]
        return manuscript.provenance
    }

    /// The fields of `notebook.json` the index needs.
    private struct Notebook: Decodable {
        struct Step: Decodable { let dataset: String? }
        let steps: [Step]?
        let provenance: DocumentProvenance?
    }

    private func indexNotebook(at url: URL, into attributes: CSSearchableItemAttributeSet) throws -> DocumentProvenance? {
        let datasetsURL = url.appendingPathComponent("Datasets", isDirectory: true)
        let datasets = (try? FileManager.default.contentsOfDirectory(atPath: datasetsURL.path)) ?? []
        var names = Set(datasets.filter { $0.lowercased().hasSuffix(".csv") })
        var provenance: DocumentProvenance?
        if let data = try? Data(contentsOf: url.appendingPathComponent("notebook.json")) {
            let notebook = try JSONDecoder().decode(Notebook.self, from: data)
            names.formUnion((notebook.steps ?? []).compactMap(\.dataset).filter { !$0.isEmpty })
            provenance = notebook.provenance
        }
        attributes.textContent = names.sorted().joined(separator: "\n")
        attributes.keywords = ["notebook", "statistics"]
        return provenance
    }
}
