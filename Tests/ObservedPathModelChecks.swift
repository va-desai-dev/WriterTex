import AppKit
import SwiftUI
@testable import WriterTex

@main struct ObservedPathModelChecks {
    @MainActor static func main() async throws {
        AppDefaults.register()
        NSApplication.shared.setActivationPolicy(.accessory)
        let names = ["X", "M1", "M2", "Y"]
        let refs = names.enumerated().map { ColumnReference(index: $0.offset, name: $0.element) }
        func link(_ source: Int, _ target: Int) -> ObservedPathModel.Link {
            .init(source: refs[source], target: refs[target])
        }
        // Orthogonal +/-1 errors give exact known coefficients without a perfect fit.
        let rows: [[String]] = (0..<32).map { row in
            let x = row & 1 == 0 ? -1.0 : 1.0
            let e1 = row & 2 == 0 ? -1.0 : 1.0
            let e2 = row & 4 == 0 ? -1.0 : 1.0
            let ey = row & 8 == 0 ? -1.0 : 1.0
            let m1 = 2 * x + e1
            let m2 = -x + 0.5 * m1 + e2
            let y = 3 * x + 4 * m1 + 5 * m2 + ey
            return [x, m1, m2, y].map { String($0) }
        }
        func snapshot(_ rows: [[String]], types: [Int: CSVArrangement.VariableFlag] = [:]) -> CSVAnalysisSnapshot {
            CSVAnalysisSnapshot(table: CSVTable(columns: names, rows: rows), sourceRows: Array(rows.indices), columnTypes: types)
        }
        func number(_ cell: AnalysisCell) -> Double {
            guard case .number(let value) = cell else { fatalError("Expected numeric cell: \(cell)") }
            return value
        }
        func near(_ cell: AnalysisCell, _ value: Double) { precondition(abs(number(cell) - value) < 1e-9) }
        func rejected(_ body: () throws -> Void) {
            do { try body(); fatalError("Expected validation failure") } catch { }
        }
        let graph = ObservedPathModel(paths: [link(0, 1), link(0, 2), link(1, 2), link(0, 3), link(1, 3), link(2, 3)])
        let step = AnalysisStep(dataset: "paths.csv", missing: .listwise, adjustment: .none, operation: .pathModel(graph))
        let result = try AnalysisKernel.run(step, on: snapshot(rows))
        precondition(result.tables.count == 5 && result.tables[0].rows.count == 3)
        let direct = result.tables[1]
        for (source, target, expected) in [("X", "M1", 2.0), ("X", "M2", -1), ("M1", "M2", 0.5), ("X", "Y", 3), ("M1", "Y", 4), ("M2", "Y", 5)] {
            let row = direct.rows.first { $0[0] == .text(source) && $0[1] == .text(target) }!
            near(row[2], expected)
            precondition(number(row[3]) > 0)
            precondition(number(row[7]) < expected && number(row[8]) > expected)
        }
        let effects = result.tables[3]
        let xy = effects.rows.first { $0[0] == .text("X") && $0[1] == .text("Y") }!
        near(xy[2], 3); near(xy[3], 8); near(xy[4], 11)
        let xm2 = effects.rows.first { $0[0] == .text("X") && $0[1] == .text("M2") }!
        near(xm2[2], -1); near(xm2[3], 1); near(xm2[4], 0)
        let specific = result.tables[2].rows
        near(specific.first { $0[0] == .text("X → M1 → Y") }![1], 8)
        near(specific.first { $0[0] == .text("X → M2 → Y") }![1], -5)
        near(specific.first { $0[0] == .text("X → M1 → M2 → Y") }![1], 5)
        print("PASS: Direct, parallel, serial, negative, and cancelling effects match an orthogonal known-coefficient fixture")

        let simple = AnalysisStep(operation: .pathModel(.init(paths: [link(0, 3)])))
        let simpleResult = try AnalysisKernel.run(simple, on: snapshot(rows))
        near(simpleResult.tables[1].rows[0][2], 11)
        let mediation = AnalysisStep(operation: .pathModel(.init(paths: [link(0, 1), link(1, 3)])))
        let mediationResult = try AnalysisKernel.run(mediation, on: snapshot(rows))
        let mediatedXY = mediationResult.tables[3].rows.first { $0[0] == .text("X") && $0[1] == .text("Y") }!
        near(mediatedXY[2], 0)
        near(mediatedXY[3], 2 * 5.7)
        print("PASS: Direct-only and fully mediated models run without requiring a direct arrow")

        var gappy = rows
        gappy[0][1] = ""
        gappy[1][2] = "NA"
        gappy[2][3] = "invalid"
        var pairwise = step; pairwise.missing = .pairwise
        let complete = try AnalysisKernel.run(pairwise, on: snapshot(gappy), missingCodes: ["NA"])
        precondition(complete.tables[0].rows.allSatisfy { $0[1] == .count(29) })
        precondition(complete.notes.contains { $0.contains("3 of 32") })
        var fail = step; fail.missing = .fail
        rejected { _ = try AnalysisKernel.run(fail, on: snapshot(gappy), missingCodes: ["NA"]) }
        rejected { _ = try AnalysisKernel.run(step, on: snapshot(rows, types: [1: .factor])) }
        rejected { _ = try ObservedPathModel(paths: []).routes() }
        rejected { _ = try ObservedPathModel(paths: [link(0, 0)]).routes() }
        rejected { _ = try ObservedPathModel(paths: [link(0, 1), link(0, 1)]).routes() }
        rejected { _ = try ObservedPathModel(paths: [link(0, 1), link(1, 0)]).routes() }
        rejected { _ = try ObservedPathModel(paths: [link(0, 1), link(1, 2), link(2, 0)]).routes() }
        rejected { _ = try AnalysisKernel.run(step, on: snapshot(Array(rows.prefix(3)))) }
        var collinear = rows
        for index in collinear.indices { collinear[index][1] = collinear[index][0] }
        rejected { _ = try AnalysisKernel.run(step, on: snapshot(collinear)) }
        var constant = rows
        for index in constant.indices { constant[index][3] = "1" }
        rejected { _ = try AnalysisKernel.run(step, on: snapshot(constant)) }
        print("PASS: Common-case missingness, scalar typing, cycle, duplicate, rank, sample-size and variance validation")

        let decoded = try JSONDecoder().decode(AnalysisStep.self, from: JSONEncoder().encode(step))
        precondition(decoded == step)
        let decodedResult = try JSONDecoder().decode(AnalysisResult.self, from: JSONEncoder().encode(result))
        precondition(decodedResult == result)
        let moved = step.mappingColumns { ColumnReference(index: $0.index + 10, name: "Moved " + $0.name) }
        precondition(moved.columns.count == 4 && moved.columns.allSatisfy { $0.index >= 10 && $0.name.hasPrefix("Moved ") })
        print("PASS: Path definitions, results, and column remapping round-trip")

        let folder = URL(fileURLWithPath: "/tmp").appendingPathComponent("observed-path-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let csv = folder.appendingPathComponent("paths.csv")
        try CSVEngine.generate(from: CSVTable(columns: names, rows: rows)).write(to: csv, atomically: true, encoding: .utf8)
        let script = NotebookScript.r(steps: [step], missingCodes: ["NA"], sources: ["paths.csv": .init(frame: "data1", path: csv.path)])
        precondition(!script.contains("library(lavaan)") && script.contains("complete.cases(d)"))
        let rURL = folder.appendingPathComponent("verify.R")
        let assertions = "\nstopifnot(isTRUE(all.equal(path_b, c(2, -1, 0.5, 3, 4, 5), tolerance=1e-9)))\n"
        try (script + assertions).write(to: rURL, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/local/bin/Rscript")
        process.arguments = [rURL.path]
        let output = Pipe(); process.standardOutput = output; process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, String(decoding: data, as: UTF8.self))
        print("PASS: Exported R executes and independently recovers the same path coefficients")

        let file = NotebookFile()
        file.package.datasets["paths.csv"] = Data(CSVEngine.generate(from: CSVTable(columns: names, rows: rows)).utf8)
        let notebook = NotebookModel(file: file)
        let draft = PathModelDraft()
        draft.dataset = "paths.csv"
        await draft.load(from: notebook)
        precondition(draft.columns.count == 4)
        for column in draft.columns { draft.add(column) }
        draft.add(draft.columns[0])
        precondition(draft.canvas.nodes.count == 4)
        for path in graph.paths {
            let source = draft.canvas.nodes.first { $0.column == path.source }!
            let target = draft.canvas.nodes.first { $0.column == path.target }!
            draft.canvas.edges.append(PathEdge(sourceID: source.id, targetID: target.id, type: .regression, estimateLabel: ""))
        }
        let composed = try draft.makeStep()
        guard case .pathModel(let composedModel) = composed.operation else { fatalError("Expected path model") }
        precondition(composedModel.paths == graph.paths)
        precondition(composedModel.diagram?.nodes == draft.canvas.nodes && composedModel.diagram?.edges == draft.canvas.edges)
        draft.canvas.edges[0].type = .covariance
        rejected { _ = try draft.makeStep() }
        draft.canvas.edges[0].type = .regression
        let extra = PathNode(label: "Latent", shape: .latent, position: .zero)
        draft.canvas.nodes.append(extra)
        rejected { _ = try draft.makeStep() }
        draft.canvas.nodes.removeLast()
        precondition(draft.run(in: notebook))
        let saved = notebook.steps.last!
        for _ in 0..<100 where notebook.outputs[saved.id] == nil && notebook.failures[saved.id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(notebook.outputs[saved.id]?.result.tables.count == 5, notebook.failures[saved.id] ?? "Output not saved")
        print("PASS: Dataset selection → canvas graph → Run → saved notebook output")

        let window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 1000, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PathDiagramEditorView(state: draft.canvas, canInsertFigure: false,
            observedVariables: draft.columns, onAddVariable: { draft.add($0) }, onRun: {}, onInsertFigure: { _ in false }))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        // Separate positions for a readable visual check.
        let positions = [CGPoint(x: 150, y: 300), CGPoint(x: 400, y: 150), CGPoint(x: 400, y: 450), CGPoint(x: 700, y: 300)]
        for index in draft.canvas.nodes.indices { draft.canvas.nodes[index].position = positions[index] }
        try await Task.sleep(for: .milliseconds(200))
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/writertex-observed-path-canvas.png"))
        }
        window.close()
        notebook.setColumnType(.factor, column: 1, in: "paths.csv")
        await draft.load(from: notebook)
        precondition(draft.columns.count == 3 && draft.canvas.nodes.isEmpty && draft.canvas.edges.isEmpty)
        print("PASS: Canvas mounts; dataset reload clears bindings and excludes categorical variables")
    }
}
