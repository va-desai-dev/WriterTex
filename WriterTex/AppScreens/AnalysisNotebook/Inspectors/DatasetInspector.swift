//
//  DatasetInspector.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

/// One variable in the inspector, opening the same popover as its grid header.
/// Both read and write the model, so a change in either shows in the other.
struct VariableRow: View {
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

/// The selected dataset's shape, with its variables named, added and deleted here.
struct DatasetInspector: View {
    let model: NotebookModel
    let name: String?
    @Binding var variableFilter: String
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
                .safeAreaBarOrInset(edge: .bottom) {
                    FindField(
                        text: $variableFilter,
                        placeholder: "Filter columns",
                        identifier: "data-finder",
                        onSubmit: {},
                        onDismiss: {},
                        label: {}
                    )
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }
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
