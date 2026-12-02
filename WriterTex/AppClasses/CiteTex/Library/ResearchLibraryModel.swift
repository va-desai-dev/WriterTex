import AppKit
import Combine
import UniformTypeIdentifiers

/// Presentation state for the one app-owned Research Library; opening the
/// window never imports data or creates another document snapshot.
@MainActor
final class ResearchLibraryModel: ObservableObject {
    let store: BibLibraryStore
    weak var undoManager: UndoManager? {
        didSet { for library in libraries.values { library.undoManager = undoManager } }
    }
    @Published var selection: String?
    @Published private(set) var names: [String]
    @Published var errorMessage: String?
    private var libraries: [UUID: BibLibrary] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    @Published var isStylesSheetOpen = false

    init(store: BibLibraryStore? = nil) {
        let store = store ?? .shared
        self.store = store
        names = store.package.names
        selection = names.first
        store.$package.sink { [weak self] package in
            guard let self else { return }
            self.names = package.names
            if self.selection == nil || !self.names.contains(self.selection!) {
                self.selection = self.names.first
            }
        }.store(in: &subscriptions)
        store.$errorMessage.compactMap { $0 }.sink { [weak self] in self?.errorMessage = $0 }
            .store(in: &subscriptions)
    }

    var selectedLibrary: BibLibrary? {
        guard let selection, let id = store.package.libraryIDs[selection],
              let shared = store.library(id) else { return nil }
        if let library = libraries[id] { return library }
        let library = BibLibrary(source: shared, store: store)
        library.undoManager = undoManager
        libraries[id] = library
        return library
    }

    func createBibliography() {
        if let id = store.createBibliography() { selection = store.name(for: id) }
        else { errorMessage = store.errorMessage }
    }

    func chooseBibliographies() {
        if let id = store.chooseBibliographies().last { selection = store.name(for: id) }
    }

    func captureIntoSelection() {
        guard let selection, let id = store.package.libraryIDs[selection] else { return }
        CiteTexTargets.shared.activeID = id
    }

    func exportSelection() {
        guard let selection, let data = store.package.bibliographies[selection] else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Bibliography")
        panel.allowedContentTypes = [.bibTeX]
        panel.nameFieldStringValue = selection
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.write(to: url) }
        catch { errorMessage = error.localizedDescription }
    }
}
