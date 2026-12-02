//
//  WriterTexApp.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 9/12/26.
//

import SwiftUI
import Combine

enum ActiveWorkspaceType {
    case welcome
    case manuscript
    case notebook
    case settings
    case biblibrary
}

struct WorkspaceTypeKey: FocusedValueKey {
    typealias Value = ActiveWorkspaceType
}

extension FocusedValues {
    var workspaceType: ActiveWorkspaceType? {
        get { self[WorkspaceTypeKey.self] }
        set { self[WorkspaceTypeKey.self] = newValue }
    }
}

final class WorkspaceSessionManager: ObservableObject {
    @Published var activeLibrary: BibLibrary?
}



// 1. This reads your Xcode Organizer version automatically
public struct AppVersion {
    public static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    }

    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    }
}

@main
struct WriterTexApp: App {
    @NSApplicationDelegateAdaptor(WriterTexAppDelegate.self) private var appDelegate
    @State private var citeTex = CiteTexTargets.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var sessionManager = WorkspaceSessionManager()

    static let welcomeID = "welcome"

    init() {
        AppDefaults.register()
        _ = BibLibraryStore.shared
    }

    var body: some Scene {
        Window("Welcome to WriterTex", id: Self.welcomeID) {
            EntryView()
                .tint(Color.accentColor)
                .focusedSceneValue(\.workspaceType, .welcome)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) { NewDocumentCommands() }
            TextEditingCommands()
            // Always installed; each decides from the key window's workspace whether
            // to show itself. Reading focus here instead would re-evaluate every scene
            // whenever the key window changes, rebuilding windows mid-open.
            ManuscriptCommands()
            NotebookCommands()
            ResearchLibraryCommands()
            // View ▸ Show/Hide Sidebar (⌃⌘S) and Inspector (⌃⌘I), handled
            // natively by NavigationSplitView and `.inspector`.
            SidebarCommands()
            SidebarTabCommands()
            InspectorTabCommands()
            InspectorCommands()
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    openWindow(id: "settings")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
        DocumentGroup(newDocument: { ManuscriptFile() }) { file in
            ManuscriptWindow(file: file.document, fileURL: file.fileURL)
                .environmentObject(sessionManager) // <-- Add this modifier here
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .manuscript)
        }
        .defaultSize(width: 1100, height: 720)
        DocumentGroup(newDocument: { NotebookFile() }) { file in
            NotebookWindow(file: file.document, fileURL: file.fileURL)
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .notebook)
        }
        .defaultSize(width: 1100, height: 720)
        WindowGroup("Research Library", id: "research-library") {
            ResearchLibraryWindow()
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .biblibrary)
        }
        .defaultSize(width: 1100, height: 720)
        MenuBarExtra("CiteTex", systemImage: "safari", isInserted: .constant(!citeTex.targets.isEmpty)) {
            CiteTexMenu(targets: citeTex)
        }
        Window("WriterTex Settings", id: "settings") {
            IDESettingsView()
                .background(AppTheme.shared.windowBackground)
                .tint(Color.accentColor)
                .focusedSceneValue(\.workspaceType, .settings)
        }
        .persistentSystemOverlays(.automatic)
        .restorationBehavior(.disabled)
        .windowResizability(.contentSize)

        // Standard titlebar on purpose: `.hiddenTitleBar` makes the content view
        // full-size, which slides the panes' NSScrollViews under the titlebar and
        // AppKit then draws its hard scroll-edge pocket over them — something
        // `.scrollEdgeEffectHidden`/`.soft` can't reach.
    }
}
public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// The notebook's analyses and data mutations. They open the key notebook
/// window's composer or mutation sheet, and are disabled while no notebook
/// window with data is in front.
private struct NotebookCommands: Commands {
    @FocusedValue(\.notebookSession) private var model
    @FocusedValue(\.notebookComposing) private var composing
    @FocusedValue(\.notebookMutating) private var mutating
    @FocusedValue(\.notebookImporting) private var importing
    @FocusedValue(\.notebookExporter) private var exporter
    @FocusedValue(\.workspaceType) private var workspace

    private var hasData: Bool { !(model?.availableDatasets.isEmpty ?? true) }

    private func onPick(_ kind: AnalysisOperationKind) { composing?.wrappedValue = kind }

    @ViewBuilder
    private func familyMenu(_ family: AnalysisOperationKind.Family) -> some View {
        Menu {
            ForEach(family.kinds) { kind in
                Button(kind.title) { onPick(kind) }
            }
        } label: {
            Label(family.displayName, systemImage: family.systemImage)
        }
        .disabled(!hasData)
    }

    private var corrTests: [AnalysisOperationKind.Family] {
        [.regression, .correlate]
    }
    private var compMeans: [AnalysisOperationKind.Family] {
        [.compareMeans, .categorical]
    }

