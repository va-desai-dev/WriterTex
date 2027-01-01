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
        .containerBackground(AppTheme.shared.card, for: .window)

    }
}

/// One `.wrstatx` notebook: its analysis steps, and the datasets packaged with it.
struct NoteBookWorkspaceView: View {
    let model: NotebookModel
    let fileURL: URL?
    @State private var editorSession = EditorSession()
    @State private var selection: NotebookSidebarItem? = .notebook
    @State private var showsNotebook = true
    @State private var showsInspector = false
    @Environment(\.undoManager) private var undoManager
    @State private var isImporting = false
    @State private var composing: AnalysisOperationKind?
    @State private var mutating: DataMutation?
    @State private var showsMutations = false
    @State private var variableFilter = ""

    private var selectedDataset: String? {
        if case .dataset(let name) = selection { return name }
        return nil
    }

    var body: some View {
        CanvasView(
            toolbarID: "notebook-toolbar",
            showsInspector: $showsInspector
        ) {
            Group {
                if let selectedDataset {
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
                } else {
                    NotebookView(
                        model: model,
                        notebookURL: fileURL
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        InlineTipBanner(tip: AppTip.analysisNotebook(.notebook))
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
            .toolbar {
                if #available(macOS 26.0, *) {
                    ToolbarSpacer()
                }
                NotebookAddStepMenu(
                    model: model,
                    onMutate: { mutating = $0 },
                    onPick: { composing = $0 },
                    selection: selectedDatasetBinding,
                    isImporting: $isImporting
                )
            }
            .foregroundStyle(AppTheme.shared.foreground)
            .fontDesign(.serif)
            .toolbarRole(.editor)
        } sidebar: {
            NotebookSidebar(
                model: model,
                selection: $selection,
                isImporting: $isImporting,
                fileName: fileURL?.lastPathComponent
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(AppTheme.shared.sidePaneBackground)
        } inspector: {
            DatasetInspector(model: model, name: selectedDataset, variableFilter: $variableFilter)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background(AppTheme.shared.sidePaneBackground)
                .toolbar(id: "notebook-toolbar") {
                    ToolbarItem(id: "notebook-export") {
                        if showsNotebook || selectedDataset == nil {
                            NotebookActions(model: model, notebookURL: fileURL)
                        } else {
                            TableDataMenu(session: editorSession)
                        }
                    }
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.flexible)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    ToolbarItem(id: "notebook-inspector-menu") {
                        Button { showsInspector.toggle() } label: {
                            Label(showsInspector ? String(localized: "Hide Inspector") : String(localized: "Show Inspector"), systemImage: "sidebar.right")
                        }
                        .foregroundStyle(AppTheme.shared.foreground)
                    }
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
            .background(AppTheme.shared.card)
        }
        .sheet(item: $mutating) {
            DataMutationSheet(model: model, kind: $0).background(AppTheme.shared.card)
        }
    }

    private var selectedDatasetBinding: Binding<String?> {
        Binding(
            get: { selectedDataset },
            set: { selection = $0.map(NotebookSidebarItem.dataset) ?? .notebook }
        )
    }
}


