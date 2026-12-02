import AppKit
import SwiftUI
@testable import WriterTex

@main struct PathEffectInferenceChecks {
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        AppDefaults.register()
        NSApplication.shared.setActivationPolicy(.accessory)
        let names = ["X", "M", "Y"]
        let refs = names.enumerated().map { ColumnReference(index: $0.offset, name: $0.element) }
        let links = [(0, 1), (1, 2), (0, 2)].map { ObservedPathModel.Link(source: refs[$0.0], target: refs[$0.1]) }
        let graph = ObservedPathModel(paths: links)
        let rows = (0..<64).map { i -> [String] in
            let x = i & 1 == 0 ? -1.0 : 1.0
            let m = 2 * x + (i & 2 == 0 ? -1.0 : 1.0)
            let y = 1.5 * x + 3 * m + (i & 4 == 0 ? -1.0 : 1.0)
            return [x, m, y].map { String($0) }
        }
        func snapshot(_ data: [[String]]) -> CSVAnalysisSnapshot {
            .init(table: .init(columns: names, rows: data), sourceRows: Array(data.indices), columnTypes: [:])
        }
        func step(_ model: ObservedPathModel) -> AnalysisStep {
            .init(dataset: "data.csv", missing: .listwise, operation: .pathModel(model))
        }
        func number(_ cell: AnalysisCell) -> Double {
            guard case .number(let value) = cell else { fatalError("Expected numeric cell") }
            return value
        }
        func near(_ actual: Double, _ expected: Double, _ label: String) {
            precondition(abs(actual - expected) < 1e-8, "\(label): \(actual) != \(expected)")
        }
        func rejected(_ action: () throws -> Void) {
            do { try action(); fatalError("Expected validation failure") } catch { }
        }
        let delta = try AnalysisKernel.run(step(graph), on: snapshot(rows))
        let indirect = delta.tables[2].rows.first { $0[0] == .text("X → M → Y") }!
        let total = delta.tables[3].rows.first { $0[0] == .text("X") && $0[1] == .text("Y") }!
        let z = 1.959963984540054
        // Exact fixture: Var(a)=1/62, Var(b)=1/61, Var(c)=5/61, Cov(b,c)=-2/61.
        let indirectHalf = z * sqrt(9.0 / 62 + 4.0 / 61)
        let totalHalf = z * sqrt(9.0 / 62 + 1.0 / 61)
        near(number(indirect[3]), 6 - indirectHalf, "Indirect delta lower")
        near(number(indirect[4]), 6 + indirectHalf, "Indirect delta upper")
        near(number(total[5]), 6 - indirectHalf, "Aggregate indirect lower")
        near(number(total[7]), 7.5 - totalHalf, "Total lower includes negative within-equation covariance")
        near(number(total[8]), 7.5 + totalHalf, "Total upper")
        let zero = PathEffectExpression(routes: [[0, 1], [0, 2, 3]])
        precondition(zero.gradient(at: [0, 2, 3, 4]) == [14, 0, 0, 0])
        print("PASS: Delta intervals match exact analytic mediation values, including covariance and zero coefficients")

        var bootstrapGraph = graph
        bootstrapGraph.intervals = .init(method: .bootstrap, iterations: 500, seed: 314159)
        let boot = try AnalysisKernel.run(step(bootstrapGraph), on: snapshot(rows))
        let repeated = try AnalysisKernel.run(step(bootstrapGraph), on: snapshot(rows))
        precondition(boot.tables == repeated.tables)
        precondition(boot.tables[1] == delta.tables[1], "Bootstrap CI selection must not change direct OLS tests or diagram stars")
        precondition(boot.pathDiagram!.edges.map(\.estimateLabel) == delta.pathDiagram!.edges.map(\.estimateLabel))
        precondition(boot.notes.contains { $0.contains("500 successful of 500") && $0.contains("314159") }, boot.notes.joined(separator: "\n"))
        var changedSeed = bootstrapGraph; changedSeed.intervals.seed = 271828
        let other = try AnalysisKernel.run(step(changedSeed), on: snapshot(rows))
        precondition(boot.tables[2].rows != other.tables[2].rows)
        for table in [boot.tables[2], boot.tables[3]] {
            for row in table.rows {
                precondition(row.allSatisfy { if case .number(let v) = $0 { return v.isFinite }; return true })
            }
        }
        let gappy = rows + [["", "0", "0"], ["0", "NA", "0"], ["0", "0", "bad"]]
        let missing = try AnalysisKernel.run(step(bootstrapGraph), on: snapshot(gappy), missingCodes: ["NA"])
        precondition(missing.tables == boot.tables, "Resampling must follow joint complete-case selection")
        var fail = step(bootstrapGraph); fail.missing = .fail
        rejected { _ = try AnalysisKernel.run(fail, on: snapshot(gappy), missingCodes: ["NA"]) }
        print("PASS: Seeded joint bootstrap is reproducible; seeds alter intervals; missingness is aligned; direct tests stay analytical")