    @ViewBuilder
    private func combineMenu(_ families: [AnalysisOperationKind.Family], title: LocalizedStringKey, symbol: String) -> some View {
        Menu {
            ForEach(families, id: \.self) { family in
                ForEach(family.kinds) { kind in
                    Button(kind.title) { onPick(kind) }
                }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
        .disabled(!hasData)
    }

    var body: some Commands {
        if workspace == .notebook {
            CommandMenu("Analyze") {
                Button("Run All") {
                    if let model { Task { await model.runAll() } }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!(model.map { model in model.steps.contains { model.canRun($0) } && model.runningSteps.isEmpty } ?? false))
                Divider()
                Menu {
                    ForEach(DataMutation.allCases) { mutation in
                        Button(mutation.displayName + "…") { mutating?.wrappedValue = mutation }
                    }
                } label: {
                    Label("Compute", systemImage: "function")
                }
                .disabled(!hasData)
                Divider()

                familyMenu(.describe)
                combineMenu(compMeans, title: "Compare", symbol: "chart.pie")
                combineMenu(corrTests, title: "Correlate", symbol: "chart.dots.scatter")
            }
            CommandGroup(after: .importExport) {
                Button("Import CSV…") { importing?.wrappedValue = true }
                    .disabled(importing == nil)
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Button("Export to New Manuscript…") { exporter?.exportManuscript() }
                    .disabled(model?.results.isEmpty ?? true)
                    .keyboardShortcut("e", modifiers: .option)
                Button("Export as Markdown Report…") { exporter?.exportReport() }
                    .disabled(model?.results.isEmpty ?? true)
                    .keyboardShortcut("e", modifiers: [.option, .shift])
                Button("Export R Script…") { exporter?.exportRScript() }
                    .disabled(model?.steps.isEmpty ?? true)
                    .keyboardShortcut("e", modifiers: [.command, .option])
            }
        }
    }
}

/// The manuscript editor's own commands. They act on the key window's editor
/// and are disabled while no manuscript window is in front.
private struct ManuscriptCommands: Commands {
    @FocusedValue(\.editorSession) private var session
    @FocusedValue(\.showsExport) private var showsExport
    @FocusedValue(\.workspaceType) private var workspace
    @Environment(\.openWindow) private var openWindow


    var body: some Commands {
        if workspace == .manuscript {
            CommandGroup(after: .importExport) {
                Button("Export…") { showsExport?.wrappedValue = true }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(showsExport == nil)
            }
            CommandGroup(after: .textEditing) {
                Button("Insert Citation…") { session?.insertCitation() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(session?.hasManuscriptEditor != true)
            }
            CommandGroup(after: .pasteboard) {
                Button {
                    session?.promptInsertFigure()
                } label: {
                    Label("Insert Figure", systemImage: "photo.badge.plus")
                }
                .disabled(!(session?.canInsertTable ?? false))
                .help("Insert Figure")
                Button { session?.insertTable() } label: {
                    Label("Insert Table", image: "table.fill.plus")
                }
                .disabled(!(session?.canInsertTable ?? false))
                .help("Insert Table")
            }
            CommandMenu("Format") {
                Menu("Font") {
                    inlineStyleToggle("Bold", .strong)
                        .keyboardShortcut("b", modifiers: .command)
                    inlineStyleToggle("Italic", .emphasis)
                        .keyboardShortcut("i", modifiers: .command)
                    inlineStyleToggle("Underline", .underline)
                        .keyboardShortcut("u", modifiers: .command)
                    Divider()
                    inlineStyleToggle("Strikethrough", .strikethrough)
                        .keyboardShortcut("x", modifiers: [.command, .shift])
                    inlineStyleToggle("Monospaced", .code)
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    inlineStyleToggle("Highlight", .highlight)
                        .keyboardShortcut("h", modifiers: [.command, .shift])
                    Divider()
                    inlineStyleToggle("Subscript", .subScript)
                        .keyboardShortcut("+", modifiers: [.command, .shift])
                    inlineStyleToggle("Superscript", .superScript)
                        .keyboardShortcut("-", modifiers: [.command, .shift])
                }
                Menu("Text") {
                    ForEach(1...6, id: \.self) { level in
                        Toggle(
                            isOn: Binding(
                                get: {
                                    !(
                                        (session?.isBlockQuote ?? false) || (session?.isCodeBlock ?? false)
                                    ) && session?.selectedListKind == nil && session?.selectedHeadingLevel == level
                                },
                                set: { isOn in
                                    session?.setHeadingLevel(isOn ? level : 0)
                                }
                            )
                        ) {
                            Text("Heading \(level)")
                        }
                        .keyboardShortcut(KeyEquivalent(Character("\(level)")), modifiers: [.command, .option])
                        .disabled(session?.hasManuscriptEditor != true || session?.canSetHeadingLevel != true)
                    }
                    Toggle(
                        "Body",
                        isOn: Binding(
                            get: {
                                !(
                                    (session?.isBlockQuote ?? false) || (session?.isCodeBlock ?? false)
                                ) && !(session?.selectionContainsList ?? false) && session?.selectedHeadingLevel == 0
                            },
                            set: { _ in
                                session?.setBodyStyle()
                            }
                        )
                    )
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    .disabled(session?.canSetBodyStyle != true)
                }
                Divider()
                Toggle("Make Block Quote", isOn: Binding(
                    get: { session?.isBlockQuote ?? false },
                    set: { session?.setBlockQuote($0) }
                ))
                .keyboardShortcut("9", modifiers: [.command, .shift])
                .disabled(session?.canSetBlockQuote != true)
                Toggle("Make Code Block", isOn: Binding(
                    get: { session?.isCodeBlock ?? false },
                    set: { session?.setCodeBlock($0) }
                ))
                .disabled(session?.canSetCodeBlock != true)
                Menu("Text Alignment") {
                    if !(session?.selectionInTable ?? true) {
                        Toggle(isOn: alignmentBinding(for: .left)) {
                            Label("Align Left", systemImage: "text.alignleft")
                        }
                        .labelStyle(.titleAndIcon)
                        Toggle(isOn: alignmentBinding(for: .center)) {
                            Label("Align Center", systemImage: "text.aligncenter")
                        }
                        .labelStyle(.titleAndIcon)
                        Toggle(isOn: alignmentBinding(for: .right)) {
                            Label("Align Right", systemImage: "text.alignright")
                        }
                        .labelStyle(.titleAndIcon)
                        Toggle(isOn: alignmentBinding(for: .justified)) {
                            Label("Justify Text", systemImage: "text.justify")
                        }
                        .labelStyle(.titleAndIcon)
                    } else {
                        alignmentToggle(.left, title: "Align Left", systemImage: "text.alignleft")
                        alignmentToggle(.center, title: "Align Center", systemImage: "text.aligncenter")
                        alignmentToggle(.right, title: "Align Right", systemImage: "text.alignright")
                        Toggle(isOn: alignmentBinding(for: .natural)) {
                            Label("Justify Text", systemImage: "text.justify")
                        }
                        .disabled(true)
                    }
                }
            }
        }
    }

    private func alignmentBinding(for alignment: NSTextAlignment) -> Binding<Bool> {
        Binding(
            get: { session?.paragraphAlignment == alignment },
            set: { isOn in
                if isOn { session?.alignParagraph(alignment) }
            }
        )
    }

    private func alignmentToggle(_ alignment: MarkdownRichText.TableAlignment,
                                 title: LocalizedStringKey, systemImage: String) -> some View {
        Toggle(isOn: Binding(get: {
            session?.selectedColumnAlignment == alignment
        }, set: { _ in
            session?.alignColumn(alignment)
        })) {
            Label(title, systemImage: systemImage)
        }
        .help(title)
    }

    private var alignmentImage: String {
        switch session?.paragraphAlignment {
            case .left: "text.alignleft"
            case .right: "text.alignright"
            case .center: "text.aligncenter"
            case .justified: "text.justify"
            default: "text.alignleft"
        }
    }

    private func inlineStyleToggle(_ title: LocalizedStringKey, _ style: MarkdownInlineStyle) -> some View {
        Toggle(title, isOn: Binding(
            get: { session?.selectedInlineStyle.contains(style) ?? false },
            set: { session?.setInlineStyle(style, enabled: $0) }
        ))
        .disabled(session?.hasManuscriptEditor != true)
    }
}


/// File ▸ New for each kind of document, and the welcome window. Open and
/// the rest of the File menu come from the document groups.
private struct NewDocumentCommands: View {
    @Environment(\.newDocument) private var newDocument
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(LocalizedStringResource(stringLiteral:"Homepage")) { openWindow(id: WriterTexApp.welcomeID) }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        Divider()
        Button(LocalizedStringResource(stringLiteral: "New Manuscript")) {
            AppModes.files.makeNew(with: newDocument)
        }
        .keyboardShortcut("n", modifiers: .command)
        Button(LocalizedStringResource(stringLiteral:"New Analysis Notebook")) { AppModes.notebook.makeNew(with: newDocument) }
            .keyboardShortcut("n", modifiers: [.command, .option])
        Button("Research Library") { openWindow(id: "research-library") }
    }
}

private struct ResearchLibraryCommands: Commands {
    @FocusedValue(\.researchLibrary) private var workspace
    @Bindable private var styles = CitationStyleLibrary.shared

    var body: some Commands {
        if let workspace {
            CommandGroup(after: .importExport) {
                Button("Import .bib Files…", action: workspace.chooseBibliographies)
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Button("Export Selected .bib…", action: workspace.exportSelection)
                    .disabled(workspace.selection == nil)
            }
            CommandMenu("Citations") {
                Picker("Citation Style", selection: $styles.selectedID) {
                    ForEach(styles.styles) { style in
                        Text(style.title).tag(style.id)
                    }
                    Divider()
                }
                .pickerStyle(.inline)
                Button("Get Styles…") {
                    workspace.isStylesSheetOpen = true
                }
            }
        }
    }
}
