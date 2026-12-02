import AppKit
import Combine

/// The app owns bibliography data. Manuscripts keep identities and workspaces
/// group those identities; neither owns another copy of the live bibliography.
@MainActor
final class BibLibraryStore: ObservableObject {
    static let shared: BibLibraryStore = {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WriterTex", isDirectory: true)
            .appendingPathComponent("Library.bibworkspace", isDirectory: true)
        let store = BibLibraryStore(url: root, inbox: .writerTex,
                                    registersTargets: true)
        if store.package.names.isEmpty && store.errorMessage == nil {
            _ = store.createBibliography()
        }
        return store
    }()

    struct Item: Identifiable {
        let id: UUID
        let name: String
    }

    let url: URL
    @Published private(set) var package = BibWorkspacePackage()
    @Published var errorMessage: String?
    private var libraries: [UUID: BibLibrary] = [:]
    private let inbox: CiteTexInbox?
    private let registersTargets: Bool
    private var loadFailed = false

    var items: [Item] {
        package.names.compactMap { name in package.libraryIDs[name].map { Item(id: $0, name: name) } }
    }

    init(url: URL, inbox: CiteTexInbox? = nil, registersTargets: Bool = false) {
        self.url = url
        self.inbox = inbox
        self.registersTargets = registersTargets
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                package = try BibWorkspacePackage(FileWrapper(url: url))
            }
            if !package.consolidatedLegacyCopies {
                var repaired = package
                repaired.consolidateLegacyCopies()
                try persist(repaired)
            } else { installLibraries() }
        } catch {
            loadFailed = true
            errorMessage = error.localizedDescription
        }
    }

    func library(_ id: UUID) -> BibLibrary? { package.canonicalID(id).flatMap { libraries[$0] } }

    func name(for id: UUID) -> String? { items.first { $0.id == package.canonicalID(id) }?.name }

    func data(for id: UUID) -> Data? { name(for: id).flatMap { package.bibliographies[$0] } }

    /// Commit to durable storage before notifying readers or acknowledging Safari captures.
    private func persist(_ updated: BibWorkspacePackage) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = FileManager.default.fileExists(atPath: url.path) ? try FileWrapper(url: url) : nil
        try updated.fileWrapper(reusing: existing).write(to: url, options: .atomic, originalContentsURL: url)
        // Subscribers read the value carried by $package, since @Published sends before assignment.
        package = updated
        installLibraries()
    }

    private func installLibraries() {
        for item in items {
            guard let data = package.bibliographies[item.name] else { continue }
            if let library = libraries[item.id] {
                if library.document?.data != data { library.updateDocument(BibDocument(data: data)) }
            } else {
                let library = BibLibrary(document: BibDocument(data: data), id: item.id,
                                         name: item.name, inbox: inbox) { [weak self] document, undoManager in
                    guard let self else { throw CocoaError(.fileNoSuchFile) }
                    try self.update(item.id, data: document.data, undoManager: undoManager)
                }
                libraries[item.id] = library
                if registersTargets {
                    CiteTexTargets.shared.register(library, projectName: String(localized: "Research Library"),
                                                   id: item.id, activate: false)
                }
            }
        }
        if registersTargets {
            let defaults = UserDefaults.standard
            if let saved = defaults.string(forKey: "WriterTex.captureLibrary").flatMap(UUID.init(uuidString:)),
               let canonical = package.canonicalID(saved), canonical != saved {
                defaults.set(canonical.uuidString, forKey: "WriterTex.captureLibrary")
            }
            CiteTexTargets.shared.restorePreferredTarget()
        }
    }

    /// Existing identities always resolve to the app's live library. A package is
    /// a portable snapshot, not permission to overwrite research saved since then.
    func adopt(_ incoming: BibWorkspacePackage, reuseIdentical: Bool = true) throws -> BibWorkspacePackage {
        var updated = package
        var linked = incoming
        for name in incoming.names {
            let id = incoming.libraryIDs[name] ?? UUID()
            if let currentName = updated.names.first(where: { updated.libraryIDs[$0] == updated.canonicalID(id) }) {
                linked.bibliographies[name] = updated.bibliographies[currentName]
                linked.libraryIDs[name] = updated.libraryIDs[currentName]
            } else if reuseIdentical, let existing = updated.identicalLibrary(named: name, data: incoming.bibliographies[name]!) {
                let existingID = updated.libraryIDs[existing]!
                updated.aliases[id] = existingID
                linked.libraryIDs[name] = existingID
            } else {
                let storedName = try updated.insert(incoming.bibliographies[name]!, named: name)
                updated.libraryIDs[storedName] = id
                linked.libraryIDs[name] = id
            }
        }
        if updated != package { try persist(updated) }
        return linked
    }

    func importBibliographies(_ urls: [URL]) throws -> [UUID] {
        var incoming = BibWorkspacePackage()
        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            try incoming.insert(Data(contentsOf: url), named: url.lastPathComponent)
        }
        let linked = try adopt(incoming)
        return linked.names.compactMap { linked.libraryIDs[$0] }
    }

    func chooseBibliographies() -> [UUID] {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import into Research Library")
        panel.allowedContentTypes = [.bibTeX]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return [] }
        do { return try importBibliographies(panel.urls) }
        catch { errorMessage = error.localizedDescription; return [] }
    }

    func createBibliography() -> UUID? {
        do {
            var incoming = BibWorkspacePackage()
            let name = try incoming.insert(Data(), named: "References.bib")
            return try adopt(incoming, reuseIdentical: false).libraryIDs[name]
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func update(_ id: UUID, data: Data, undoManager: UndoManager? = nil) throws {
        guard let name = name(for: id), let previous = package.bibliographies[name] else {
            throw CocoaError(.fileNoSuchFile)
        }
        guard previous != data else { return }
        var updated = package
        updated.bibliographies[name] = data
        try persist(updated)
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] store in
            guard store.data(for: id) == data else {
                store.errorMessage = String(localized: "This bibliography changed in another window. Undo was not applied.")
                store.library(id)?.lastMessage = store.errorMessage
                return
            }
            do { try store.update(id, data: previous, undoManager: undoManager) }
            catch { store.errorMessage = error.localizedDescription }
        }
        undoManager?.setActionName(String(localized: "Edit Bibliography"))
    }
}
