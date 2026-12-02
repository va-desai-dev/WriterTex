import AppKit
import SwiftUI
@testable import WriterTex

@main
struct SharedBibLibraryChecks {
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL"): \(label)")
            if !condition { failures += 1 }
        }
        func settle(_ done: () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        }
        func citation(_ key: String) -> Citation {
            BibDocument(text: "@article{\(key), title = {\(key)}, doi = {10.1000/\(key)}}").entries[0].citation
        }
        AppDefaults.register()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = CiteTexInbox(directory: root.appendingPathComponent("Inbox"))
        let location = root.appendingPathComponent("Managed/Library.bibworkspace")
        let store = BibLibraryStore(url: location, inbox: inbox)
        let source = root.appendingPathComponent("Papers.bib")
        let original = Data("% A library from Finder\n@article{original, title = {Original}}\n".utf8)
        try original.write(to: source)
        let id = try store.importBibliographies([source])[0]
        let canonical = store.library(id)!
        check(try Data(contentsOf: source) == original, "Import keeps the Finder source unchanged")
        check(store.items.count == 1 && canonical.entries.count == 1, "Import creates a durable app-owned library")

        let workspace = ResearchLibraryModel(store: store)
        workspace.selection = store.name(for: id)
        let member = workspace.selectedLibrary!
        let firstFile = ManuscriptFile()
        let first = ManuscriptSession(file: firstFile, fileURL: nil, libraryStore: store)
        let secondFile = ManuscriptFile()
        let second = ManuscriptSession(file: secondFile, fileURL: nil, libraryStore: store)
        defer { first.close(); second.close() }
        first.bibliography.selectManaged(id)
        second.bibliography.selectManaged(id)
        check(first.bibliography.entries.count == 1 && first.bibliography.fileURL == nil,
              "Manuscripts select a workspace library without exporting or linking a loose file")
        let saved = try firstFile.snapshot(contentType: .writerTexManuscript)
        check(ManuscriptDocument.bibliography(in: saved)?.libraryID == id,
              "The manuscript saves the stable library identity")
        try FileManager.default.removeItem(at: source)
        let reopenFile = ManuscriptFile(contents: saved)
        let reopened = ManuscriptSession(file: reopenFile, fileURL: nil, libraryStore: store)
        defer { reopened.close() }
        check(reopened.bibliography.managedID == id && reopened.bibliography.entries.count == 1,
              "A manuscript reopens its managed library after the source file is deleted")

        first.bibliography.append([citation("fromManuscript")])
        try await settle { member.entries.count == 2 }
        check(second.bibliography.entries.count == 2 && member.entries.count == 2,
              "Manuscript additions immediately reach other manuscripts and the workspace")
        let editor = EditorSession()
        editor.bibliography = first.bibliography
        check(editor.entries(cited: "[@original; @fromManuscript]").count == 2,
              "The manuscript citation resolver reads the active managed bibliography")
        let beforeCapture = store.package
        canonical.becomeCaptureTarget()
        try inbox.append([citation("fromSafari")])
        canonical.acceptCaptures()
        try await settle { (try? inbox.pendingCount()) == 0 }
        check(canonical.entries.count == 3 && first.bibliography.entries.count == 3,
              "Safari captures append directly to the shared bibliography")
        let disk = try BibWorkspacePackage(FileWrapper(url: location))
        check(BibDocument(data: disk.bibliographies[store.name(for: id)!]!).entries.count == 3,
              "Safari inbox removal follows a durable package write")
        check(store.package != beforeCapture,
              "An open workspace snapshot includes changes made through Safari")

        // Switching manuscript destinations does not move a queued write.
        let other = store.createBibliography()!
        first.bibliography.append([citation("queued")])
        first.bibliography.selectManaged(other)
        try await settle { canonical.entries.count == 4 }
        check(store.library(other)?.entries.isEmpty == true && canonical.entries.count == 4,
              "Queued research stays with the library selected when requested")

        let beforeReopen = store.package
        for _ in 0..<6 {
            let window = ResearchLibraryModel(store: store)
            check(window.names.count == store.items.count, "Opening Research Library reads the existing catalog")
        }
        check(store.package == beforeReopen, "Reopening the research window never imports another snapshot")
        second.bibliography.append([citation("whileReopened")])
        try await settle { canonical.entries.count == 5 }
        _ = try store.adopt(beforeCapture)
        check(canonical.entries.count == 5, "An older internal snapshot cannot replace newer research")
        let relaunchedStore = BibLibraryStore(url: location)
        check(relaunchedStore.library(id)?.entries.count == 5,
              "Library identities and captures survive reopening the app store")

        let newMac = BibLibraryStore(url: root.appendingPathComponent("OtherMac/Library.bibworkspace"))
        let missingFile = ManuscriptFile(contents: saved)
        let missing = ManuscriptSession(file: missingFile, fileURL: nil, libraryStore: newMac)
        defer { missing.close() }
        check(missingFile.unreachableBibliography != nil, "A missing managed identity remains available for relinking")
        _ = try newMac.adopt(store.package)
        try await settle { missing.bibliography.entries.count == 5 }
        check(missing.bibliography.entries.count == 5 && missingFile.unreachableBibliography == nil,
              "Importing the accompanying workspace reconnects an already open manuscript")

        let selectionUndo = UndoManager()
        selectionUndo.groupsByEvent = false
        firstFile.undoManager = selectionUndo
        selectionUndo.beginUndoGrouping()
        first.bibliography.selectManaged(id)
        selectionUndo.endUndoGrouping()
        selectionUndo.undo()
        check(first.bibliography.managedID == other, "Undo restores the manuscript's previous managed library")
        selectionUndo.redo()
        check(first.bibliography.managedID == id, "Redo restores the shared bibliography identity")

        // Closing manuscripts never removes the managed capture destination.
        first.close(); second.close(); reopened.close()
        canonical.becomeCaptureTarget()
        try inbox.append([citation("researchOnly")])
        canonical.acceptCaptures()
        try await settle { (try? inbox.pendingCount()) == 0 }
        check(canonical.entries.count == 6, "Safari captures work with every manuscript closed")

        let editUndo = UndoManager()
        editUndo.groupsByEvent = false
        member.undoManager = editUndo
        editUndo.beginUndoGrouping()
        member.append([citation("undoable")])
        try await settle { canonical.entries.count == 7 }
        editUndo.endUndoGrouping()
        canonical.append([citation("otherWindow")])
        try await settle { canonical.entries.count == 8 }
        editUndo.undo()
        check(canonical.entries.count == 8 && store.errorMessage != nil,
              "Undo refuses to overwrite research subsequently added from another window")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: BibLibraryPicker(store: store, onSelect: { _ in }))
        store.errorMessage = nil
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(250))
        let content = window.contentView!
        content.layoutSubtreeIfNeeded()
        if let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/writertex-library-picker.png"))
        }
        window.orderOut(nil)

        // Denied writes must leave both memory and the inbox untouched.
        let blockedRoot = root.appendingPathComponent("Blocked")
        let failingStore = BibLibraryStore(url: blockedRoot.appendingPathComponent("Library.bibworkspace"), inbox: inbox)
        let failingID = failingStore.createBibliography()!
        let failing = failingStore.library(failingID)!
        try FileManager.default.removeItem(at: blockedRoot)
        try Data("not a directory".utf8).write(to: blockedRoot)
        failing.becomeCaptureTarget()
        try inbox.append([citation("keepInInbox")])
        failing.acceptCaptures()
        try await settle { failing.lastMessage?.contains("Could not add captures") == true }
        check(try inbox.pendingCount() == 1 && failing.entries.isEmpty,
              "A failed durable write leaves Safari captures pending and the library unchanged")

        if failures > 0 { exit(1) }
    }
}
