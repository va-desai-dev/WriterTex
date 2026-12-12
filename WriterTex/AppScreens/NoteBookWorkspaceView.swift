//
//  NoteBookWorkspaceView.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/4/26.
//

import SwiftUI

//MARK: NOTEBOOKCANVAS
/// A notebook window. Its model is made once, when the window first appears,
/// so results survive the view being rebuilt.
struct NotebookWindow: View {
    let file: NotebookFile
    let fileURL: URL?
    @State private var model: NotebookModel?

    var body: some View {
        // One container, so it appears and disappears once with the window.
        // The placeholder is there to appear: an empty view never does, so
        // the model would never be made.
        ZStack {
            if let model { NoteBookWorkspaceView(model: model, fileURL: fileURL) } else { Color.clear }
        }
        .onAppear { if model == nil { model = NotebookModel(file: file) } }
        .containerBackground(AppTheme.shared.windowBackground, for: .window)

    }
}

/// One `.wrstatx` notebook: its analysis steps, and the datasets packaged with it.
struct NoteBookWorkspaceView: View {
    let model: NotebookModel
    let fileURL: URL?
    @State private var editorSession = EditorSession()
    @State private var selectedDataset: String?
    @State private var showsNotebook = true
    @State private var showsInspector = false
    @Environment(\.undoManager) private var undoManager
    @State private var isImporting = false
    @State private var composing: AnalysisOperationKind?
    @State private var mutating: DataMutation?
    @State private var showsMutations = false
    @State private var variableFilter = ""

    var body: some View {
        CanvasView(
            toolbarID: "notebook-toolbar",
            showsInspector: $showsInspector) {
                Group {
                    if showsNotebook || selectedDataset == nil {
                        NotebookView(
                            model: model,
                            notebookURL: fileURL
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .topLeading) {
                            InlineTipBanner(tip: AppTip.analysisNotebook(.notebook))
                                .frame(maxWidth: 380)
                        }
                    } else if let selectedDataset {
                        DatasetPane(
                            model: model,
                            name: selectedDataset,
                            session: editorSession,
                            variableFilter: $variableFilter
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .id(selectedDataset)
                        .overlay(alignment: .topLeading) {
                            InlineTipBanner(tip: AppTip.analysisNotebook(.dataset))
                                .frame(maxWidth: 380)
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarSwap))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarMissing))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarCompute))
                        .frame(maxWidth: 350)

                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarDescriptive))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarMeans))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarCorr))
                        .frame(maxWidth: 350)
                }
                .overlay(alignment: .topTrailing) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.toolbarActions))
                        .frame(maxWidth: 350)
                }
            } sidebar: {
                NotebookSidebar(
                    model: model,
                    selection: $selectedDataset,
                    showsNotebook: $showsNotebook,
                    isImporting: $isImporting
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background(AppTheme.shared.sidePaneBackground)
            } inspector: {
                DatasetInspector(model: model, name: selectedDataset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .background(AppTheme.shared.sidePaneBackground)
            } editorToolbar: {
                if !showsNotebook {
                    ToolbarSearchField(
                        text: $variableFilter,
                        prompt: "Filter columns",
                        width: 250
                    )
                }
                if #available(macOS 26.0, *) {
                    ToolbarSpacer()
                }
                NotebookAddStepMenu(
                    model: model,
                    onMutate: { mutating = $0
                    },
                    onPick: { composing = $0 },
                    selection: $selectedDataset,
                    showsNotebook: $showsNotebook,
                    isImporting: $isImporting
                )
            } exportControl: {
                if showsNotebook || selectedDataset == nil {
                    NotebookActions(model: model, notebookURL: fileURL)
                } else {
                    TableDataMenu(session: editorSession)
                }
            } inspectorMenuContent: {
                ToolbarItem {
                    Button { showsInspector.toggle() } label: {
                        Label(showsInspector ? String(localized: "Hide Inspector") : String(localized: "Show Inspector"), systemImage: "sidebar.right")
                    }
                    .foregroundStyle(AppTheme.shared.foreground)
                }
            }
            .menuCommands(WindowCommandContext(
                workspace: .notebook,
                notebook: model,
                notebookComposing: $composing,
                notebookMutating: $mutating,
                notebookImporting: $isImporting,
                notebookExporter: NotebookExporter(model: model, notebookURL: fileURL)
            ))
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) {
            model.undoManager = undoManager
        }
        .sheet(item: $composing) {
            kind in
            Group {
                if kind == .pathModel {
                    PathModelComposer(model: model, onAdded: { showsNotebook = true })
                } else {
                    NotebookStepComposer(model: model, kind: kind) { step in
                        model.add(step)
                        composing = nil
                    }
                }
            }
            .background(AppTheme.shared.windowBackground)
        }
        .sheet(item: $mutating) {
            DataMutationSheet(model: model, kind: $0).background(AppTheme.shared.windowBackground)
        }
    }

}

