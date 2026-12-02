import Foundation

nonisolated struct PathIntervalOptions: Hashable, Codable, Sendable {
    enum Method: String, Codable, CaseIterable, Identifiable, Sendable {
        case delta, bootstrap
        var id: String { rawValue }
        var title: String {
            switch self {
            case .delta: String(localized: "Delta Method")
            case .bootstrap: String(localized: "Percentile Bootstrap")
            }
        }
    }
    var method = Method.delta
    var iterations = 5_000
    var seed = 12_345

    func validate() throws {
        guard method == .bootstrap else { return }
        guard (200...100_000).contains(iterations) else {
            throw CSVAnalysisError.invalidStep(String(localized: "Choose between 200 and 100,000 bootstrap iterations."))
        }
        guard (1...2_147_483_646).contains(seed) else {
            throw CSVAnalysisError.invalidStep(String(localized: "The bootstrap seed must be a whole number from 1 to 2,147,483,646."))
        }
    }
}

/// Sum of products of directed-path coefficients. A gradient is formed without
/// dividing by coefficients, so zero paths and cancelling effects remain valid.
nonisolated struct PathEffectExpression {
    var routes: [[Int]]

    func value(at coefficients: [Double]) -> Double {
        routes.reduce(0) { sum, route in sum + route.reduce(1) { $0 * coefficients[$1] } }
    }

    func gradient(at coefficients: [Double]) -> [Double] {
        var gradient = [Double](repeating: 0, count: coefficients.count)
        for route in routes {
            for edge in route {
                gradient[edge] += route.filter { $0 != edge }.reduce(1) { $0 * coefficients[$1] }
            }
        }
        return gradient
    }
}

