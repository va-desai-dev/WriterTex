//
//  MenuCommands.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//

import SwiftUI
import AppKit

//MARK: ANALYZE COMMANDMENU
/// The notebook's analyses and data mutations. They open the main notebook
/// window's composer or mutation sheet, and are disabled while no notebook
/// window with data is in front.
struct NotebookCommands: Commands {
    private let main = MainWindowCommands.shared

    var body: some Commands {
        // Only `current` is read here, so the menu is rebuilt when the main window
        // changes; the items below each observe just the state they show.
        CommandMenu("Analyze") {
            AnalyzeMenuContent(
                model: main.current?.notebook,
                composing: main.current?.notebookComposing,
                mutating: main.current?.notebookMutating
            )
        }
    }
}

private struct AnalyzeMenuContent: View {
    let model: NotebookModel?
    let composing: Binding<AnalysisOperationKind?>?
    let mutating: Binding<DataMutation?>?

    private static let compareFamilies: [AnalysisOperationKind.Family] = [.compareMeans, .categorical]
    private static let correlateFamilies: [AnalysisOperationKind.Family] = [.regression, .correlate]

    var body: some View {
        let hasData = !(model?.availableDatasets.isEmpty ?? true)
        RunAllButton(model: model)
        Divider()
        // A disabled submenu is never opened, so its items aren't built until there's data.
        Section("Compute") {
            ForEach(DataMutation.allCases) { mutation in
                Button(mutation.displayName + "…") { mutating?.wrappedValue = mutation }
            }
        }
        .disabled(!hasData)
        kindsMenu([.describe], title: AnalysisOperationKind.Family.describe.displayName,
                  symbol: AnalysisOperationKind.Family.describe.systemImage, hasData: hasData)
        kindsMenu(Self.compareFamilies, title: String(localized: "Compare"), symbol: "chart.pie", hasData: hasData)
        kindsMenu(Self.correlateFamilies, title: String(localized: "Correlate"), symbol: "chart.dots.scatter", hasData: hasData)
    }

    private func kindsMenu(_ families: [AnalysisOperationKind.Family], title: String,
                           symbol: String, hasData: Bool) -> some View {
        ForEach(families) { family in
            Section(family.displayName) {
                ForEach(family.kinds) { kind in
                    Button(kind.title) { composing?.wrappedValue = kind }
                }
            }
        }
        .disabled(!hasData)
    }
}

/// Its own view, so running a step updates this one item rather than the menu.
private struct RunAllButton: View {
    let model: NotebookModel?

    var body: some View {
        Button("Run All") {
            if let model { Task { await model.runAll() } }
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(!(model.map { model in model.runningSteps.isEmpty && model.steps.contains { model.canRun($0) } } ?? false))
    }
}

//MARK: FORMAT COMMANDMENU
/// The manuscript editor's own commands. They act on the main window's editor
/// and are disabled while no manuscript window is in front.
struct ManuscriptCommands: Commands {
    private let main = MainWindowCommands.shared

    var body: some Commands {
        CommandMenu("Format") {
            FormatMenuContent(session: main.current?.editor)
        }
    }
}

/// The Format menu. The editor's selection state changes on every keystroke, so
/// each item is its own view that reads only what it shows: typing updates
/// those items instead of rebuilding the menu.
private struct FormatMenuContent: View {
    let session: EditorSession?

    var body: some View {
        let editor = session?.hasManuscriptEditor == true ? session : nil
        Menu("Font") {
            if let editor {
                item(.inline(.strong), editor)
                item(.inline(.emphasis), editor)
                item(.inline(.underline), editor)
                Divider()
                item(.inline(.strikethrough), editor)
                item(.inline(.code), editor) { Text("Monospaced") }
                item(.inline(.highlight), editor)
                Divider()
                item(.inline(.subScript), editor)
                item(.inline(.superScript), editor)
            }
        }
        .disabled(editor == nil)
        Menu("Text") {
            if let editor {
                ForEach(EditorToggle.headingStyles) { item($0, editor) }
            }
        }
        .disabled(editor == nil)
        Divider()
        item(.blockQuote, editor) { Text("Make Block Quote") }
        item(.codeBlock, editor) { Text("Make Code Block") }
        Divider()
        action(.indent, editor) { Text(EditorAction.indent.title) }
        action(.outdent, editor) { Text(EditorAction.outdent.title) }
        Menu("Text Alignment") {
            if let editor { AlignmentItems(session: editor) }
        }
        .disabled(editor == nil)
        Divider()
        action(.insertCitation, editor) { Text(EditorAction.insertCitation.title) }
        action(.insertFigure, editor)
        action(.insertTable, editor)
    }

