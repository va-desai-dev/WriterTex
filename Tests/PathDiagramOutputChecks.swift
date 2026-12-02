import AppKit
import SwiftUI
@testable import WriterTex

@main struct PathDiagramOutputChecks {
    @MainActor static func main() async throws {
        AppDefaults.register()
        NSApplication.shared.setActivationPolicy(.accessory)
        let columns = ["X", "M", "Y"].enumerated().map { ColumnReference(index: $0.offset, name: $0.element) }
        var nodes = zip(columns, [CGPoint(x: -400, y: -50), CGPoint(x: -100, y: -200), CGPoint(x: 220, y: 20)]).map { column, point in
            var node = PathNode(label: column.label, shape: .observed, position: point)
            node.column = column
            return node
        }
        nodes[1].size = CGSize(width: 150, height: 60)
        nodes[1].borderWidth = 3
        nodes[1].isBorderDashed = true
        let paths = [(0, 1), (1, 2), (0, 2)].map { ObservedPathModel.Link(source: columns[$0.0], target: columns[$0.1]) }
        var edges = [(0, 1), (1, 2), (0, 2)].map { PathEdge(sourceID: nodes[$0.0].id, targetID: nodes[$0.1].id, type: .regression, estimateLabel: "old label") }
        edges[2].type = .unicovariance
        edges[2].curveOffset = 220
        edges[2].lineWidth = 2.5
        edges[2].isDashed = true
        // An edge's array position must not determine which estimate it receives.
        let drawing = PathDiagramSnapshot(nodes: nodes, edges: edges.reversed())
        let definition = ObservedPathModel(paths: paths, diagram: drawing)
        let step = AnalysisStep(dataset: "path.csv", missing: .listwise, operation: .pathModel(definition))
        let rows = (0..<16).map { index -> [String] in
            let x = index & 1 == 0 ? -1.0 : 1.0
            let m = 2 * x + (index & 2 == 0 ? -1.0 : 1.0)
            let y = 1.5 * x + 3 * m + (index & 4 == 0 ? -1.0 : 1.0)
            return [x, m, y].map { String($0) }
        }
        let snapshot = CSVAnalysisSnapshot(table: CSVTable(columns: columns.map(\.name), rows: rows), sourceRows: Array(rows.indices), columnTypes: [:])
        let result = try AnalysisKernel.run(step, on: snapshot)
        guard let fitted = result.pathDiagram else { fatalError("Missing fitted vector diagram") }
        precondition(fitted.nodes == nodes)
        for (index, label) in ["0.89***", "0.82***", "0.18*"].enumerated() {
            let edge = fitted.edges[index]
            precondition(edge.estimateLabel == label, "Expected standardized beta with table stars: \(edge.estimateLabel)")
            guard case .probability(let p, _) = result.tables[1].rows[index][6] else { fatalError("Missing table p-value") }
            precondition(edge.estimateLabel.filter { $0 == "*" } == NotebookReport.stars(p))
            precondition(edge.id == edges[index].id && edge.sourceID == edges[index].sourceID && edge.targetID == edges[index].targetID)
            var styled = edge; styled.estimateLabel = "old label"
            precondition(styled == edges[index], "Curve and styling must survive estimation")
        }
        precondition(definition.diagram == drawing, "Fitting must not mutate the draft")
        let output = AnalysisOutput(step: step, result: result, missingCodes: [], kernelVersion: AnalysisKernel.version)
        let roundTrip = try AnalysisOutputFile.decode(AnalysisOutputFile(outputs: [output]).encoded())
        precondition(roundTrip.outputs == [output], "Node and edge identities, geometry, and estimates must survive reopening")
        let renamed = step.mappingColumns { ColumnReference(index: $0.index + 1, name: "Renamed " + $0.name) }
        guard case .pathModel(let changed) = renamed.operation else { fatalError("Expected model") }
        precondition(changed.diagram!.nodes.allSatisfy { $0.label.hasPrefix("Renamed ") && $0.column!.index > 0 })
        precondition(output.result.pathDiagram == fitted && output.step == step, "Old output remains frozen when the current step is remapped")
        print("PASS: Fitted labels map by column identity; geometry/style and frozen output survive persistence and column remapping")

        let single = ObservedPathModel(paths: [paths[0]])
        let labelCases: [(Double, AnalysisCell, String)] = [
            (0.8, .probability(0.05), "0.80"),
            (0.1234, .probability(0.049), "0.12*"),
            (-0.00342, .probability(0.009), "-0.0034**"),
            (1, .probability(0.001), "1.0**"),
            (0.999, .probability(0.0009), "1.0***"),
            (0.8, .probability(0.01), "0.80*"),
            (0.8, .probability(0.001, starred: false), "0.80"),
            (0.8, .missing, "0.80"),
            (Double.nan, .probability(0.0001), "—")
        ]
        for (beta, p, expected) in labelCases {
            var table = result.tables[1]
            table.rows = [table.rows[0]]
            table.rows[0][4] = .number(beta)
            table.rows[0][6] = p
            precondition(single.fittedDiagram(directEffects: table).edges[0].estimateLabel == expected)
        }
        var oldBResult = result
        oldBResult.pathDiagram?.edges[0].estimateLabel = "2.0000"
        let oldBOutput = AnalysisOutput(step: step, result: oldBResult, missingCodes: [], kernelVersion: 1)
        precondition(oldBOutput.standardizedPathDiagram?.edges.map(\.estimateLabel) == fitted.edges.map(\.estimateLabel))
        precondition(oldBOutput.result.pathDiagram?.edges[0].estimateLabel == "2.0000", "Presentation must not mutate saved runs")
        print("PASS: Two significant figures retain zeros and signs; stars match table thresholds; existing saved B labels display as beta without rerunning")

        var oldResult = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as! [String: Any]
        oldResult.removeValue(forKey: "pathDiagram")
        let legacy = try JSONDecoder().decode(AnalysisResult.self, from: JSONSerialization.data(withJSONObject: oldResult))
        precondition(legacy.pathDiagram == nil)
        var oldModel = try JSONSerialization.jsonObject(with: JSONEncoder().encode(definition)) as! [String: Any]
        oldModel.removeValue(forKey: "diagram")
        let legacyModel = try JSONDecoder().decode(ObservedPathModel.self, from: JSONSerialization.data(withJSONObject: oldModel))
        let legacyRun = try AnalysisKernel.run(AnalysisStep(operation: .pathModel(legacyModel)), on: snapshot)
        precondition(legacyRun.pathDiagram?.nodes.count == 3 && legacyRun.pathDiagram?.edges.count == 3)
        precondition(Set(legacyRun.pathDiagram!.nodes.map { $0.position.x }).count == 3)
        precondition(legacyRun.pathDiagram!.edges[2].type.isCurve, "An automatically placed direct path must bend around the mediator")
        print("PASS: Older outputs decode; rerunning a model without stored layout generates a diagram")

        let presentation = PathDiagramPresentation(fitted)
        precondition(presentation.bounds.minX < -400 && presentation.bounds.minY < -200)
        for size in [CGSize(width: 900, height: 400), CGSize(width: 320, height: 240)] {
            let transform = presentation.transform(in: size)
            let bounds = presentation.bounds
            precondition(bounds.minX * transform.scale + transform.offsetX >= -0.01)
            precondition(bounds.maxX * transform.scale + transform.offsetX <= size.width + 0.01)
            precondition(bounds.minY * transform.scale + transform.offsetY >= -0.01)
            precondition(bounds.maxY * transform.scale + transform.offsetY <= size.height + 0.01)
        }
        precondition(presentation.state.selectedNodeID == nil && presentation.state.selectedEdgeID == nil)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        presentation.state.copyFigure(to: pasteboard)
        precondition(pasteboard.data(forType: .png) != nil && pasteboard.data(forType: .tiff) != nil)
        let copied = presentation.state.figureImage()!
        let copyScale = min(1, 468 / presentation.bounds.width)
        precondition(abs(copied.size.height - presentation.bounds.height * copyScale) < 0.01,
                     "Copied figure must include the curve and label bounds")
        print("PASS: Copy Diagram supplies manuscript-ready PNG/TIFF with the entire fitted curve")
        let window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 900, height: 500), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PathModelResultView(diagram: fitted).padding(20).frame(width: 900, height: 500))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("View did not render") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/writertex-fitted-path-output.png"))
        window.close()
        print("PASS: Saved diagram renders through the vector canvas and fits wide/narrow cards with curved arrows and negative coordinates")
    }
}
