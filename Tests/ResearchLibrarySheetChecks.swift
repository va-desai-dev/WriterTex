import AppKit
import SwiftUI
@testable import WriterTex

@main struct ResearchLibrarySheetChecks {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            await run()
            exit(0)
        }
        NSApp.run()
    }

    @MainActor static func run() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BibLibraryStore(url: folder.appendingPathComponent("Library.bibworkspace"))
        let models = [ResearchLibraryModel(store: store), ResearchLibraryModel(store: store)]
        let windows = models.map { model in
            let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1100, height: 720),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ResearchLibraryView(model: model))
            window.makeKeyAndOrderFront(nil)
            return window
        }
        defer { windows.forEach { $0.close() } }
        try? await Task.sleep(for: .milliseconds(300))

        for index in models.indices {
            windows[index].makeKeyAndOrderFront(nil)
            // This is the state the focused Research Library menu command changes.
            models[index].isStylesSheetOpen = true
            for _ in 0..<30 where windows[index].attachedSheet == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            precondition(windows[index].attachedSheet != nil, "CSL browser presents on its library window")
            precondition(windows[1 - index].attachedSheet == nil, "Other library windows remain unchanged")
            models[index].isStylesSheetOpen = false
            for _ in 0..<30 where windows[index].attachedSheet != nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            precondition(windows[index].attachedSheet == nil, "CSL browser dismisses and can be reopened")
        }
        print("Research Library CSL sheets present and dismiss independently in both windows.")
    }
}