        let betaTotal = delta.tables[4].rows.first { $0[0] == .text("X") && $0[1] == .text("Y") }!
        let scale = 1 / sqrt(66.25)
        near(number(indirect[2]), 6 * scale, "Specific standardized indirect")
        near(number(betaTotal[3]), 6 * scale, "Combined standardized indirect")
        near(number(betaTotal[4]), 7.5 * scale, "Standardized total")
        near(number(betaTotal[5]), number(indirect[5]), "Specific and combined beta CI lower")
        precondition(abs(number(indirect[5]) - number(indirect[3]) * scale) > 1e-4,
                     "Delta beta CI must account for estimated SD uncertainty")
        precondition(abs(number(boot.tables[2].rows[0][5]) - number(boot.tables[2].rows[0][3]) * scale) > 1e-4,
                     "Bootstrap must recompute SDs, rather than scale B bounds")
        // Unit conversions and offsets change B, but not standardized effects or CIs.
        let scaledRows = rows.map { row in
            [String(Double(row[0])! * 3 + 11), String(Double(row[1])! * 0.5 - 7), String(Double(row[2])! * 4 + 2)]
        }
        for (model, original) in [(graph, delta), (bootstrapGraph, boot)] {
            let scaled = try AnalysisKernel.run(step(model), on: snapshot(scaledRows))
            for (a, b) in zip(scaled.tables[2].rows, original.tables[2].rows) {
                for column in [2, 5, 6] { near(number(a[column]), number(b[column]), "Unit-invariant specific beta output") }
            }
            for (a, b) in zip(scaled.tables[4].rows, original.tables[4].rows) {
                for column in 2...8 { near(number(a[column]), number(b[column]), "Unit-invariant standardized decomposition") }
            }
        }
        print("PASS: Standardized effects match betas; both CI methods include SD uncertainty and are invariant to units")

