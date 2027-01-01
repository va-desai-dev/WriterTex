import SwiftUI

//MARK: WORKSPACECANVAS
/// A manuscript window. Its session is made once, when the window first
/// appears, because making one claims the file and a CiteTex menu entry.
struct ManuscriptWindow: View {
    let file: ManuscriptFile
    let fileURL: URL?
    @State private var session: ManuscriptSession?

    @EnvironmentObject private var sessionManager: WorkspaceSessionManager
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        // One container, so it appears and disappears once with the window.
        // The placeholder is there to appear: an empty view never does, so
        // the session would never be made.
        ZStack {
            if let session {
                ManuscriptWorkspaceView(session: session)
                    .modifier(BibLibraryChooser(library: session.bibliography))
            } else { Color.clear }
        }
        .onAppear { if session == nil { session = ManuscriptSession(file: file, fileURL: fileURL) } }
        .onChange(of: fileURL) { session?.fileMoved(to: fileURL) }
        .onDisappear { session?.close() }
        .containerBackground(AppTheme.shared.card, for: .window)
        .onAppear {
            sessionManager.activeLibrary = file.library
        }
        .onChange(of: controlActiveState) { _, newState in
            if newState == .key {
                sessionManager.activeLibrary = file.library
            }
        }
    }
}

enum StatsPickables: String, CaseIterable, Identifiable, Hashable, Sendable {

    var id: String { rawValue }

    case words = "Words"
    case sentences = "Sentences"
    case paragraphs = "Paragraphs"
    case pages = "Pages"

    /// The raw value is an identifier; this is what the user reads.
    var displayName: String {
        switch self {
            case .words: String(localized: "Words", comment: "Writing statistic.")
            case .sentences: String(localized: "Sentences", comment: "Writing statistic.")
            case .paragraphs: String(localized: "Paragraphs", comment: "Writing statistic.")
            case .pages: String(localized: "Pages", comment: "Writing statistic.")
        }
    }

    /// This stat's count, formatted, or a dash while there are no statistics.
    func value(in statistics: WritingStatistics?) -> String {
        guard let statistics else { return "—" }
        switch self {
            case .words: return statistics.words.formatted()
            case .sentences: return statistics.sentences.formatted()
            case .paragraphs: return statistics.paragraphs.formatted()
            case .pages: return statistics.pages.formatted()
        }
    }
}

/// One manuscript: its editor, the bibliography it cites, and its writing stats.
struct ManuscriptWorkspaceView: View {
    let session: ManuscriptSession
    @State private var editorSession = EditorSession()
    @State private var writingSubselection: WritingInspectorSubtabs = .citations
    @State private var showsInspector = true
    @State private var sidebarSelection: SidebarTabs = .file
    @Environment(\.undoManager) private var undoManager
    @State private var monitor = WritingStatisticsMonitor()
    @State private var statsState: StatsPickables = .words
    @State private var showsExport = false
    var outputDirectory: (@MainActor @Sendable () async throws -> URL)? = nil

    @State private var headings: [DecodedHeading] = []
    @State private var showsPathMaker = false

