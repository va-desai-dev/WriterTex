//
//  BibLibrary.swift
//  WriterTex
//
//  A bibliography reader/editor. Managed libraries own durable data in the app
//  Library; document-local instances forward edits and observe that same data.
//

import Foundation
import AppKit
import Combine

@MainActor
final class BibLibrary: ObservableObject {
    let projectID: UUID
    let projectRoot: URL

    /// The project's chosen .bib, or nil when none is chosen yet.
    @Published private(set) var fileURL: URL?
    @Published private(set) var document: BibDocument?
    @Published private(set) var managedID: UUID?
    @Published private(set) var displayName: String?
    @Published var showsLibraryPicker = false
    weak var undoManager: UndoManager?
    var hasBibliography: Bool { document != nil || fileURL != nil }
    var libraryStore: BibLibraryStore { store ?? .shared }
    private var store: BibLibraryStore?
    private var source: BibLibrary?
    private var sourceSubscriptions: Set<AnyCancellable> = []
    private var storeSubscription: AnyCancellable?
    /// Captures from the Safari extension not yet written to a .bib.
    @Published private(set) var pendingCaptures = 0
    @Published private(set) var isCaptureTarget = false
    @Published var lastMessage: String?


    /// When true, captures land in the .bib the moment they arrive. When
    /// false, the browser shows a banner and waits for `acceptCaptures()`.
    var autoAcceptCaptures: Bool

    var entries: [BibEntry] { document?.entries ?? [] }

    private let inbox: CiteTexInbox?
    private let selections: any BibSelectionStoring
    private var fileWatch: FileWatcher?
    private var inboxWatch: FileWatcher?
    private var loadTask: Task<Void, Never>?
    /// Edits run one at a time, in order: each re-reads the file, and two
    /// overlapping read-modify-writes would lose one of the edits.
    private var editQueue: Task<Void, Never>?
    /// Package libraries commit through their document instead of writing a loose file.
    private var saveDocument: ((BibDocument, UndoManager?) throws -> Void)?

    init(document: BibDocument, id: UUID, name: String?, inbox: CiteTexInbox?,
         onChange: @escaping (BibDocument, UndoManager?) throws -> Void) {
        projectID = id
        projectRoot = URL(fileURLWithPath: "/")
        selections = BibSelectionStore()
        self.inbox = inbox
        autoAcceptCaptures = true
        self.document = document
        managedID = id
        displayName = name
        saveDocument = onChange
        watchInbox()
    }

    convenience init(source: BibLibrary, store: BibLibraryStore) {
        self.init(projectID: UUID(), root: store.url, inbox: nil, store: store)
        attachLibrary(source)
    }

    private func attachLibrary(_ library: BibLibrary) {
        fileWatch?.stop()
        fileWatch = nil
        loadTask?.cancel()
        sourceSubscriptions.removeAll()
        source = library
        fileURL = nil
        managedID = library.managedID
        displayName = library.displayName
        library.$document.sink { [weak self] in self?.document = $0 }.store(in: &sourceSubscriptions)
        library.$lastMessage.sink { [weak self] in self?.lastMessage = $0 }.store(in: &sourceSubscriptions)
        if isCaptureTarget, let managedID {
            UserDefaults.standard.set(managedID.uuidString, forKey: "WriterTex.captureLibrary")
        }
        inboxChanged()
    }

    func selectManaged(_ id: UUID) {
        guard let library = libraryStore.library(id) else {
            lastMessage = String(localized: "This bibliography is not in WriterTex’s Research Library.")
            return
        }
        selections.setManagedLibrary(id, name: library.displayName ?? "References")
        attachLibrary(library)
    }

    func restoreSelection() {
        let restoredURL = selections.bibURL(forProject: projectID, root: projectRoot)
        if let id = selections.managedLibraryID {
            if let library = libraryStore.library(id) { attachLibrary(library) }
            else { attach(nil) }
        } else {
            attach(restoredURL)
        }
    }

    func updateDocument(_ document: BibDocument?) {
        self.document = document
    }