nonisolated enum PathEffectInference {
    struct Equation {
        let edges: [Int]
        let outcome: [Double]
        let predictors: [[Double]]
    }
    struct Interval {
        let lower: Double
        let upper: Double
        var cells: [AnalysisCell] { [.number(lower), .number(upper)] }
    }
    struct EffectIntervals {
        let unstandardized: Interval
        let standardized: Interval
    }

    static func intervals(for effects: [PathEffectExpression], estimates: [Double], covariance: [[Double]],
                          equations: [Equation], options: PathIntervalOptions,
                          notes: inout [String]) throws -> [EffectIntervals] {
        try options.validate()
        guard let count = equations.first?.outcome.count, count > 1 else { throw CSVAnalysisError.invalidColumn }
        switch options.method {
        case .delta:
            notes.append(String(localized: "\(NumericalLocalizations.ninetyFivePercent) indirect and total-effect intervals use the first-order delta method with the full within-equation OLS coefficient covariance and zero cross-equation covariance under the model’s independent-error assumption. Intervals are for unstandardized B; they use normal critical values and residual-df-adjusted OLS variances, not lavaan’s ML variance scaling."))
            notes.append(String(localized: "Standardized β intervals use a joint empirical delta (sandwich) calculation, including uncertainty in sample standard deviations and their covariance with all path coefficients. These normal-approximation intervals are not obtained by rescaling the B interval."))
            var betas = estimates
            var influence = [[Double]](repeating: [Double](repeating: 0, count: count), count: estimates.count)
            for equation in equations {
                let variables = [[Double](repeating: 1, count: count)] + equation.predictors
                guard let fit = LeastSquares.solve(design: variables.flatMap { $0 }, observations: count,
                                                   terms: variables.count, outcome: equation.outcome) else {
                    throw CSVAnalysisError.notEnoughData(String(localized: "Could not compute standardized effect intervals."))
                }
                let yMean = equation.outcome.reduce(0, +) / Double(count)
                let ySquares = equation.outcome.map { ($0 - yMean) * ($0 - yMean) }
                let yVariance = ySquares.reduce(0, +) / Double(count)
                for (position, edge) in equation.edges.enumerated() {
                    let x = equation.predictors[position]
                    let xMean = x.reduce(0, +) / Double(count)
                    let xSquares = x.map { ($0 - xMean) * ($0 - xMean) }
                    let xVariance = xSquares.reduce(0, +) / Double(count)
                    let ratio = sqrt(xVariance / yVariance)
                    betas[edge] = estimates[edge] * ratio
                    for row in 0..<count {
                        var fitted = 0.0, slopeInfluence = 0.0
                        for term in variables.indices {
                            fitted += fit.coefficients[term] * variables[term][row]
                            slopeInfluence += fit.covariance[position + 1][term] * variables[term][row]
                        }
                        slopeInfluence *= Double(count) * (equation.outcome[row] - fitted)
                        // IF(log sd) = ((x - mean)^2 / variance - 1) / 2.
                        influence[edge][row] = ratio * slopeInfluence
                            + betas[edge] * 0.5 * (xSquares[row] / xVariance - ySquares[row] / yVariance)
                    }
                }
            }
            return try effects.map { effect in
                let gradient = effect.gradient(at: estimates)
                var variance = 0.0
                for row in gradient.indices {
                    for column in gradient.indices {
                        variance += gradient[row] * covariance[row][column] * gradient[column]
                    }
                }
                let value = effect.value(at: estimates)
                let half = 1.959963984540054 * max(0, variance).squareRoot()
                let beta = effect.value(at: betas)
                let betaGradient = effect.gradient(at: betas)
                let caseInfluence = (0..<count).map { row in
                    betaGradient.indices.reduce(0.0) { $0 + betaGradient[$1] * influence[$1][row] }
                }
                let mean = caseInfluence.reduce(0, +) / Double(count)
                let betaVariance = caseInfluence.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
                    / (Double(count) * Double(count - 1))
                let betaHalf = 1.959963984540054 * sqrt(betaVariance)
                guard value.isFinite, variance.isFinite, half.isFinite, beta.isFinite, betaHalf.isFinite else {
                    throw CSVAnalysisError.notEnoughData(String(localized: "The effect confidence intervals could not be computed. Check the scale and collinearity of the model variables."))
                }
                return EffectIntervals(unstandardized: Interval(lower: value - half, upper: value + half),
                                       standardized: Interval(lower: beta - betaHalf, upper: beta + betaHalf))
            }
        case .bootstrap:
            guard !equations.isEmpty else { throw CSVAnalysisError.invalidColumn }
            // Bound retained draws rather than silently exhausting memory for a dense graph.
            guard effects.count <= 20_000_000 / options.iterations / 2 else {
                throw CSVAnalysisError.invalidStep(String(localized: "This model has too many effects for the requested bootstrap iterations. Reduce the iterations or simplify the model."))
            }
            var generator = PathBootstrapRandom(seed: options.seed)
            var samples = [[Double]](repeating: [], count: effects.count * 2)
            var successful = 0
            for _ in 0..<options.iterations {
                try Task.checkCancellation()
                // One row draw is shared by ALL equations, preserving mediation dependence.
                let draw = (0..<count).map { _ in generator.index(count: count) }
                var coefficients = [Double](repeating: 0, count: estimates.count)
                var betas = coefficients
                var valid = true
                for equation in equations {
                    let outcome = draw.map { equation.outcome[$0] }
                    let predictors = equation.predictors.map { predictor in draw.map { predictor[$0] } }
                    let design = [Double](repeating: 1, count: count) + predictors.flatMap { $0 }
                    guard let fit = LeastSquares.solve(design: design, observations: count,
                                                       terms: predictors.count + 1, outcome: outcome),
                          fit.coefficients.allSatisfy(\.isFinite) else {
                        valid = false
                        break
                    }
                    let mean = outcome.reduce(0, +) / Double(count)
                    guard let ySD = Statistics.standardDeviation(outcome, mean: mean), ySD > 0 else { valid = false; break }
                    for (index, edge) in equation.edges.enumerated() {
                        coefficients[edge] = fit.coefficients[index + 1]
                        let predictor = predictors[index]
                        let xMean = predictor.reduce(0, +) / Double(count)
                        guard let xSD = Statistics.standardDeviation(predictor, mean: xMean), xSD > 0 else { valid = false; break }
                        betas[edge] = coefficients[edge] * xSD / ySD
                    }
                    if !valid { break }
                }
                guard valid else { continue }
                let values = effects.map { $0.value(at: coefficients) } + effects.map { $0.value(at: betas) }
                guard values.allSatisfy(\.isFinite) else { continue }
                successful += 1
                for index in samples.indices { samples[index].append(values[index]) }
            }
            // No replacement attempts: exactly the requested number of draws is attempted.
            guard successful >= max(200, Int(ceil(Double(options.iterations) * 0.9))) else {
                throw CSVAnalysisError.notEnoughData(String(localized: "Only \(successful) of \(options.iterations) bootstrap draws could be fitted. At least 200 and \(0.95.formatted(.percent)) of the requested draws must succeed; check sample size and collinear predictors."))
            }
            notes.append(String(localized: "\(NumericalLocalizations.ninetyFivePercent) percentile bootstrap intervals for unstandardized B and standardized β indirect and total effects: \(successful) successful of \(options.iterations) attempted joint case-resampling draws; \(options.iterations - successful) singular, zero-variance or non-finite draws excluded. Seed: \(String(options.seed)). Standard deviations and β effects are recomputed within every draw. Percentile bounds use effect quantiles directly; bootstrap standard errors are not required or reported. Direct-path tests and diagram stars remain analytical OLS results."))
            let bounds = samples.map { values in
                let sorted = values.sorted()
                return Interval(lower: Statistics.quantile(sorted, 0.025)!, upper: Statistics.quantile(sorted, 0.975)!)
            }
            return effects.indices.map { EffectIntervals(unstandardized: bounds[$0], standardized: bounds[effects.count + $0]) }
        }
    }
}

/// MRG32k3a with all six state values initialized to the recorded seed.
/// This is also emitted as R's L'Ecuyer-CMRG state for identical row draws.
/// Reference: https://www.iro.umontreal.ca/~lecuyer/myftp/papers/streams00s.pdf
nonisolated struct PathBootstrapRandom {
    private var first: [Int64]
    private var second: [Int64]

    init(seed: Int) {
        first = [Int64](repeating: Int64(seed), count: 3)
        second = first
    }

    mutating func index(count: Int) -> Int {
        let m1: Int64 = 4_294_967_087, m2: Int64 = 4_294_944_443
        var p1 = (1_403_580 * first[1] - 810_728 * first[0]) % m1
        var p2 = (527_612 * second[2] - 1_370_589 * second[0]) % m2
        if p1 < 0 { p1 += m1 }
        if p2 < 0 { p2 += m2 }
        first = [first[1], first[2], p1]
        second = [second[1], second[2], p2]
        let combined = p1 > p2 ? p1 - p2 : p1 - p2 + m1
        return Int(Double(combined) / 4_294_967_088 * Double(count))
    }
}
