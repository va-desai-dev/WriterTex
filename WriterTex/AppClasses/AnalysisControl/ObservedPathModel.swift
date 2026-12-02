import Foundation

/// Recursive linear path models: observed scalar variables and directed arrows.
/// Column identity is positional, independent of canvas labels and layout.
nonisolated struct ObservedPathModel: Hashable, Codable, Sendable {
    struct Link: Hashable, Codable, Sendable {
        var source: ColumnReference
        var target: ColumnReference
    }
    var paths: [Link]
    var diagram: PathDiagramSnapshot? = nil
    var intervals = PathIntervalOptions()

    var columns: [ColumnReference] {
        var seen = Set<Int>()
        return paths.flatMap { [$0.source, $0.target] }.filter { seen.insert($0.index).inserted }
    }

    func mappingColumns(_ transform: (ColumnReference) -> ColumnReference) -> Self {
        var mapped = self
        mapped.paths = paths.map { Link(source: transform($0.source), target: transform($0.target)) }
        if let nodes = diagram?.nodes {
            mapped.diagram?.nodes = nodes.map { node in
                var node = node
                if let column = node.column {
                    node.column = transform(column)
                    node.label = node.column!.label
                }
                return node
            }
        }
        return mapped
    }

    /// Every directed route, including single arrows. Shared by native analysis
    /// and R export so serial and parallel effects describe the same model.
    func routes() throws -> [[Int]] {
        guard !paths.isEmpty else {
            throw CSVAnalysisError.invalidStep(String(localized: "Connect at least two observed variables with a directed arrow."))
        }
        var identities: [Int: ColumnReference] = [:]
        var pairs = Set<[Int]>()
        for path in paths {
            for column in [path.source, path.target] {
                guard column.index >= 0, identities[column.index] == nil || identities[column.index] == column else {
                    throw CSVAnalysisError.invalidStep(String(localized: "Each variable must refer to one valid dataset column."))
                }
                identities[column.index] = column
            }
            guard path.source.index != path.target.index,
                  pairs.insert([path.source.index, path.target.index]).inserted else {
                throw CSVAnalysisError.invalidStep(String(localized: "Remove self-links and duplicate arrows from the path model."))
            }
        }
        // Validate acyclicity before enumerating routes.
        var remaining = Set(columns.map(\.index))
        while !remaining.isEmpty {
            let roots = remaining.filter { node in
                !paths.contains { $0.target.index == node && remaining.contains($0.source.index) }
            }
            guard !roots.isEmpty else {
                throw CSVAnalysisError.invalidStep(String(localized: "Feedback loops are not supported. Arrows must form an acyclic path model."))
            }
            remaining.subtract(roots)
        }
        var routes: [[Int]] = []
        var pending = paths.indices.map { [$0] }
        while let route = pending.popLast() {
            routes.append(route)
            guard routes.count + pending.count <= 10_000 else {
                throw CSVAnalysisError.invalidStep(String(localized: "This model has too many indirect paths. Simplify the diagram before running it."))
            }
            let target = paths[route.last!].target.index
            for index in paths.indices where paths[index].source.index == target {
                pending.append(route + [index])
            }
        }
        return routes
    }
}

nonisolated extension ObservedPathModel {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        paths = try values.decode([Link].self, forKey: .paths)
        diagram = try values.decodeIfPresent(PathDiagramSnapshot.self, forKey: .diagram)
        intervals = try values.decodeIfPresent(PathIntervalOptions.self, forKey: .intervals) ?? PathIntervalOptions()
    }
}