    /// A toggle with its Format menu shortcut.
    private func item(_ toggle: EditorToggle, _ editor: EditorSession?) -> some View {
        item(toggle, editor) { Text(toggle.title) }
    }

    private func item(_ toggle: EditorToggle, _ editor: EditorSession?,
                      @ViewBuilder label: @escaping () -> some View) -> some View {
        EditorToggleView(toggle, session: editor, label: label)
            .keyboardShortcut(toggle.shortcut)
    }

    private func action(_ action: EditorAction, _ editor: EditorSession?) -> some View {
        EditorActionView(action, session: editor)
            .keyboardShortcut(action.shortcut)
    }

    private func action(_ action: EditorAction, _ editor: EditorSession?,
                        @ViewBuilder label: @escaping () -> some View) -> some View {
        EditorActionView(action, session: editor, label: label)
            .keyboardShortcut(action.shortcut)
    }
}

/// Paragraph alignment, or a table's column alignment while the caret is in a table.
private struct AlignmentItems: View {
    let session: EditorSession

    var body: some View {
        if !session.selectionInTable {
            ForEach(EditorToggle.paragraphAlignments) { EditorToggleView($0, session: session) }
                .labelStyle(.titleAndIcon)
        } else {
            ForEach(EditorToggle.columnAlignments) { EditorToggleView($0, session: session) }
                .labelStyle(.titleAndIcon)
            // Disabled in a table: columns can't justify.
            EditorToggleView(.align(.justified), session: session)
        }
    }
}

//MARK: CITATIONS COMMANDMENU
struct ResearchLibraryCommands: Commands {
    private let main = MainWindowCommands.shared
    private var workspace: ResearchLibraryModel? { main.current?.researchLibrary }
    @Bindable private var styles = CitationStyleLibrary.shared

    var body: some Commands {
        if let workspace {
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

//MARK: FILE-LEVEL COMMANDS
/// File ▸ New for each kind of document, and the welcome window. Open and
/// the rest of the File menu come from the document groups.
struct NewDocumentCommands: View {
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

struct ImportExportCommandGroup: Commands {
    private let main = MainWindowCommands.shared

    private var workspace: ActiveWorkspaceType? { main.current?.workspace }
    private var research: ResearchLibraryModel? { main.current?.researchLibrary }
    private var notebook: NotebookModel? { main.current?.notebook }
    private var notebookImporting: Binding<Bool>? { main.current?.notebookImporting }
    private var notebookExporter: NotebookExporter? { main.current?.notebookExporter }
    private var manuscriptExporter: Binding<Bool>? { main.current?.showsExport }

    var body: some Commands {
        CommandGroup(replacing: .importExport) {
            Menu("Import…") {
                Button("Import CSV…") { notebookImporting?.wrappedValue = true }
                    .disabled(notebookImporting == nil || workspace != .notebook)
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Divider()
                Button("Import .bib Files…", action: research?.chooseBibliographies ?? {})
                    .keyboardShortcut("i", modifiers: [.option, .command])
                    .disabled(workspace != .biblibrary)
            }
            Menu("Export…") {
                Button("Export Manuscript…") { manuscriptExporter?.wrappedValue = true }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(manuscriptExporter == nil || workspace != .manuscript)
                Divider()
                Button("Export to New Manuscript…") { notebookExporter?.exportManuscript() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(notebook?.results.isEmpty ?? true || workspace != .notebook)
                Button("Export as Markdown Report…") { notebookExporter?.exportReport() }
                    .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                    .disabled(notebook?.results.isEmpty ?? true || workspace != .notebook)
                Button("Export R Script…") { notebookExporter?.exportRScript() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                    .disabled(notebook?.steps.isEmpty ?? true || workspace != .notebook)
                Divider()
                Button("Export Selected .bib…", action: research?.exportSelection ?? {})
                    .disabled(main.current?.researchHasSelection != true || workspace != .biblibrary)
            }
        }
    }
}

