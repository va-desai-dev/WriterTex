import SwiftUI


struct ManuscriptView: View {
    @Bindable var model: FileBrowserModel
    /// Owned by the enclosing SwiftUI view and shared with the header and
    /// footer, which drive and read this editor's text view.
    let session: EditorSession
    var bibliography: BibLibrary? = nil
    /// Swaps text and background: card-colored text on a foreground-colored page.
    @State private var editorIsFocused = true
    /// How far a bottom `safeAreaBar` overlaps the editor.
    @State private var bottomInset: CGFloat = 0
    @Environment(\.undoManager) private var undoManager
    @AppStorage(.paperMode) private var paperMode: PaperMode

    var body: some View {
        // A document keeps its editor through Save As and renames.
        RichMarkdownEditor(richData: model.richData, model: model,
                           editorIsFocused: $editorIsFocused, session: session,
                           fileURL: model.selectedFile,
                           palette: .paper(model.pageColors),
                           paperMode: paperMode,
                           styles: model.styles,
                           undoManager: undoManager,
                           bottomInset: bottomInset)
        .frame(minWidth: 765)
        // SwiftUI keeps a representable inside the safe area, so the
        // NSScrollView would stop short of a bottom bar. Extending it lets
        // the text run under the bar; the measured overlap becomes the
        // scroll view's content inset so the last line still clears it.
        .ignoresSafeArea(.container, edges: .bottom)
        .ignoresSafeArea(.container, edges: .top)
        // The editor's scroll view fills its own page from `palette.page`.
        // Lets the editor resolve its citations to the project's entries.
        .onChange(of: bibliography.map(ObjectIdentifier.init), initial: true) {
            session.bibliography = bibliography
        }
        // The manuscript saves whether it tracks changes; the toolbar toggles the session.
        .onChange(of: model.tracksChanges, initial: true) {
            session.isTrackingChanges = model.tracksChanges
        }
        .onChange(of: session.isTrackingChanges) {
            model.setTracksChanges(session.isTrackingChanges, undoManager: undoManager)
        }
        // Comment threads are saved with the manuscript; the popover and sidebar edit the session's.
        .onChange(of: model.comments, initial: true) {
            if session.comments != model.comments { session.comments = model.comments }
        }
        .onChange(of: session.comments) {
            model.setComments(session.comments, undoManager: undoManager)
        }
    }
}
