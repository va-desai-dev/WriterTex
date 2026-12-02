import Foundation
import Observation

/// Owns dataset binding and validation; the canvas only edits the diagram.
@MainActor @Observable final class PathModelDraft {
    var dataset = ""
    var missing = MissingPolicy.listwise
    var intervalMethod = PathIntervalOptions.Method.delta
    var bootstrapIterations = "5000"
    var bootstrapSeed = ""
    var columns: [ColumnReference] = []
    var error: String?
    var isLoading = false
    let canvas = PathCanvasState()

    func load(from notebook: NotebookModel) async {
        let selected = dataset
        columns = []
        canvas.nodes = []
        canvas.edges = []
        canvas.selectedNodeID = nil
        canvas.selectedEdgeID = nil
        canvas.editingNodeID = nil
        canvas.editingEdgeID = nil
        canvas.centerDiagram()
        error = nil
        isLoading = false
        guard !selected.isEmpty else { return }
        isLoading = true
        defer { if dataset == selected, !Task.isCancelled { isLoading = false } }
        do {
            let table = try await notebook.table(for: selected)
            await notebook.typesInferred()
            guard dataset == selected, !Task.isCancelled else { return }
            columns = table.columns.enumerated().compactMap { index, name in
                let type = notebook.type(of: index, in: selected)
                return type == .numeric || type == .integer ? ColumnReference(index: index, name: name) : nil
            }
        } catch {
            guard dataset == selected, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func add(_ column: ColumnReference) {
        guard columns.contains(column), !canvas.nodes.contains(where: { $0.column?.index == column.index }) else { return }
        let offset = CGFloat(canvas.nodes.count * 35)
        var node = PathNode(label: column.label, shape: .observed,
                            position: canvas.canvasPoint(from: CGPoint(x: 160 + offset, y: 140 + offset)))
        node.column = column
        canvas.nodes.append(node)
    }

    func makeStep() throws -> AnalysisStep {
        guard !dataset.isEmpty, !isLoading else {
            throw CSVAnalysisError.invalidStep(String(localized: "Choose a dataset before running a path model."))
        }
        guard canvas.nodes.allSatisfy({ $0.shape == .observed && $0.column != nil }),
              Set(canvas.nodes.compactMap { $0.column?.index }).count == canvas.nodes.count else {
            throw CSVAnalysisError.invalidStep(String(localized: "Use each observed scalar variable only once in the diagram."))
        }
        let paths = try canvas.edges.map { edge -> ObservedPathModel.Link in
            guard edge.type.heads == .one else {
                throw CSVAnalysisError.invalidStep(String(localized: "Use single-headed arrows only. Covariances and undirected links are not supported in this path model."))
            }
            guard let source = canvas.nodes.first(where: { $0.id == edge.sourceID })?.column,
                  let target = canvas.nodes.first(where: { $0.id == edge.targetID })?.column else {
                throw CSVAnalysisError.invalidStep(String(localized: "Each arrow must connect two dataset variables."))
            }
            return ObservedPathModel.Link(source: source, target: target)
        }
        var intervals = PathIntervalOptions(method: intervalMethod)
        if intervalMethod == .bootstrap {
            let seedText = bootstrapSeed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let iterations = Int(bootstrapIterations.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let seed = seedText.isEmpty ? intervals.seed : Int(seedText) else {
                throw CSVAnalysisError.invalidStep(String(localized: "Bootstrap iterations and seed must be whole numbers."))
            }
            intervals.iterations = iterations
            intervals.seed = seed
        }
        try intervals.validate()
        let definition = ObservedPathModel(paths: paths, diagram: PathDiagramSnapshot(nodes: canvas.nodes, edges: canvas.edges), intervals: intervals)
        _ = try definition.routes()
        guard definition.columns.count == canvas.nodes.count else {
            throw CSVAnalysisError.invalidStep(String(localized: "Connect every variable in the diagram, or remove unused variables."))
        }
        return AnalysisStep(dataset: dataset, missing: missing, adjustment: .none, operation: .pathModel(definition))
    }

    @discardableResult func run(in notebook: NotebookModel) -> Bool {
        do {
            notebook.add(try makeStep())
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
