import Foundation

/// Who made a WriterTex file and who has saved it since, kept inside the file
/// so it travels with it. Stamped at each save; the Spotlight importer reads
/// it, so this file is also a member of the WriterTexSpotlight target.
nonisolated struct DocumentProvenance: Codable, Hashable, Sendable {
    /// Whoever first saved the file.
    var author: String
    var created: Date
    /// Everyone who has saved the file, in the order they first did, author first.
    var contributors: [String]
    var lastModifiedBy: String
    var modified: Date
    /// The WriterTex that last saved it, such as "WriterTex 1.1 (30)".
    var application: String

    /// `previous`, or a new record for a file never stamped, saved by `name` at `date`.
    static func stamped(_ previous: Self?, by name: String, at date: Date = .now,
                        application: String = Self.currentApplication) -> Self {
        guard var provenance = previous else {
            return Self(author: name, created: date, contributors: [name], lastModifiedBy: name,
                        modified: date, application: application)
        }
        if !provenance.contributors.contains(name) { provenance.contributors.append(name) }
        provenance.lastModifiedBy = name
        provenance.modified = date
        provenance.application = application
        return provenance
    }

    static var currentApplication: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let name = info["CFBundleName"] as? String ?? "WriterTex"
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(name) \(version) (\(build))"
    }
}