    /// The library that receives Safari captures. There is one inbox and
    /// possibly several open projects; the capture belongs in exactly one.
    private static weak var captureTarget: BibLibrary?
    private static var captureQueue: Task<Void, Never>?

    /// - Parameters:
    ///   - projectID: The host's stable project identity; the .bib choice is
    ///     remembered under it.
    ///   - root: The manuscript's folder; paths are shown relative to it.
    ///   - selections: the selected citations in the library pane.
    ///  - inbox: Pass nil for a plain viewer with no Safari capture.
    ///  - autoAcceptCaptures: automatically captures inbound citations from the Safari extension
    ///  - store: the stored citation container/model class.
    init(projectID: UUID,
                root: URL,
                selections: any BibSelectionStoring = BibSelectionStore(),
                inbox: CiteTexInbox? = CiteTexInbox(),
                autoAcceptCaptures: Bool = true,
                store: BibLibraryStore? = nil) {
        self.projectID = projectID
        self.projectRoot = root
        self.selections = selections
        self.inbox = inbox
        self.autoAcceptCaptures = autoAcceptCaptures
        self.store = store
        watchInbox()
        restoreSelection()
        storeSubscription = store?.$package.sink { [weak self] package in
            guard let self, self.source == nil, let id = self.selections.managedLibraryID,
                  package.canonicalID(id) != nil else { return }
            // Store publishes before installing newly imported libraries.
            Task { [weak self] in
                guard let self, self.source == nil else { return }
                self.restoreSelection()
            }
        }
    }

    private func watchInbox() {
        if let inbox {
            do {
                try inbox.prepare()
                inboxWatch = FileWatcher(url: inbox.fileURL) { [weak self] in self?.inboxChanged() }
                inboxWatch?.start()
            } catch {
                lastMessage = String(localized: "CiteTex inbox unavailable: \(error.localizedDescription)")
            }
            refreshPending()
        }
    }

    isolated deinit {
        fileWatch?.stop()
        inboxWatch?.stop()
        loadTask?.cancel()
    }

    // MARK: - Choosing the file

    /// Use `url` as this project's bibliography and remember the choice.
    /// Pass nil to clear it.
    func select(_ url: URL?) {
        let url = url?.standardizedFileURL
        selections.setBibURL(url, forProject: projectID, root: projectRoot)
        attach(url)
    }

    /// The chooser offers managed libraries as well as importing a file from Finder.
    func chooseOtherFile() { showsLibraryPicker = true }

    /// The path as the picker shows it: relative inside the project.
    func displayPath(_ url: URL) -> String {
        BibSelectionStore.relativePath(of: url, root: projectRoot)
    }

    private func attach(_ url: URL?) {
        guard url != fileURL || source != nil || managedID != nil else { return }
        sourceSubscriptions.removeAll()
        source = nil
        managedID = nil
        displayName = url?.lastPathComponent
        fileWatch?.stop()
        fileWatch = nil
        loadTask?.cancel()
        fileURL = url
        document = nil
        lastMessage = nil
        guard let url else { return }

        fileWatch = FileWatcher(url: url) { [weak self] in self?.reload() }
        fileWatch?.start()
        reload()
        inboxChanged()
    }

    // MARK: - Reading

