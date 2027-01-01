//
//  DatasetDeletion.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI
import UniformTypeIdentifiers

/// A row or column waiting on the user to confirm its deletion.
enum DatasetDeletion: Identifiable {
    case row(Int)
    case column(Set<Int>) // <-- Change from Int to Set<Int>

    var id: String {
        switch self {
            case .row(let row): return "row-\(row)"
            case .column(let columns): return "columns-\(columns.hashValue)"
        }
    }
}


extension View {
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

enum NotebookSidebarItem: Hashable {
    case notebook
    case dataset(String)
}


/// A notebook window's sidebar: the datasets packaged in the notebook.
struct NotebookSidebar: View {
    let model: NotebookModel
    @Binding var selection: NotebookSidebarItem?
    @Binding var isImporting: Bool
    @State private var importFailure: String?
    @State private var pendingRemoval: String?
    let fileName: String?

    var body: some View {
        List(selection: $selection) {
            Label(fileName ?? "Untitled Notebook", systemImage: "function")
                .tag(NotebookSidebarItem.notebook)
            Section("Datasets") {
                ForEach(model.availableDatasets, id: \.self) { name in
                    Label(name.removingPathExtension, systemImage: "tablecells")
                        .tag(NotebookSidebarItem.dataset(name))
                        .contextMenu {
                            Button("Duplicate") {
                                if let copy = model.duplicateDataset(name) {
                                    selection = .dataset(copy)
                                }
                            }
                            .disabled(model.availableDatasets.count >= NotebookPackage.datasetLimit)

                            Button("Remove from Notebook…", role: .destructive) {
                                pendingRemoval = name
                            }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.analysisNotebook(.sidebar))
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if model.availableDatasets.isEmpty {
                ContentUnavailableView {
                    Label("No Datasets", systemImage: "tablecells")
                } description: {
                    Text("Import CSV files. They’re copied into the notebook, so it opens the same anywhere.")
                } actions: {
                    Button { isImporting = true } label: {
                        HStack {
                            Label("Import CSV", image: "table.fill.plus")
                        }
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(.glassTitleButton)
                }
            }
        }
        .onChange(of: model.availableDatasets) { _, datasets in
            if case .dataset(let name) = selection, !datasets.contains(name) {
                selection = .notebook
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText], allowsMultipleSelection: true) { result in
            switch result {
                case .success(let urls): Task { importFailure = await model.importDatasets(urls) }
                case .failure(let error): importFailure = error.localizedDescription
            }
        }
        .alert("Couldn’t Import Everything", isPresented: Binding(
            get: { importFailure != nil }, set: { if !$0 { importFailure = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(importFailure ?? "")
        }
        .confirmationDialog(
            "Remove \"\(pendingRemoval?.removingPathExtension ?? "")\" from the notebook?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let pendingRemoval {
                    model.removeDatasets([pendingRemoval])
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Steps that read it stay and report it missing. Edit ▸ Undo brings it back.")
        }
    }
}