    var body: some View {
        CanvasView(toolbarID: "manuscript-toolbar", showsInspector: $showsInspector) {
            ManuscriptView(
                    model: session.editor,
                    session: editorSession,
                    bibliography: session.bibliography
                )
                .overlay(alignment: .top) {
                    InlineTipBanner(tip: AppTip.researchAndEditor(.editorToolbarStyles))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .top) {
                    InlineTipBanner(tip: AppTip.researchAndEditor(.editorToolbarSymbols))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.researchAndEditor(.editorToolbarReview))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.researchAndEditor(.editorToolbarInsert))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.researchAndEditor(.export))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .center) {
                    if editorSession.isZooming {
                        let valueChip = TextZoomer.ZoomLvl(rawValue: editorSession.textZoom)
                        Group {
                            if let label = valueChip?.label {
                                Text(label)
                                    .font(.system(.title3, design: .serif, weight: .bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.ultraThinMaterial, in: Capsule())
                                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                                    .padding(.top, 16)
                                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                            } else {
                                Text(editorSession.textZoom, format: .percent.precision(.fractionLength(0)))
                                    .font(.system(.title3, design: .serif, weight: .bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.ultraThinMaterial, in: Capsule())
                                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                                    .padding(.top, 16)
                                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                            }
                        }
                        .padding(.top, 30)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: editorSession.isZooming)
                .softScrollEdge(for: .bottom)
                .safeAreaBarOrInset(edge: .bottom, alignment: .center) {
                    if editorSession.isFindBarPresented {
                        EditorFindBar(session: editorSession)
                    } else {
                        PaneBar(edge: .bottom, showsDivider: false) {
                            statsMenu
                        }
                    }
                }
                .toolbar(id: "manuscript-toolbar") {
                    RTFToolbar(
                        session: editorSession,
                        showsPathMaker: $showsPathMaker)
                    RTFHiddenInsertableTools(
                        session: editorSession,
                        showsPathMaker: $showsPathMaker,
                        showsExport: $showsExport
                    )
                }
                .foregroundStyle(AppTheme.shared.foreground)
                .fontDesign(.serif)
                .toolbarRole(.editor)
        } sidebar: {
            ManuscriptSidebar(session: session, editor: editorSession, headings: headings, selectedTab: $sidebarSelection)
        } inspector: {
            WritingInspector(
                session: session,
                subselection: $writingSubselection,
                undoManager: undoManager, editor: editorSession
            )
            .toolbar(id: "manuscript-toolbar") {
                ToolbarItem(id: "page-appearance") {
                    PaperDisplayModeToggle()
                }
                ToolbarItem(id: "text-zoom") {
                    TextZoomer(session: editorSession)
                }
                // Both spacers must stay visible by default: the customization
                // sheet only offers Space / Flexible Space for non-hidden ones.
                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.fixed)
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarSpacer(.flexible)
                        .sharedBackgroundVisibility(.hidden)
                }
                ToolbarItem(id: "manuscript-inspector-menu") {
                    LabeledContent("Inspector View") {
                        PanelTabSwitcher(
                            panelName: String(localized: "Inspector"),
                            isShown: $showsInspector,
                            selection: $writingSubselection,
                            tabs: WritingInspectorSubtabs.allCases
                        ) { tab in
                            Label(tab.title, systemImage: tab.icon)
                        }
                    }
                }
            }
        } sidebarMenuContent: { showsSidebar in
            SidebarToggleMenu(
                isShown: showsSidebar,
                selection: $sidebarSelection,
                tabs: SidebarTabs.allCases
            ) { tab in
                Label {
                    Text(tab.title)
                } icon: {
                    if sidebarSelection == tab {
                        Image(systemName: "checkmark")
                    } else {
                        if let image = tab.nsImage {
                            Image(nsImage: image)
                                .tint(AppTheme.shared.foreground)
                        }
                    }
                }
            }
        }
        .menuCommands(WindowCommandContext(
            workspace: .manuscript,
            editor: editorSession,
            showsExport: $showsExport
        ))
        .focusedSceneValue(\.sidebarTabs, SidebarTabsCommandContext(
            tabs: SidebarTabs.allCases,
            selection: $sidebarSelection,
            title: \.title
        ))
        .focusedSceneValue(\.inspectorTabs, SidebarTabsCommandContext(
            tabs: WritingInspectorSubtabs.allCases,
            selection: $writingSubselection,
            title: \.title
        ))
        .sheet(isPresented: $showsExport) {
            ManuscriptExportSheet(
                model: session.editor,
                bibliography: session.bibliography,
                outputDirectory: {
                    [editor = session.editor] in try Self.chooseExportFolder(
                        near: editor.selectedFile
                    )
                },
            )
            .background(AppTheme.shared.card)
        }
        .sheet(isPresented: $showsPathMaker) {
            PathDiagramEditorView() { image in
                editorSession.insertFigure(image: image, alt: String(localized: "Path model"))
            }
            .presentationBackground(AppTheme.shared.card)
        }
        .sheet(item: $editorSession.editingEquation) { draft in
            EquationEditorSheet(draft: draft) { updatedDraft in
                editorSession.commitEquation(updatedDraft)
            }
        }
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) {
            session.file.undoManager = undoManager
            session.bibliography.undoManager = undoManager
        }
        .task(id: session.editor.selectedFile) {
            await monitor.sample(model: session.editor, file: session.editor.selectedFile)
        }
        .task(id: session.editor.selectedFile) {
            await sampleHeadings()
        }
        .id(session.editor.selectedFile)
    }
    /// Re-reads the outline from the live editor once a second, as the writing
    /// counts do. Waits for the editor to attach rather than decoding the file.
    private func sampleHeadings() async {
        while !Task.isCancelled {
            if session.editor.pendingReadableText != nil,
               let text = try? session.editor.manuscriptSnapshot() {
                let found = DecodedHeading.headings(in: text)
                if found != headings { headings = found }
            }
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
        }
    }

    @ViewBuilder
    private var statsMenu: some View {
        let statistics = monitor.file == session.editor.selectedFile ? monitor.statistics : nil
        Menu {
            Picker("Writing Statistics", selection: $statsState) {
                ForEach(StatsPickables.allCases) { stat in
                    Text("\(stat.displayName): \(stat.value(in: statistics))")
                        .tag(stat)
                }
            }
            .labelsHidden()
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                LabeledContent(
                    statsState.displayName,
                    value: statsState.value(in: statistics)
                )
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10))
            }
            .padding(.horizontal)
        }
        .menuStyle(.button)
        .buttonStyle(.glassAltTitleButton)
        .background(.ultraThinMaterial, in: .capsule)
    }

    /// The sandbox lets WriterTex write only where the user points, so an
    /// export asks for its folder, starting beside the manuscript.
    private static func chooseExportFolder(near file: URL?) throws -> URL {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export Here")
        panel.message = String(localized: "Choose the folder for the exported manuscript.")
        panel.directoryURL = file?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { throw CancellationError() }
        return url
    }
}