nonisolated enum ObservedPathAnalysis {
    static func run(_ definition: ObservedPathModel, step: AnalysisStep, snapshot: CSVAnalysisSnapshot,
                    missingCodes: Set<String>, notes: inout [String]) throws -> (tables: [AnalysisResultTable], diagram: PathDiagramSnapshot) {
        try definition.intervals.validate()
        let routes = try definition.routes()
        let references = definition.columns
        var columns: [Int: CSVAnalysisSnapshot.NumericColumn] = [:]
        for reference in references {
            if let type = snapshot.columnTypes[reference.index], type != .numeric && type != .integer {
                throw CSVAnalysisError.invalidStep(String(localized: "“\(reference.label)” must be a scalar numeric variable for this path model."))
            }
            let column = try snapshot.numericColumn(at: reference.index, missingCodes: missingCodes)
            columns[reference.index] = column
            if !column.invalidRows.isEmpty {
                notes.append(String(localized: "\(reference.label): \(column.invalidRows.count) cells were not numbers."))
            }
        }
        let count = snapshot.table.rows.count
        let rows = (0..<count).filter { row in references.allSatisfy { columns[$0.index]!.values[row] != nil } }
        if step.missing == .fail, rows.count != count {
            throw CSVAnalysisError.missingValues(String(localized: "\(count - rows.count) of \(count) rows have a missing or unusable value, and this step is set to fail on missing."))
        }
        notes.append(String(localized: "All equations use the same \(rows.count) complete rows; \(count - rows.count) of \(count) rows were excluded across the model variables."))
        notes.append(String(localized: "Observed scalar variables only. Each outcome is fitted by ordinary least squares with an intercept and all its incoming predictors. Residuals are assumed uncorrelated across equations; causal interpretation requires additional assumptions."))
        notes.append(String(localized: "Direct-path confidence intervals and p-values are unadjusted OLS results. Indirect and total-effect confidence intervals are reported separately; global SEM fit indices are not computed."))
        var estimates = [Double](repeating: 0, count: definition.paths.count)
        var standardized = estimates
        var coefficientCovariance = [[Double]](repeating: estimates, count: estimates.count)
        var fittedEquations: [PathEffectInference.Equation] = []
        var direct: [[AnalysisCell]] = []
        var equations: [[AnalysisCell]] = []
        for outcome in references {
            let incoming = definition.paths.indices.filter { definition.paths[$0].target.index == outcome.index }
            guard !incoming.isEmpty else { continue }
            let predictors = incoming.map { definition.paths[$0].source }
            let outcomeValues = rows.map { columns[outcome.index]!.values[$0]! }
            let predictorValues = predictors.map { predictor in rows.map { columns[predictor.index]!.values[$0]! } }
            guard let fit = Statistics.regression(outcome: outcomeValues, predictors: predictorValues,
                                                 names: predictors.map(\.label)), fit.terms.allSatisfy({ $0.estimate.isFinite }) else {
                throw CSVAnalysisError.notEnoughData(String(localized: "Could not fit “\(outcome.label)”. Check for too few complete rows, constant variables, or collinear predictors."))
            }
            fittedEquations.append(.init(edges: incoming, outcome: outcomeValues, predictors: predictorValues))
            for (i, edge) in incoming.enumerated() {
                for (j, other) in incoming.enumerated() {
                    coefficientCovariance[edge][other] = fit.coefficientCovariance[i + 1][j + 1]
                }
            }
            equations.append([.text(outcome.label), .count(fit.observations), .number(fit.terms[0].estimate),
                              .number(fit.rSquared), .number(fit.adjustedRSquared),
                              .number(fit.residualStandardError), .count(fit.denominatorDF)])
            for (position, edge) in incoming.enumerated() {
                let term = fit.terms[position + 1]
                estimates[edge] = term.estimate
                standardized[edge] = term.standardized ?? .nan
                direct.append([.text(definition.paths[edge].source.label), .text(outcome.label),
                               .number(term.estimate), .number(term.standardError),
                               term.standardized.map(AnalysisCell.number) ?? .missing,
                               term.t.isFinite ? .number(term.t) : .missing,
                               term.p.isFinite ? .probability(term.p) : .missing,
                               .number(term.lowerBound), .number(term.upperBound)])
            }
        }
        var intervalEffects: [PathEffectExpression] = []
        var indirect: [[AnalysisCell]] = []
        for route in routes where route.count > 1 {
            intervalEffects.append(PathEffectExpression(routes: [route]))
            let labels = [definition.paths[route[0]].source.label] + route.map { definition.paths[$0].target.label }
            indirect.append([.text(labels.joined(separator: " → ")),
                             .number(route.reduce(1) { $0 * estimates[$1] }),
                             .number(route.reduce(1) { $0 * standardized[$1] })])
        }
        var effects: [[AnalysisCell]] = []
        var standardizedEffects: [[AnalysisCell]] = []
        for source in references {
            for target in references where source.index != target.index {
                let connecting = routes.filter {
                    definition.paths[$0[0]].source.index == source.index && definition.paths[$0.last!].target.index == target.index
                }
                guard !connecting.isEmpty else { continue }
                let directEffect = connecting.filter { $0.count == 1 }.reduce(0.0) { $0 + estimates[$1[0]] }
                let indirectEffect = connecting.filter { $0.count > 1 }.reduce(0.0) { sum, route in
                    sum + route.reduce(1) { $0 * estimates[$1] }
                }
                intervalEffects.append(PathEffectExpression(routes: connecting.filter { $0.count > 1 }))
                intervalEffects.append(PathEffectExpression(routes: connecting))
                effects.append([.text(source.label), .text(target.label), .number(directEffect),
                                .number(indirectEffect), .number(directEffect + indirectEffect)])
                let directBeta = PathEffectExpression(routes: connecting.filter { $0.count == 1 }).value(at: standardized)
                let indirectBeta = PathEffectExpression(routes: connecting.filter { $0.count > 1 }).value(at: standardized)
                let totalBeta = PathEffectExpression(routes: connecting).value(at: standardized)
                standardizedEffects.append([.text(source.label), .text(target.label), .number(directBeta),
                                            .number(indirectBeta), .number(totalBeta)])
            }
        }
        let intervals = try PathEffectInference.intervals(for: intervalEffects, estimates: estimates,
            covariance: coefficientCovariance, equations: fittedEquations, options: definition.intervals, notes: &notes)
        for index in indirect.indices {
            indirect[index] += intervals[index].unstandardized.cells
            indirect[index] += intervals[index].standardized.cells
        }
        for index in effects.indices {
            effects[index] += intervals[indirect.count + index * 2].unstandardized.cells
            effects[index] += intervals[indirect.count + index * 2 + 1].unstandardized.cells
            standardizedEffects[index] += intervals[indirect.count + index * 2].standardized.cells
            standardizedEffects[index] += intervals[indirect.count + index * 2 + 1].standardized.cells
        }
        var tables = [
            AnalysisResultTable(caption: String(localized: "Outcome equations"),
                columns: [String(localized: "Outcome"), "N", String(localized: "Intercept"), "R²", String(localized: "Adjusted R²"), String(localized: "Residual SE"), "df"], rows: equations),
            AnalysisResultTable(caption: String(localized: "Direct effects"),
                columns: [String(localized: "From"), String(localized: "To"), "B", "SE", "β", "t", "p", String(localized: "\(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "\(NumericalLocalizations.ninetyFivePercent) CI upper")], rows: direct)
        ]
        if !indirect.isEmpty {
            tables.append(AnalysisResultTable(caption: String(localized: "Specific indirect effects"),
                columns: [String(localized: "Path"), "B", "β", String(localized: "B \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "B \(NumericalLocalizations.ninetyFivePercent) CI upper"), String(localized: "β \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "β \(NumericalLocalizations.ninetyFivePercent) CI upper")], rows: indirect))
        }
        tables.append(AnalysisResultTable(caption: String(localized: "Effect decomposition"),
            columns: [String(localized: "From"), String(localized: "To"), String(localized: "Direct"), String(localized: "Total indirect"), String(localized: "Total"), String(localized: "Indirect \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "Indirect \(NumericalLocalizations.ninetyFivePercent) CI upper"), String(localized: "Total \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "Total \(NumericalLocalizations.ninetyFivePercent) CI upper")], rows: effects))
        tables.append(AnalysisResultTable(caption: String(localized: "Standardized effect decomposition"),
            columns: [String(localized: "From"), String(localized: "To"), String(localized: "Direct β"), String(localized: "Total indirect β"), String(localized: "Total β"), String(localized: "Indirect β \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "Indirect β \(NumericalLocalizations.ninetyFivePercent) CI upper"), String(localized: "Total β \(NumericalLocalizations.ninetyFivePercent) CI lower"), String(localized: "Total β \(NumericalLocalizations.ninetyFivePercent) CI upper")], rows: standardizedEffects))
        return (tables, definition.fittedDiagram(directEffects: tables[1]))
    }
}
