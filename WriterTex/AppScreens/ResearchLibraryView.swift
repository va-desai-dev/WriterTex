import SwiftUI

struct ResearchLibraryWindow: View {
    @StateObject private var model = ResearchLibraryModel()

    var body: some View {
        ResearchLibraryView(model: model)
            .containerBackground(AppTheme.shared.windowBackground, for: .window)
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
            if let library = model.selectedLibrary {
                BibliographyCanvas(
                    library: library,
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
        } sidebar: {
            List(model.names, id: \.self, selection: $model.selection) { name in
                Label(name.removingPathExtension, systemImage: "books.vertical").tag(name)
            }
        } inspector: {
            CrossrefSearchTab(citationLibrary: model.selectedLibrary)
        } exportControl: {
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
        } inspectorMenuContent: {
            Button { showsInspector.toggle() } label: {
                Label(showsInspector ? String(localized: "Hide Crossref Search") : String(localized: "Show Crossref Search"), systemImage: "sidebar.right")
            }
        }
        .searchable(text: $browser.search, placement: .toolbarPrincipal)
        .focusedSceneValue(\.researchLibrary, model)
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
            CitationStyleBrowser(library: styles, selection: $styles.selectedID)
                .background(AppTheme.shared.windowBackground)
                .foregroundStyle(Color.foreground)
                .frame(width: 560, height: 620)
        }
        .onAppear {
            // A removed style falls back to APA.
            if !styles.contains(styles.selectedID) { styles.selectedID = "apa" }
        }
    }

}


private struct ResearchLibraryKey: FocusedValueKey {
    typealias Value = ResearchLibraryModel
}

extension FocusedValues {
    var researchLibrary: ResearchLibraryModel? {
        get { self[ResearchLibraryKey.self] }
        set { self[ResearchLibraryKey.self] = newValue }
    }
}
