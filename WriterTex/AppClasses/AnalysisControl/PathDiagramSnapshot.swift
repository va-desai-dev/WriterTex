import Foundation
import CoreGraphics

/// Only the drawing's vector data is persisted, never viewport or selection state.
nonisolated struct PathDiagramSnapshot: Hashable, Codable, Sendable {
    var nodes: [PathNode]
    var edges: [PathEdge]
}

nonisolated extension ObservedPathModel {
    func fittedDiagram(directEffects: AnalysisResultTable) -> PathDiagramSnapshot {
        var drawing = diagram ?? PathDiagramSnapshot(nodes: [], edges: [])
        let equationPaths = columns.flatMap { column in paths.filter { $0.target.index == column.index } }
        let rows = Dictionary(uniqueKeysWithValues: zip(equationPaths, directEffects.rows))
        // A model created before layout persistence still gets a readable DAG.
        // `routes()` has already established acyclicity before fitting.
        let needsLayout = drawing.nodes.count != columns.count
            || Set(drawing.nodes.compactMap { $0.column?.index }) != Set(columns.map(\.index))
        if needsLayout {
            var levels: [Int: Int] = [:]
            while levels.count < columns.count {
                for column in columns where levels[column.index] == nil {
                    let parents = paths.filter { $0.target.index == column.index }.map(\.source.index)
                    if parents.allSatisfy({ levels[$0] != nil }) {
                        levels[column.index] = parents.map { levels[$0]! + 1 }.max() ?? 0
                    }
                }
            }
            var rows: [Int: Int] = [:]
            drawing.nodes = columns.map { column in
                let level = levels[column.index]!
                let row = rows[level, default: 0]
                rows[level] = row + 1
                var node = PathNode(label: column.label, shape: .observed,
                                    position: CGPoint(x: 80 + level * 200, y: 60 + row * 110))
                node.column = column
                return node
            }
        }
        // Match by column identity, not edge order or potentially duplicate headers.
        // Rebuild only the model's arrows, retaining their original geometry/style.
        drawing.edges = paths.compactMap { path in
            guard let source = drawing.nodes.first(where: { $0.column?.index == path.source.index }),
                  let target = drawing.nodes.first(where: { $0.column?.index == path.target.index }) else { return nil }
            var edge = drawing.edges.first { $0.sourceID == source.id && $0.targetID == target.id }
                ?? PathEdge(sourceID: source.id, targetID: target.id,
                            type: needsLayout && abs(target.position.x - source.position.x) > 200 ? .unicovariance : .regression,
                            estimateLabel: "", curveOffset: 120)
            if let row = rows[path], row.count > 6, case .number(let beta) = row[4], beta.isFinite {
                // Two significant figures, retaining trailing zeros. Stars use the
                // table's unrounded p-value, never the displayed/rounded beta.
                let stars: String
                if case .probability(let p, let starred) = row[6], starred, p.isFinite {
                    stars = NotebookReport.stars(p)
                } else {
                    stars = ""
                }
                edge.estimateLabel = String(format: "%#.2g", beta) + stars
            } else {
                edge.estimateLabel = NotebookReport.text(.missing)
            }
            return edge
        }
        return drawing
    }
}

nonisolated extension AnalysisOutput {
    /// Also restyles previously saved diagrams from their original coefficient
    /// table, without rerunning the model or consulting the current dataset.
    var standardizedPathDiagram: PathDiagramSnapshot? {
        guard case .pathModel(var model) = step.operation, result.tables.count > 1,
              result.tables[1].rows.count == model.paths.count else { return nil }
        model.diagram = result.pathDiagram ?? model.diagram
        return model.fittedDiagram(directEffects: result.tables[1])
    }
}
