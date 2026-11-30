import AppKit
import SwiftUI
@testable import WriterTex

/// Runs SwiftUI's real window/toolbar bridge, including AppKit toolbar-family updates.
@main struct NotebookToolbarChecks: App {
    @MainActor @Observable final class State {
        var showsNotebook = true
        var showsInspector = false
        var selection: String? = "sample.csv"
        var importing = false
        let session = EditorSession()
        let model: NotebookModel
        let dataset = CSVDataset(CSVTable(columns: ["Value"], rows: [["1"], ["2"]]))

        init() {
            let file = NotebookFile()
            file.package.datasets["sample.csv"] = Data("Value\n1\n2\n".utf8)
            model = NotebookModel(file: file)
        }
    }

    // Match the workspace's mode-dependent content with externally driven state.
    // Use the production shell, toolbar, export controls and data grid throughout.
    struct NotebookFixture: View {
        @Bindable var state: State
        var body: some View {
            CanvasView(toolbarID: "notebook-toolbar", showsInspector: $state.showsInspector) {
                if state.showsNotebook {
                    NotebookView(model: state.model)
                } else {
                    CSVPreviewView(dataset: state.dataset, session: state.session)
                }
            } sidebar: {
                NotebookSidebar(model: state.model, selection: $state.selection,
                                showsNotebook: $state.showsNotebook, isImporting: $state.importing)
            } inspector: {
                Text("Dataset Inspector")
            } editorToolbar: {
                NotebookAddStepMenu(model: state.model, onMutate: { _ in }, onPick: { _ in },
                                    selection: $state.selection, showsNotebook: $state.showsNotebook,
                                    isImporting: $state.importing)
            } exportControl: {
                if state.showsNotebook {
                    NotebookActions(model: state.model, notebookURL: nil)
                } else {
                    TableDataMenu(session: state.session)
                }
            } inspectorMenuContent: {
                Button("Inspector") { state.showsInspector.toggle() }
            }
            .tint(AppTheme.shared.accent)
            .containerBackground(AppTheme.shared.windowBackground, for: .window)
        }
    }

    @MainActor static let first = State()
    @MainActor static let second = State()
    @MainActor static let third = State()
    @MainActor static var started = false

    init() {
        setbuf(stdout, nil)
        AppDefaults.register()
    }

    var body: some Scene {
        Window("Toolbar Check A", id: "first") {
            Driver()
        }
        .defaultSize(width: 1400, height: 720)
        WindowGroup("Toolbar Check B", id: "second", for: Int.self) { number in
            NotebookFixture(state: number.wrappedValue == 2 ? Self.third : Self.second)
                .navigationTitle("Toolbar Check B \(number.wrappedValue ?? 1)")
        }
        .defaultSize(width: 1400, height: 720)
        Window("Toolbar Check Manuscript", id: "manuscript") {
            ManuscriptWindow(file: ManuscriptFile(), fileURL: nil)
        }
        .defaultSize(width: 1400, height: 720)
    }

    struct Driver: View {
        @Environment(\.openWindow) var openWindow
        var body: some View {
            NotebookFixture(state: NotebookToolbarChecks.first)
                .task {
                    guard !NotebookToolbarChecks.started else { return }
                    NotebookToolbarChecks.started = true
                    await NotebookToolbarChecks.run(openWindow: openWindow)
                }
        }
    }

    @MainActor static func settle() async {
        try? await Task.sleep(for: .milliseconds(180))
        for window in NSApp.windows { window.contentView?.layoutSubtreeIfNeeded() }
    }

    @MainActor static func window(_ title: String) -> NSWindow {
        guard let window = NSApp.windows.first(where: { $0.title == title && $0.isVisible }) else {
            fatalError("Missing test window: \(title)")
        }
        return window
    }