        var binary = ObservedPathModel(paths: [.init(source: refs[0], target: refs[2])], intervals: .init(method: .bootstrap, iterations: 500, seed: 12345))
        let partial = try AnalysisKernel.run(step(binary), on: snapshot([
            ["0", "0", "0"], ["0", "0", "1"], ["0", "0", "2"],
            ["1", "0", "2"], ["1", "0", "3"], ["1", "0", "5"]]))
        precondition(partial.notes.contains { $0.contains("successful of 500") && !$0.contains("500 successful") })
        binary.intervals.iterations = 200
        rejected { _ = try AnalysisKernel.run(step(binary), on: snapshot([
            ["0", "0", "0"], ["0", "0", "1"], ["0", "0", "2"], ["1", "0", "4"]])) }
        for options in [PathIntervalOptions(method: .bootstrap, iterations: 199), .init(method: .bootstrap, iterations: 100001),
                        .init(method: .bootstrap, seed: 0), .init(method: .bootstrap, seed: 2147483647)] {
            rejected { try options.validate() }
        }
        var legacyObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(graph)) as! [String: Any]
        legacyObject.removeValue(forKey: "intervals")
        let legacy = try JSONDecoder().decode(ObservedPathModel.self, from: JSONSerialization.data(withJSONObject: legacyObject))
        precondition(legacy.intervals == PathIntervalOptions())
        let encoded = try JSONEncoder().encode(step(bootstrapGraph))
        let decoded = try JSONDecoder().decode(AnalysisStep.self, from: encoded)
        precondition(decoded.operation == step(bootstrapGraph).operation)
        let mapped = decoded.mappingColumns { ColumnReference(index: $0.index + 10, name: $0.name) }
        guard case .pathModel(let mappedGraph) = mapped.operation else { fatalError("Expected model") }
        precondition(mappedGraph.intervals == bootstrapGraph.intervals)
        print("PASS: Failed draws are counted; excessive failures and invalid settings stop; settings persist/remap and old models default to delta")

        let folder = URL(fileURLWithPath: "/tmp").appendingPathComponent("path-ci-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let csv = folder.appendingPathComponent("data.csv")
        try CSVEngine.generate(from: .init(columns: names, rows: rows)).write(to: csv, atomically: true, encoding: .utf8)
        func intervals(_ result: AnalysisResult, standardized: Bool = false) -> [[Double]] {
            let offset = standardized ? 2 : 0
            var values = result.tables[2].rows.map { [number($0[3 + offset]), number($0[4 + offset])] }
            for row in result.tables[standardized ? 4 : 3].rows {
                values.append([number(row[5]), number(row[6])])
                values.append([number(row[7]), number(row[8])])
            }
            return values
        }
        func runR(_ graph: ObservedPathModel, expected: [[Double]], betaExpected: [[Double]]) throws {
            let script = NotebookScript.r(steps: [step(graph)], missingCodes: ["NA"], sources: ["data.csv": .init(frame: "data1", path: csv.path)])
            let values = expected.flatMap { $0 }.map { String($0) }.joined(separator: ", ")
            let betaValues = betaExpected.flatMap { $0 }.map { String($0) }.joined(separator: ", ")
            var assertion = "\nexpected <- matrix(c(\(values)), ncol=2, byrow=TRUE)\nstopifnot(max(abs(path_ci - expected)) < 1e-8)\n"
            assertion += "expected_beta <- matrix(c(\(betaValues)), ncol=2, byrow=TRUE)\nstopifnot(max(abs(path_beta_ci - expected_beta)) < 1e-8)\n"
            if graph.intervals.method == .delta {
                // Independently differentiate the whole statistic by case weights.
                // This checks slope/scale covariance without reusing the analytic IF.
                assertion += """
                weighted_effects <- function(w) {
                  b <- numeric(length(path_b))
                  weighted_sd <- function(v) sqrt(sum(w * (v - weighted.mean(v, w))^2) / sum(w))
                  for (equation in path_equations) {
                    fit <- lm(reformulate(equation$predictors, equation$outcome), data = d, weights = w)
                    b[equation$edges] <- unname(coef(fit)[-1]) *
                      vapply(d[equation$predictors], weighted_sd, numeric(1)) / weighted_sd(d[[equation$outcome]])
                  }
                  vapply(path_effects, path_value, numeric(1), b = b)
                }
                eps <- 1e-5
                numerical_if <- t(vapply(seq_len(nrow(d)), function(i) {
                  plus <- minus <- rep(1, nrow(d)); plus[i] <- 1 + eps; minus[i] <- 1 - eps
                  nrow(d) * (weighted_effects(plus) - weighted_effects(minus)) / (2 * eps)
                }, numeric(length(path_effects))))
                numerical_se <- apply(numerical_if, 2, sd) / sqrt(nrow(d))
                stopifnot(max(abs((path_beta_ci[, 2] - path_beta_ci[, 1]) / (2 * qnorm(.975)) - numerical_se)) < 1e-7)
                
                """
            }
            let url = folder.appendingPathComponent("\(graph.intervals.method.rawValue).R")
            try (script + assertion).write(to: url, atomically: true, encoding: .utf8)
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/local/bin/Rscript"); process.arguments = [url.path]
            let output = Pipe(); process.standardOutput = output; process.standardError = output
            try process.run(); let data = output.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
            precondition(process.terminationStatus == 0, String(decoding: data, as: UTF8.self))
        }
        try runR(graph, expected: intervals(delta), betaExpected: intervals(delta, standardized: true))
        try runR(bootstrapGraph, expected: intervals(boot), betaExpected: intervals(boot, standardized: true))
        print("PASS: Independent R lm/vcov delta and seeded R bootstrap reproduce every native effect interval")

        let serialNames = ["X", "M1", "M2", "Y"]
        let serialColumns = serialNames.enumerated().map { ColumnReference(index: $0.offset, name: $0.element) }
        let serialRows = (0..<64).map { i -> [String] in
            let x = i & 1 == 0 ? -1.0 : 1.0
            let m1 = 2 * x + (i & 2 == 0 ? -1.0 : 1.0)
            let m2 = -x + 0.5 * m1 + (i & 4 == 0 ? -1.0 : 1.0)
            let y = 3 * x + 4 * m1 + 5 * m2 + (i & 8 == 0 ? -1.0 : 1.0)
            return [x, m1, m2, y].map { String($0) }
        }
        let serialSnapshot = CSVAnalysisSnapshot(table: .init(columns: serialNames, rows: serialRows),
                                                 sourceRows: Array(serialRows.indices), columnTypes: [:])
        var serialGraph = ObservedPathModel(paths: [(0, 1), (0, 2), (1, 2), (0, 3), (1, 3), (2, 3)].map {
            .init(source: serialColumns[$0.0], target: serialColumns[$0.1])
        })
        try CSVEngine.generate(from: serialSnapshot.table).write(to: csv, atomically: true, encoding: .utf8)
        let serialDelta = try AnalysisKernel.run(step(serialGraph), on: serialSnapshot)
        try runR(serialGraph, expected: intervals(serialDelta), betaExpected: intervals(serialDelta, standardized: true))
        serialGraph.intervals = bootstrapGraph.intervals
        let serialBoot = try AnalysisKernel.run(step(serialGraph), on: serialSnapshot)
        try runR(serialGraph, expected: intervals(serialBoot), betaExpected: intervals(serialBoot, standardized: true))
        let cancelled = serialDelta.tables[3].rows.first { $0[0] == .text("X") && $0[1] == .text("M2") }!
        near(number(cancelled[4]), 0, "Cancelling total effect")
        precondition(number(cancelled[7]) < 0 && number(cancelled[8]) > 0)
        print("PASS: Serial and parallel paths, shared-coefficient covariance, and cancelling totals match R for both CI methods")
        try CSVEngine.generate(from: .init(columns: names, rows: rows)).write(to: csv, atomically: true, encoding: .utf8)

        let file = NotebookFile(); file.package.datasets["data.csv"] = try Data(contentsOf: csv)
        let notebook = NotebookModel(file: file)
        let draft = PathModelDraft(); draft.dataset = "data.csv"
        await draft.load(from: notebook)
        for column in draft.columns { draft.add(column) }
        draft.canvas.edges = links.map { path in
            PathEdge(sourceID: draft.canvas.nodes.first { $0.column == path.source }!.id,
                     targetID: draft.canvas.nodes.first { $0.column == path.target }!.id, type: .regression, estimateLabel: "")
        }
        draft.intervalMethod = .bootstrap
        draft.bootstrapIterations = "500"
        draft.bootstrapSeed = "314159"
        guard case .pathModel(let configured) = try draft.makeStep().operation else { fatalError("Expected model") }
        precondition(configured.intervals == bootstrapGraph.intervals)
        draft.bootstrapSeed = ""
        guard case .pathModel(let defaultSeed) = try draft.makeStep().operation else { fatalError("Expected model") }
        precondition(defaultSeed.intervals.seed == 12345)
        draft.bootstrapIterations = "five thousand"
        rejected { _ = try draft.makeStep() }
        draft.bootstrapIterations = "500"
        draft.bootstrapSeed = "1.2"
        rejected { _ = try draft.makeStep() }
        print("PASS: Composer validates iteration/seed overrides and records its reproducible default seed")
        draft.bootstrapIterations = "5000"
        draft.bootstrapSeed = ""
        let window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 760, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PathModelComposer(model: notebook, draft: draft))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        for method in PathIntervalOptions.Method.allCases {
            draft.intervalMethod = method
            try await Task.sleep(for: .milliseconds(120))
            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/writertex-path-ci-\(method.rawValue).png"))
            }
        }
        window.close()
        print("PASS: Both CI-method controls mount in the path composer at 760 points")
    }
}
