import SwiftUI

struct PathModelComposer: View {
    let model: NotebookModel
    var onAdded: () -> Void = {}
    @State var draft = PathModelDraft()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
            PathDiagramEditorView(state: draft.canvas, canInsertFigure: false,
                                  observedVariables: draft.columns,
                                  onAddVariable: { draft.add($0) },
                                  onRun: { if draft.run(in: model) { onAdded(); dismiss() } },
                                  onInsertFigure: { _ in false })
            .safeAreaBarOrInset(edge: .top) {
                PaneBar(edge: .top, showsDivider: false) {
                    Picker("Dataset", selection: $draft.dataset) {
                        Text("Select a dataset").tag("")
                        ForEach(model.availableDatasets, id: \.self) { Text($0).tag($0) }
                    }
                    Spacer()
                    Picker("Missing Values", selection: $draft.missing) {
                        Text("Listwise Deletion").tag(MissingPolicy.listwise)
                        Text("Fail Analysis").tag(MissingPolicy.fail)
                    }
                    if draft.isLoading { ProgressView().controlSize(.small) }
                } accessory: {
                    PaneBar(edge: .top, showsDivider: true) {
                        Picker("Indirect Effects", selection: $draft.intervalMethod) {
                            ForEach(PathIntervalOptions.Method.allCases) { method in
                                Text(method.title).tag(method)
                            }
                        }
                        if draft.intervalMethod == .bootstrap {
                            Text("Iterations")
                            TextField("5000", text: $draft.bootstrapIterations).frame(width: 85)
                                .help("200 to 100,000 joint case-resampling draws; default 5,000")
                            Text("Seed")
                            TextField("12345 (default)", text: $draft.bootstrapSeed).frame(width: 125)
                                .help("Optional override: 1 to 2,147,483,646. Leave blank for reproducible seed 12345.")
                        } else {
                            Text("No Resampling or Bootstrap")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        .task(id: "\(draft.dataset)#\(model.datasetRevision)") {
            await draft.load(from: model)
        }
        .onAppear { draft.dataset = model.availableDatasets.first ?? "" }
        .alert("Path Model", isPresented: Binding(get: { draft.error != nil }, set: { if !$0 { draft.error = nil } })) {
            Button("OK", role: .cancel) { draft.error = nil }
        } message: { Text(draft.error ?? "") }
    }
}