    @MainActor static func verify(_ window: NSWindow, workspace: String) -> NSToolbarItem {
        guard let toolbar = window.toolbar else { fatalError("SwiftUI did not create a native toolbar") }
        let ids = toolbar.items.map(\.itemIdentifier.rawValue)
        let appIDs = ids.filter { !$0.hasPrefix("NSToolbar") }
        precondition(Set(appIDs).count == appIDs.count, "Duplicate toolbar item: \(ids)")
        let exportID = "\(workspace)-toolbar.export"
        precondition(ids.filter { $0 == exportID }.count == 1, "Export item missing or duplicated: \(ids)")
        precondition(ids.contains("\(workspace)-toolbar.inspector"), "Inspector toggle disappeared")
        precondition(!ids.contains(workspace == "notebook" ? "paragraph-styles" : "nav-content"),
                     "Toolbar items leaked between workspace types")
        let boundaries = toolbar.items.indices.filter { toolbar.items[$0] is NSTrackingSeparatorToolbarItem }
        precondition(boundaries.count == 2, "Each pane must retain its native toolbar boundary")
        let editorID = workspace == "notebook" ? "missing-data-field" : "zoom-scale"
        precondition(ids.firstIndex(of: editorID)! > boundaries[0] && ids.firstIndex(of: editorID)! < boundaries[1],
                     "Editor controls escaped their pane")
        precondition(ids.firstIndex(of: exportID)! > boundaries[1], "Export controls escaped the inspector pane")
        return toolbar.items.first { $0.itemIdentifier.rawValue == exportID }!
    }

    @MainActor static func run(openWindow: OpenWindowAction) async {
        await settle()
        let a = window("Toolbar Check A")
        let firstExport = verify(a, workspace: "notebook")
        if ProcessInfo.processInfo.environment["TOOLBAR_INSPECT"] == "1" {
            NSApp.activate()
            a.makeKeyAndOrderFront(nil)
            print("READY: manual inspector appearance check")
            try? await Task.sleep(for: .seconds(45))
        }
        second.showsNotebook = false
        openWindow(id: "second", value: 1)
        openWindow(id: "second", value: 2)
        openWindow(id: "manuscript")
        await settle()
        let b = window("Toolbar Check B 1")
        let c = window("Toolbar Check B 2")
        let manuscript = window("Toolbar Check Manuscript")
        let secondExport = verify(b, workspace: "notebook")
        let thirdExport = verify(c, workspace: "notebook")
        _ = verify(manuscript, workspace: "manuscript")
        precondition([a, b, c, manuscript].allSatisfy { $0.toolbar?.allowsUserCustomization == false },
                     "Pane toolbars must not opt into AppKit's shared customization family")
        print("PASS: three notebooks (including two in one window group) and a manuscript have independent pane toolbars")

        for cycle in 0..<24 {
            first.showsNotebook.toggle()
            second.showsNotebook = cycle.isMultiple(of: 3)
            third.showsNotebook = !second.showsNotebook
            first.showsInspector = cycle.isMultiple(of: 2)
            second.showsInspector = cycle.isMultiple(of: 3)
            (cycle.isMultiple(of: 2) ? a : b).makeKeyAndOrderFront(nil)
            a.setContentSize(NSSize(width: cycle.isMultiple(of: 2) ? 1000 : 1400, height: 720))
            await settle()
            precondition(verify(a, workspace: "notebook") === firstExport, "Mode changes replaced export item A")
            precondition(verify(b, workspace: "notebook") === secondExport, "Mode changes replaced export item B")
            precondition(verify(c, workspace: "notebook") === thirdExport, "Mode changes replaced export item C")
            _ = verify(manuscript, workspace: "manuscript")
        }
        print("PASS: 24 mode/inspector/resize cycles preserve exactly one export item per window")
        for _ in 0..<4 {
            window("Toolbar Check B 1").close()
            window("Toolbar Check Manuscript").close()
            await settle()
            openWindow(id: "second", value: 1)
            openWindow(id: "manuscript")
            await settle()
            _ = verify(window("Toolbar Check B 1"), workspace: "notebook")
            _ = verify(c, workspace: "notebook")
            _ = verify(window("Toolbar Check Manuscript"), workspace: "manuscript")
            _ = verify(a, workspace: "notebook")
        }
        print("PASS: repeated window creation and closure without duplicate toolbar exceptions")
        exit(0)
    }

}
