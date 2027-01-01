import SwiftUI

struct ResearchLibraryWindow: View {
    @StateObject private var model = ResearchLibraryModel()

    var body: some View {
        ResearchLibraryView(model: model)
            .containerBackground(AppTheme.shared.card, for: .window)
    }
}

extension String {
    var removingPathExtension: String {
        (self as NSString).deletingPathExtension
    }
}

struct ResearchLibraryView: View {
    @ObservedObject var model: ResearchLibraryModel
    @Environment(\.undoManager) private var undoManager
    @State private var showsInspector = true
    @Bindable private var styles = CitationStyleLibrary.shared
    @State private var browser = BibliographyBrowserModel()

    var body: some View {
        CanvasView(toolbarID: "research-library-toolbar", showsInspector: $showsInspector) {
            Group {
                if let library = model.selectedLibrary {
                    BibliographyCanvas(
                        library: library,
                        browser: browser,
                        styleID: styles.selectedID
                    )
                    .id(model.selection)
                    .navigationSubtitle(model.selection ?? "")
                } else {
                    ContentUnavailableView {
                        Label("Build Your Research Library", systemImage: "books.vertical")
                    } description: {
                        Text("Keep multiple bibliographies together and research without opening a manuscript.")
                    } actions: {
                        Button("Import .bib Files…", action: model.chooseBibliographies)
                        Button("New Bibliography", action: model.createBibliography)
                    }
                }
            }
            .toolbar {
                ToolbarSearchField(text: $browser.search, prompt: "Search References...", width: 250)
            }
            .foregroundStyle(AppTheme.shared.foreground)
            .fontDesign(.serif)
        } sidebar: {
            List(model.names, id: \.self, selection: $model.selection) { name in
                Label(name.removingPathExtension, systemImage: "books.vertical").tag(name)
            }
        } inspector: {
            CrossrefSearchTab(citationLibrary: model.selectedLibrary)
                .toolbar(id: "library-inspector") {
                    ToolbarItem(id: "library-commands-menu") {
                        Menu("Bibliographies", systemImage: "books.vertical") {
                            Button("New Bibliography", action: model.createBibliography)
                            Button("Import .bib Files…", action: model.chooseBibliographies)
                            Divider()
                            Picker("Selected Bibliography", selection: $model.selection) {
                                ForEach(model.names, id: \.self) { name in
                                    Text(name.removingPathExtension).tag(Optional(name))
                                }
                            }
                            .disabled(model.names.isEmpty)
                            Divider()
                            Button("Export Selected .bib…", action: model.exportSelection)
                                .disabled(model.selection == nil)
                            Button("Send Safari Captures Here", action: model.captureIntoSelection)
                                .disabled(model.selection == nil)
                        }
                    }
                    ToolbarItem(id: "new-bib") {
                        Button("New Bibliography", action: model.createBibliography)
                    }
                    .hidden()
                    ToolbarItem(id: "import-bib") {
                        Button("Import .bib Files…", action: model.chooseBibliographies)
                    }
                    .hidden()
                    ToolbarItem(id: "bib-selector") {
                        Picker("Selected Bibliography", selection: $model.selection) {
                            ForEach(model.names, id: \.self) { name in
                                Text(name.removingPathExtension).tag(Optional(name))
                            }
                        }
                        .disabled(model.names.isEmpty)
                    }
                    .hidden()
                    ToolbarItem(id: "export-bib") {
                        Button("Export Selected .bib…", action: model.exportSelection)
                            .disabled(model.selection == nil)
                    }
                    .hidden()
                    ToolbarItem(id: "safari-bib") {
                        Button("Send Safari Captures Here", action: model.captureIntoSelection)
                            .disabled(model.selection == nil)
                    }
                    .hidden()
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.flexible)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    ToolbarItem(id: "library-inspector-menu") {
                        Button { showsInspector.toggle() } label: {
                            Label(showsInspector ? String(localized: "Hide Crossref Search") : String(localized: "Show Crossref Search"), systemImage: "sidebar.right")
                                .foregroundStyle(AppTheme.shared.foreground)
                        }
                    }
                }

        }
        .menuCommands(WindowCommandContext(
            workspace: .biblibrary,
            researchLibrary: model,
            researchHasSelection: model.selection != nil
        ))
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) {
            model.undoManager = undoManager
        }
        .alert("Bibliography Error", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: $model.isStylesSheetOpen) {
            CitationStyleBrowser(
                library: styles,
                selection: $styles.selectedID,
                type: .sheet, bib: model.selectedLibrary,
                shownLimit: 200
            )
                .background(AppTheme.shared.card)
                .foregroundStyle(AppTheme.shared.foreground)
                .frame(width: 560, height: 620)
        }
        .onAppear {
            // A removed style falls back to APA.
            if !styles.contains(styles.selectedID) { styles.selectedID = "apa" }
        }
    }

}
