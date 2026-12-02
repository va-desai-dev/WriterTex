import AppKit
import SwiftUI
@testable import WriterTex

@main
struct ResearchLibraryChecks {
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL"): \(label)")
            if !condition { failures += 1 }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.bibworkspace")
        let bytes = Data("% Preserve this comment\r\n@string{venue = {Journal}}\r\n@article{one, title = {First}, journal = venue}\r\n".utf8)
        let different = Data("@article{two, title = {Different research}}".utf8)
        var old = BibWorkspacePackage()
        var duplicateIDs: [UUID] = []
        for _ in 0..<6 {
            let name = try old.insert(bytes, named: "Dissertation.bib")
            duplicateIDs.append(old.libraryIDs[name]!)
        }
        for _ in 0..<7 { try old.insert(Data(), named: "References.bib") }
        let variant = try old.insert(different, named: "Dissertation.bib")
        let variantID = old.libraryIDs[variant]!
        try old.insert(bytes, named: "Other Project.bib")
        try old.fileWrapper().write(to: location, options: .atomic, originalContentsURL: nil)

        let store = BibLibraryStore(url: location)
        check(store.errorMessage == nil && store.items.count == 4,
              "Legacy snapshot copies collapse to one library per filename family and exact content")
        check(store.package.names.contains("Dissertation.bib"), "The original unsuffixed name is kept")
        let canonical = store.package.libraryIDs["Dissertation.bib"]!
        check(duplicateIDs.allSatisfy { store.library($0) === store.library(canonical) },
              "Every old library identity still resolves to the surviving bibliography")
        check(store.data(for: variantID) == different, "Copies with different research are kept separate")
        check(store.package.bibliographies["Other Project.bib"] == bytes,
              "Identical content in a differently named project is left alone")

        let source = folder.appendingPathComponent("Dissertation.bib")
        try bytes.write(to: source)
        let first = try store.importBibliographies([source]).first!
        let second = try store.importBibliographies([source, source])
        check(first == canonical && second.allSatisfy { $0 == canonical } && store.items.count == 4,
              "Repeated imports and duplicate files in one batch reuse the existing library")
        check(try Data(contentsOf: source) == bytes, "Imports preserve the original bytes and source file")
        let beforeFailure = store.package
        do {
            _ = try store.importBibliographies([source, folder.appendingPathComponent("missing.bib")])
            check(false, "Missing imports fail")
        } catch { check(store.package == beforeFailure, "A failed batch makes no partial changes") }

        let document = ManuscriptFile()
        document.setManagedLibrary(duplicateIDs.last!, name: "Dissertation 6.bib")
        let session = ManuscriptSession(file: document, fileURL: nil, libraryStore: store)
        defer { session.close() }
        check(session.bibliography.managedID == canonical && session.bibliography.entries.count == 1,
              "A manuscript linked to a removed copy reconnects through its saved identity")
        let updated = Data("@article{new, title = {Updated research}}".utf8)
        try store.update(duplicateIDs.last!, data: updated)
        check(session.bibliography.entries.first?.key == "new" && store.data(for: canonical) == updated,
              "Edits through an old identity update the surviving shared library")

        let blankID = store.createBibliography()!
        let reopened = BibLibraryStore(url: location)
        check(reopened.items.count == 5 && reopened.library(blankID) != nil,
              "The one-time repair does not collapse new bibliographies created intentionally")
        check(duplicateIDs.allSatisfy { reopened.data(for: $0) == updated },
              "Alias identities and edits survive a store restart")
        let beforeWindows = reopened.package
        for _ in 0..<6 { _ = ResearchLibraryModel(store: reopened) }
        check(reopened.package == beforeWindows, "Repeated research window creation never adds libraries")
        check(AppModes.allCases.count == 2, "Only manuscripts and notebooks remain document modes")
        check(AppModes.allCases.allSatisfy { !$0.opens(location) }, "BibWorkspace files are excluded from document-mode recents")

        let damaged = FileWrapper(directoryWithFileWrappers: [:])
        do {
            _ = try BibWorkspacePackage(damaged)
            check(false, "Invalid stores are rejected")
        } catch { check(true, "Invalid stores are rejected instead of opening empty") }
        check(!BibWorkspacePackage.isBibliographyName("../outside.bib"), "Library names cannot escape the container")

        AppDefaults.register()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1250, height: 720),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ResearchLibraryView(model: ResearchLibraryModel(store: reopened)))
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        window.contentView?.layoutSubtreeIfNeeded()
        func containsTable(_ view: NSView) -> Bool { view is NSTableView || view.subviews.contains(where: containsTable) }
        check(window.contentView.map(containsTable) == true, "Research Library still mounts the bibliography browser")
        window.orderOut(nil)
        if failures > 0 { exit(1) }
    }
}
