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
                inlineStyleToggle(editor, "Bold", .strong)
                    .keyboardShortcut("b", modifiers: .command)
                inlineStyleToggle(editor, "Italic", .emphasis)
                    .keyboardShortcut("i", modifiers: .command)
                inlineStyleToggle(editor, "Underline", .underline)
                    .keyboardShortcut("u", modifiers: .command)
                Divider()
                inlineStyleToggle(editor, "Strikethrough", .strikethrough)
                    .keyboardShortcut("x", modifiers: [.command, .shift])
                inlineStyleToggle(editor, "Monospaced", .code)
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                inlineStyleToggle(editor, "Highlight", .highlight)
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Divider()
                inlineStyleToggle(editor, "Subscript", .subScript)
                    .keyboardShortcut("-", modifiers: [.command, .shift])
                inlineStyleToggle(editor, "Superscript", .superScript)
                    .keyboardShortcut("+", modifiers: [.command, .shift])
            }
        }
        .disabled(editor == nil)
        Menu("Text") {
            if let editor {
                ForEach(1...6, id: \.self) { level in
                    SessionToggle(editor) { session in
                        !(session.isBlockQuote || session.isCodeBlock)
                            && session.selectedListKind == nil && session.selectedHeadingLevel == level
                    } set: { session, isOn in
                        session.setHeadingLevel(isOn ? level : 0)
                    } isEnabled: { $0.canSetHeadingLevel } label: {
                        Text("Heading \(level)")
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(level)")), modifiers: [.command, .option])
                }
                SessionToggle(editor) { session in
                    !(session.isBlockQuote || session.isCodeBlock)
                        && !session.selectionContainsList && session.selectedHeadingLevel == 0
                } set: { session, _ in
                    session.setBodyStyle()
                } isEnabled: { $0.canSetBodyStyle } label: {
                    Text("Body")
                }
                .keyboardShortcut("0", modifiers: [.command, .option])
            }
        }
        .disabled(editor == nil)
        Divider()
        SessionToggle(editor) { $0.isBlockQuote } set: { $0.setBlockQuote($1) } isEnabled: { $0.canSetBlockQuote } label: {
            Text("Make Block Quote")
        }
        .keyboardShortcut("9", modifiers: [.command, .shift])
        SessionToggle(editor) { $0.isCodeBlock } set: { $0.setCodeBlock($1) } isEnabled: { $0.canSetCodeBlock } label: {
            Text("Make Code Block")
        }
        Divider()
        Button("Indent") { editor?.adjustIndent(true) }
            .keyboardShortcut("]", modifiers: .command)
            .disabled(editor == nil)
        Button("Outdent") { editor?.adjustIndent(false) }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(editor == nil)
        Menu("Text Alignment") {
            if let editor { AlignmentItems(session: editor) }
        }
        .disabled(editor == nil)
        Divider()
        Button("Insert Citation…") { editor?.insertCitation() }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(editor == nil)
        SessionButton(editor, isEnabled: { $0.canInsertTable }, action: { $0.promptInsertFigure() }) {
            Label("Insert Figure", systemImage: "photo.badge.plus")
        }
        .help("Insert Figure")
        SessionButton(editor, isEnabled: { $0.canInsertTable }, action: { $0.insertTable() }) {
            Label("Insert Table", image: "table.fill.plus")
        }
        .help("Insert Table")
    }

    private func inlineStyleToggle(_ editor: EditorSession, _ title: LocalizedStringKey,
                                   _ style: MarkdownInlineStyle) -> some View {
        SessionToggle(editor) { $0.selectedInlineStyle.contains(style) } set: { session, isOn in
            session.setInlineStyle(style, enabled: isOn)
        } label: {
            Text(title)
        }
    }
}

/// Paragraph alignment, or a table's column alignment while the caret is in a table.
private struct AlignmentItems: View {
    let session: EditorSession

    var body: some View {
        if !session.selectionInTable {
            paragraphToggle(.left, "Align Left", "text.alignleft")
            paragraphToggle(.center, "Align Center", "text.aligncenter")
            paragraphToggle(.right, "Align Right", "text.alignright")
            paragraphToggle(.justified, "Justify Text", "text.justify")
        } else {
            columnToggle(.left, "Align Left", "text.alignleft")
            columnToggle(.center, "Align Center", "text.aligncenter")
            columnToggle(.right, "Align Right", "text.alignright")
            Toggle(isOn: .constant(false)) {
                Label("Justify Text", systemImage: "text.justify")
            }
            .disabled(true)
        }
    }

    private func paragraphToggle(_ alignment: NSTextAlignment, _ title: LocalizedStringKey,
                                 _ systemImage: String) -> some View {
        SessionToggle(session) { $0.paragraphAlignment == alignment } set: { session, isOn in
            if isOn { session.alignParagraph(alignment) }
        } label: {
            Label(title, systemImage: systemImage)
        }
        .labelStyle(.titleAndIcon)
    }

    private func columnToggle(_ alignment: MarkdownRichText.TableAlignment, _ title: LocalizedStringKey,
                              _ systemImage: String) -> some View {
        SessionToggle(session) { $0.selectedColumnAlignment == alignment } set: { session, _ in
            session.alignColumn(alignment)
        } label: {
            Label(title, systemImage: systemImage)
        }
        .help(title)
    }
}

/// A menu toggle over one piece of editor state. Its own view, so the state it
/// reads only updates this item. Disabled while there's no editor.
private struct SessionToggle<Title: View>: View {
    let session: EditorSession?
    let isOn: (EditorSession) -> Bool
    let set: (EditorSession, Bool) -> Void
    let isEnabled: (EditorSession) -> Bool
    @ViewBuilder let label: () -> Title

    init(_ session: EditorSession?,
         isOn: @escaping (EditorSession) -> Bool,
         set: @escaping (EditorSession, Bool) -> Void,
         isEnabled: @escaping (EditorSession) -> Bool = { _ in true },
         @ViewBuilder label: @escaping () -> Title) {
        self.session = session
        self.isOn = isOn
        self.set = set
        self.isEnabled = isEnabled
        self.label = label
    }

    var body: some View {
        Toggle(isOn: Binding(
            get: { session.map(isOn) ?? false },
            set: { newValue in if let session { set(session, newValue) } }
        ), label: label)
        .disabled(!(session.map(isEnabled) ?? false))
    }
}

/// A menu button enabled by one piece of editor state, read in its own view.
private struct SessionButton<Title: View>: View {
    let session: EditorSession?
    let isEnabled: (EditorSession) -> Bool
    let action: (EditorSession) -> Void
    @ViewBuilder let label: () -> Title

    init(_ session: EditorSession?,
         isEnabled: @escaping (EditorSession) -> Bool,
         action: @escaping (EditorSession) -> Void,
         @ViewBuilder label: @escaping () -> Title) {
        self.session = session
        self.isEnabled = isEnabled
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: { if let session { action(session) } }, label: label)
            .disabled(!(session.map(isEnabled) ?? false))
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

