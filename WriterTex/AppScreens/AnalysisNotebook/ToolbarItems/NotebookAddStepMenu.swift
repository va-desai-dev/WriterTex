//
//  NotebookAddStepMenu.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

/// Every operation, grouped by family. Picking one hands its kind to whoever
/// presents the composer.
struct NotebookAddStepMenu: ToolbarContent {
    let model: NotebookModel
    let onMutate: (DataMutation) -> Void
    let onPick: (AnalysisOperationKind) -> Void
    @Binding var selection: String?
    @Binding var isImporting: Bool
    @State private var showPopover = false
    /// One family's operations as their own menu, so each family can sit in
    /// its own toolbar item.
    ///
    @ViewBuilder
    private func familyMenu(_ family: AnalysisOperationKind.Family) -> some View {
        Menu {
            ForEach(family.kinds) { kind in
                Button(kind.title) { onPick(kind) }
            }
        } label: {
            Label(family.displayName, systemImage: family.systemImage)
        }
        .disabled(model.availableDatasets.isEmpty)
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
        .disabled(model.availableDatasets.isEmpty)
    }

    enum AnalysisWorkspaceModes: String, CaseIterable, Identifiable, Hashable, Sendable {
        case analysis = "Analyses"
        case dataset = "Dataset"
        var icon: String {
            switch self {
                case .analysis: "graph.2d"
                case .dataset: "tablecells"
            }
        }
        var id: String { self.rawValue }
    }


    var body: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                showPopover.toggle()
            } label: {
                Label {
                    Text("Missing Fields")
                } icon: {
                    HStack(alignment: .center, spacing: 4) {
                        Image(systemName: "questionmark.circle.dashed")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 6))
                            .fontWeight(.black)
                    }
                }
            }
            .popover(isPresented: $showPopover) {
                VStack {
                    NotebookMissingCodesField(model: model)
                }
                .padding()
            }
            .presentationCompactAdaptation(.popover,)
            Menu {
                ForEach(DataMutation.allCases) { mutation in
                    Button(mutation.displayName + "…") { onMutate(mutation) }
                }
            } label: {
                Label("Compute", systemImage: "function")
            }
            .disabled(model.availableDatasets.isEmpty)
            familyMenu(.describe)
            combineMenu(compMeans, title: "Compare", symbol: "chart.pie")
            combineMenu(corrTests, title: "Correlate", symbol: "chart.dots.scatter")
        }
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .principal)
        }
        ToolbarItemGroup {
            Button { Task { await model.runAll() } } label: {
                Label("Run All", systemImage: "play.fill")
            }
            .disabled(!model.steps.contains { model.canRun($0) } || !model.runningSteps.isEmpty)
            .help(model.steps.isEmpty
                  ? String(localized: "Add a step to run")
                  : String(localized: "Run every step that hasn’t run yet"))
            Button { isImporting = true } label: {
                Label("Import CSV", image: "table.fill.plus")
            }
            .help("Copy CSV files into this notebook")
        }
    }
}