/// One packaged dataset in the grid. Cell edits are written back into the notebook.
private struct DatasetPane: View {
    let model: NotebookModel
    let name: String
    let session: EditorSession
    @State private var dataset: Result<CSVDataset, Error>?
    @Binding var variableFilter: String

    var body: some View {
        Group {
            switch dataset {
                case .success(let dataset):
                    CSVPreviewView(dataset: dataset, session: session,
                                   onTypeChange: { model.setColumnType($1, column: $0, in: name) },
                                   onRulesChange: { model.setRules(column: $0, direction: $1, filter: $2, in: name) },
                                   onRename: { model.renameColumn($0, to: $1, in: name) },
                                   variableFilter: $variableFilter
                    )
                case .failure(let error):
                    ContentUnavailableView("Can’t Show This Table", systemImage: "tablecells",
                                           description: Text(error.localizedDescription))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                case nil:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
        .task(id: name) {
            do { dataset = .success(try await model.dataset(for: name)) }
            catch { dataset = .failure(error) }
        }
    }
}

/// A row or column waiting on the user to confirm its deletion.
private enum DatasetDeletion: Identifiable {
    case row(Int)
    case column(Set<Int>) // <-- Change from Int to Set<Int>

    var id: String {
        switch self {
        case .row(let row): return "row-\(row)"
        case .column(let columns): return "columns-\(columns.hashValue)"
        }
    }
}


private extension View {
    func datasetDeletion(_ deletion: Binding<DatasetDeletion?>, model: NotebookModel, name: String, table: CSVTable) -> some View {
        let title = switch deletion.wrappedValue {
        case .row(let row): String(localized: "Delete row \(row + 1)?")
        case .column(let columns):
            columns.count == 1
                ? String(localized: "Delete column \"\(table.columns[columns.first!])\"?")
                : String(localized: "Delete \(columns.count) selected columns?")
        case nil: ""
        }

        return confirmationDialog(title, isPresented: Binding(get: { deletion.wrappedValue != nil }, set: { if !$0 { deletion.wrappedValue = nil } }), presenting: deletion.wrappedValue) { pending in
            switch pending {
            case .row(let row):
                Button("Delete Row", role: .destructive) { model.deleteRow(row, in: name) }
            case .column(let columns):
                Button(columns.count == 1 ? String(localized: "Delete Column") : String(localized: "Delete Columns"), role: .destructive) {
                    model.deleteColumns(columns, in: name)
                }
            }
        } message: { pending in
            if case .column = pending {
                Text("Steps that read these columns will report them missing.")
            }
        }
    }
}


/// The selected dataset's shape, with its variables named, added and deleted here.
private struct DatasetInspector: View {
    let model: NotebookModel
    let name: String?
    @State private var table: CSVTable?
    @State private var deletion: DatasetDeletion?
    @State private var selectedColumnIndexes = Set<Int>()
    @State private var filterVariables: String = ""

    @ViewBuilder
    private func customLabeledContent(_ label: String, value: String) -> some View {
        HStack {
            Text("\(label):")
                .fontWeight(.semibold)
                .truncationMode(.tail)
                .lineLimit(1)
                .layoutPriority(2)
            Spacer(minLength: 0)
            Text(value)
                .truncationMode(.tail)
                .layoutPriority(0)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        Group {
            if let name, let table {
                List(selection: $selectedColumnIndexes) {
                    Section {
                        ForEach(Array(table.columns.enumerated()), id: \.offset) { index,
                            header in
                            VariableRow(
                                model: model,
                                dataset: name,
                                column: index,
                                header: header
                            )
                                .id(header)
                                .tag(index)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false, content: {
                                    // Swiping a selected row deletes the whole selection; any other row, just itself.
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        deletion = .column(selectedColumnIndexes.contains(index) ? selectedColumnIndexes : [index])
                                    }
                                    .labelsHidden()
                                    .buttonBorderShape(.circle)
                                    .font(.system(size: 14))
                                })
                        }
                    } header: {
                        HStack(alignment: .center) {
                            Text("Variables")
                                .font(.headline)
                                .fontWeight(.bold)
                            Spacer()
                            Button { model.insertColumn(at: table.columns.count, in: name) } label: {
                                HStack {
                                    Label("Add New", systemImage: "plus")
                                }
                                .padding(.horizontal, 12)
                            }
                            .buttonStyle(.glassFullButton)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay(alignment: .top) {
                    InlineTipBanner(tip: AppTip.analysisNotebook(.datainspector))
                }
                .safeAreaBarOrInset(edge: .top, content: {
                    VStack(spacing: 0) {
                        VStack(spacing: 6) {
                            customLabeledContent(String(localized: "Dataset"), value: name)
                            customLabeledContent(String(localized: "Rows"), value: table.rows.count.formatted())
                            customLabeledContent(String(localized: "Columns"), value: table.columns.count.formatted())
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                        Divider()
                    }
                })
                // Right-clicking inside the selection hands over the whole selection;
                // right-clicking elsewhere hands over just that row.
                .contextMenu(forSelectionType: Int.self) { columns in
                    Button(columns.count > 1 ? String(localized: "Delete \(columns.count) Columns") : String(localized: "Delete Column"), role: .destructive) {
                        deletion = .column(columns)
                    }
                    // A table keeps at least one column.
                    .disabled(columns.isEmpty || columns.count >= table.columns.count)
                }
                .dragContainerSelectionIfAvailable(table.columns)
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .datasetDeletion($deletion, model: model, name: name, table: table)
                // Indexes shift once columns go, so a stale selection would point at the wrong ones.
                .onChange(of: model.datasetRevision) { selectedColumnIndexes.removeAll() }
            } else {
                ContentUnavailableView("No Dataset Selected", systemImage: "tablecells",
                                       description: Text("Select a dataset in the sidebar."))
            }
        }
        .task(id: "\(name ?? "")#\(model.datasetRevision)") {
            table = if let name { try? await model.table(for: name) } else { nil }
        }
    }
}

/// One variable in the inspector, opening the same popover as its grid header.
/// Both read and write the model, so a change in either shows in the other.
private struct VariableRow: View {
    let model: NotebookModel
    let dataset: String
    let column: Int
    let header: String
    @State private var isPresented = false

    var body: some View {
        let rules = model.arrangements[dataset] ?? CSVArrangement.Rules()
        HStack {
            Text(header.isEmpty ? String(localized: "Column \(column + 1)", comment: "An unnamed column, by position.") : header)
            Spacer()
            Button("Column Options",
                   systemImage: model.type(of: column, in: dataset)?.icon ?? "ellipsis"
            ) {
                isPresented = true
            }
                .help(model.type(of: column, in: dataset).map {
                    model.columnTypes[dataset]?[column] == nil ? String(localized: "\($0.displayName), read from the cells", comment: "%@ is the variable type.") : $0.displayName
                } ?? String(localized: "Column Options"))
                .labelStyle(.iconOnly)
                .buttonStyle(.glassButton)
                .popover(isPresented: $isPresented) {
                    CSVColumnArrangementMenu(
                        columnName: header,
                        direction: rules.direction(for: column),
                        filter: rules.filter(for: column),
                        variableType: model.columnTypes[dataset]?[column],
                        inferredType: model.inferredTypes[dataset]?[column],
                        onTypeChange: {
                            model.setColumnType($0, column: column, in: dataset)
                        },
                        canRename: true,
                        onRename: { model.renameColumn(column, to: $0, in: dataset) }
                    ) { direction, filter in
                        model.setRules(column: column, direction: direction, filter: filter, in: dataset)
                    }
                }
        }
    }
}