    /// Re-reads the file. Parsing runs off the main thread; a large .bib takes
    /// a moment to decode all its LaTeX.
    func reload() {
        guard let url = fileURL else { return }
        loadTask?.cancel()
        loadTask = Task {
            do {
                let data = try await Self.read(url)
                let doc = await Task.detached(priority: .userInitiated) { BibDocument(data: data) }.value
                guard !Task.isCancelled, url == fileURL else { return }
                document = doc
            } catch is CancellationError {
            } catch {
                guard url == fileURL else { return }
                document = nil
                lastMessage = String(localized: "Could not read \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Editing

    func append(_ citations: [Citation]) {
        let target = source ?? self
        let manager = undoManager
        enqueue {
            do {
                try await target.apply(undoManager: manager) { $0.append(citations).summary }
            } catch {
                self.lastMessage = error.localizedDescription
            }
        }
    }

    func delete(ids: Set<String>) {
        let target = source ?? self
        let manager = undoManager
        enqueue {
            do {
                try await target.apply(undoManager: manager) { doc in
                    let n = doc.remove(ids: ids)
                    return n > 0 ? String(localized: "Removed \(n) entries.") : nil
                }
            } catch {
                self.lastMessage = error.localizedDescription
            }
        }
    }

    /// Rewrites one entry in place; the rest of the file is untouched.
    /// `original` is the entry's source when editing began.
    func replace(id: String, original: String, with replacement: String) {
        let target = source ?? self
        let manager = undoManager
        enqueue {
            do {
                try await target.apply(undoManager: manager) { doc in
                    doc.replace(id: id, expected: original, with: replacement)
                        ? String(localized: "Saved @\(id).")
                        : String(localized: "@\(id) changed on disk; reopen it to edit.")
                }
            } catch {
                self.lastMessage = error.localizedDescription
            }
        }
    }

    private func enqueue(_ edit: @escaping @MainActor () async -> Void) {
        let previous = editQueue
        editQueue = Task {
            await previous?.value
            await edit()
        }
    }

    /// Every edit starts from the file as it is *now*, not from the last load:
    /// the user may have saved from the editor a moment ago, inside the
    /// watcher's debounce window, and that edit must not be overwritten.
    private func apply(undoManager: UndoManager? = nil, _ body: (inout BibDocument) -> String?) async throws {
        if let saveDocument {
            guard var doc = document else { throw CocoaError(.fileNoSuchFile) }
            let before = doc.text
            let message = body(&doc)
            if doc.text != before { try saveDocument(doc, undoManager) }
            document = doc
            if let message { lastMessage = message }
            return
        }
        guard let url = fileURL else { return }
        loadTask?.cancel()
        var doc: BibDocument
        do {
            doc = BibDocument(data: try await Self.read(url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            doc = BibDocument(text: "")       // chosen but not created yet
        }
        let before = doc.text
        let message = body(&doc)
        if doc.text != before { try await Self.write(doc.data, to: url) }
        guard url == fileURL else { return }
        document = doc
        if let message { lastMessage = message }
    }

    @concurrent nonisolated private static func read(_ url: URL) async throws -> Data {
        try Data(contentsOf: url)
    }

    /// In place, not atomically: the sandbox grants a manuscript's .bib, not
    /// its folder, so there is nowhere to put the temporary file an atomic
    /// write needs.
    @concurrent nonisolated private static func write(_ data: Data, to url: URL) async throws {
        try data.write(to: url)
    }

    // MARK: - CiteTex captures

    /// Make this project the one Safari captures go to. Call when its window
    /// becomes key — not when it resigns: while the user is in Safari no
    /// TypeNBash window is key, and the last one used should still receive.
    func becomeCaptureTarget() {
        guard inbox != nil, Self.captureTarget !== self else { return }
        Self.captureTarget?.isCaptureTarget = false
        Self.captureTarget = self
        isCaptureTarget = true
        inboxChanged()
    }

    /// Moves every waiting capture into this project's .bib. A capture leaves
    /// the inbox only once the .bib write has succeeded.
    func acceptCaptures() {
        let target = source ?? self
        let previous = Self.captureQueue
        Self.captureQueue = Task {
            await previous?.value
            guard Self.captureTarget === self, let inbox = self.inbox else { return }
            guard target.hasBibliography else {
                self.lastMessage = String(localized: "Choose a bibliography to receive captured citations.")
                return
            }
            do {
                let captured = try inbox.pending()
                guard !captured.isEmpty else { return }
                try await target.apply { doc in doc.append(captured).summary }
                try inbox.discard(keys: Set(captured.map(\.id)))
            } catch {
                self.lastMessage = String(localized: "Could not add captures: \(error.localizedDescription)")
            }
            self.refreshPending()
        }
    }

    private func inboxChanged() {
        refreshPending()
        if autoAcceptCaptures, isCaptureTarget, hasBibliography, pendingCaptures > 0 {
            acceptCaptures()
        }
    }

    private func refreshPending() {
        pendingCaptures = (try? inbox?.pendingCount()) ?? 0
    }

    // MARK: - Finder

    func revealInFinder() {
        guard let url = fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
