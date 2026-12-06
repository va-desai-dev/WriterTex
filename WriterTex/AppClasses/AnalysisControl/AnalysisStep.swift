import Foundation

/// A notebook step as data rather than code.
///
/// The analysis layer rests on this one decision: a step *describes* a
/// calculation instead of performing one. The same value serializes into the
/// notebook file, replays against a later version of a table, and — once a
/// Python/R extension exists — can be emitted as a script instead of being
/// handed to `AnalysisKernel`. Views build and edit these; nothing else.
nonisolated struct AnalysisStep: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    /// File name of the table to read, inside the notebook's datasets. Empty
    /// means none has been chosen yet.
    var dataset = ""
    var scope = CSVAnalysisSnapshot.Scope.allRows
    var missing = MissingPolicy.pairwise
    /// Applies to steps that produce a family of tests at once, such as a
    /// correlation matrix. A single planned comparison is unaffected.
    var adjustment = PValueAdjustment.holm
    var operation: AnalysisOperation

    /// What the step reads, in the order the kernel reports drift.
    var columns: [ColumnReference] {
        switch self.operation {
        case .describe(let columns): columns
        case .frequency(let column): [column]
        case .crossTabulation(let rows, let columns): [rows, columns]
        case .chiSquareIndependence(let rows, let columns): [rows, columns]
        case .correlation(let columns, _): columns
        case .oneSampleT(let column, _): [column]
        case .independentT(let outcome, let group, _): [outcome, group]
        case .pairedT(let first, let second): [first, second]
        case .oneWayANOVA(let outcome, let factor): [outcome, factor]
        case .factorialANOVA(let outcome, let factors): [outcome] + factors
        case .linearRegression(let outcome, let predictors): [outcome] + predictors.map(\.column)
        case .pathModel(let model): model.columns
        }
    }

    /// The same step with each column it reads passed through `transform`, for
    /// following a column that moved or was renamed in the table.
    func mappingColumns(_ transform: (ColumnReference) -> ColumnReference) -> AnalysisStep {
        var step = self
        step.operation = switch self.operation {
        case .describe(let columns): .describe(columns: columns.map(transform))
        case .frequency(let column): .frequency(column: transform(column))
        case .crossTabulation(let rows, let columns): .crossTabulation(rows: transform(rows), columns: transform(columns))
        case .chiSquareIndependence(let rows, let columns): .chiSquareIndependence(rows: transform(rows), columns: transform(columns))
        case .correlation(let columns, let method): .correlation(columns: columns.map(transform), method: method)
        case .oneSampleT(let column, let value): .oneSampleT(column: transform(column), testValue: value)
        case .independentT(let outcome, let group, let variance): .independentT(outcome: transform(outcome), group: transform(group), variance: variance)
        case .pairedT(let first, let second): .pairedT(first: transform(first), second: transform(second))
        case .oneWayANOVA(let outcome, let factor): .oneWayANOVA(outcome: transform(outcome), factor: transform(factor))
        case .factorialANOVA(let outcome, let factors): .factorialANOVA(outcome: transform(outcome), factors: factors.map(transform))
        case .linearRegression(let outcome, let predictors):
            .linearRegression(outcome: transform(outcome), predictors: predictors.map { predictor in
                var predictor = predictor
                predictor.column = transform(predictor.column)
                return predictor
            })
        case .pathModel(let model):
            .pathModel(model.mappingColumns(transform))
        }
        return step
    }

    var title: String {
        let names = self.columns.map(\.label).joined(separator: ", ")
        return switch self.operation {
        case .describe: String(localized: "Descriptives — \(names)", comment: "Step title; %@ lists the columns.")
        case .frequency: String(localized: "Frequencies — \(names)", comment: "Step title; %@ lists the columns.")
        case .crossTabulation: String(localized: "Cross-Tabulation — \(names)", comment: "Step title; %@ lists the columns.")
        case .chiSquareIndependence(let rows, let columns):
            String(localized: "Chi-Square — \(rows.label) × \(columns.label)", comment: "Step title; %1$@ is the row variable, %2$@ the column variable.")
        case .correlation(_, let method):
            String(localized: "\(method.displayName) Correlation — \(names)", comment: "Step title; %1$@ is the correlation method, %2$@ lists the columns.")
        case .oneSampleT(let column, let value):
            String(localized: "One-Sample t — \(column.label) vs \(value.formatted())", comment: "Step title; %1$@ is the column, %2$@ the test value.")
        case .independentT(let outcome, let group, _):
            String(localized: "Independent Sample t — \(outcome.label) by \(group.label)", comment: "Step title; %1$@ is the outcome, %2$@ the grouping variable.")
        case .pairedT(let first, let second):
            String(localized: "Paired t — \(first.label) vs \(second.label)", comment: "Step title; %1$@ and %2$@ are the paired columns.")
        case .oneWayANOVA(let outcome, let factor):
            String(localized: "One-Way ANOVA — \(outcome.label) by \(factor.label)", comment: "Step title; %1$@ is the outcome, %2$@ the factor.")
        case .factorialANOVA(let outcome, let factors) where factors.count == 2:
            String(localized: "Two-Way ANOVA — \(outcome.label) by \(factors.map(\.label).joined(separator: " × "))", comment: "Step title; %1$@ is the outcome, %2$@ the factors.")
        case .factorialANOVA(let outcome, let factors):
            String(localized: "Factorial ANOVA — \(outcome.label) by \(factors.map(\.label).joined(separator: " × "))", comment: "Step title; %1$@ is the outcome, %2$@ the factors.")
        case .linearRegression(let outcome, let predictors):
            String(localized: "Linear Regression — \(outcome.label) on \(predictors.map(\.column.label).joined(separator: " + "))", comment: "Step title; %1$@ is the outcome, %2$@ the predictors.")
        case .pathModel: String(localized: "Path Model — \(names)")
        }
    }
}

/// A column addressed by position, because CSV headers can be blank or repeated.
///
/// The header text is carried alongside so a notebook written against one
/// version of a file can tell the difference between "column 3" and "Age". A
/// replay whose header no longer matches reports the drift rather than quietly
/// computing a different variable.
nonisolated struct ColumnReference: Hashable, Codable, Sendable {
    var index: Int
    var name: String

    var label: String { self.name.isEmpty ? String(localized: "Column \(self.index + 1)", comment: "An unnamed column, by position.") : self.name }
}

/// Each case is one analysis the user picked, never a family the kernel chooses
/// between. A cross-tabulation describes; a chi-square tests. Which of a t-test,
/// an ANOVA or a test of independence a question calls for is the analyst's
/// decision, and the level count of a grouping variable is not a proxy for it.
nonisolated enum AnalysisOperation: Hashable, Codable, Sendable {
    case describe(columns: [ColumnReference])
    case frequency(column: ColumnReference)
    case crossTabulation(rows: ColumnReference, columns: ColumnReference)
    case chiSquareIndependence(rows: ColumnReference, columns: ColumnReference)
    case correlation(columns: [ColumnReference], method: CorrelationMethod)
    case oneSampleT(column: ColumnReference, testValue: Double)
    case independentT(outcome: ColumnReference, group: ColumnReference, variance: VarianceAssumption)
    case pairedT(first: ColumnReference, second: ColumnReference)
    case oneWayANOVA(outcome: ColumnReference, factor: ColumnReference)
    /// Every factor crossed with every other, main effects and interactions,
    /// each tested with Type III sums of squares. Two factors is a two-way ANOVA.
    case factorialANOVA(outcome: ColumnReference, factors: [ColumnReference])
    case linearRegression(outcome: ColumnReference, predictors: [RegressionPredictor])
    case pathModel(ObservedPathModel)
}

/// Whether a two-group comparison assumes the groups share a variance.
///
/// Welch is the default because it does not, and it costs almost nothing when
/// they do. The pooled test is kept because it is what a classical write-up
/// reports, and because it is the one that equals a linear model on a two-level
/// factor — which matters when regression lands.
/// A term on the right-hand side of a regression.
///
/// Whether a column enters as a number or as a set of indicators is the user's
/// declaration, not something inferred from its contents. A department coded
/// 1, 2, 3 is numeric to a parser and categorical to an analyst, and reading
/// those codes as a scale is a silent, plausible-looking mistake.
nonisolated struct RegressionPredictor: Hashable, Codable, Sendable {
    var column: ColumnReference
    var isCategorical = false
    /// The level held out as the baseline, against which the others are
    /// compared. Nil takes the first in sort order, and the result always names
    /// whichever it was, because every coefficient is read relative to it.
    var referenceLevel: String?
}

nonisolated enum VarianceAssumption: String, CaseIterable, Identifiable, Codable, Sendable {
    case welch = "Welch"
    case pooled = "Pooled"

    var id: String { self.rawValue }

    /// The raw value is stored in notebooks; this is what the user reads.
    var displayName: String {
        switch self {
        case .welch: String(localized: "Welch", comment: "Variance assumption: Welch's unequal-variance t test.")
        case .pooled: String(localized: "Pooled", comment: "Variance assumption: pooled (equal) variances.")
        }
    }
}

/// Notebooks written before significance testing have no `adjustment` key, and
/// a notebook is a file someone may already have committed. Decoding fills in
/// the current default for anything absent rather than refusing to open.
nonisolated extension AnalysisStep {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try values.decode(UUID.self, forKey: .id)
        self.dataset = try values.decodeIfPresent(String.self, forKey: .dataset) ?? ""
        self.scope = try values.decodeIfPresent(CSVAnalysisSnapshot.Scope.self, forKey: .scope) ?? .allRows
        self.missing = try values.decodeIfPresent(MissingPolicy.self, forKey: .missing) ?? .pairwise
        self.adjustment = try values.decodeIfPresent(PValueAdjustment.self, forKey: .adjustment) ?? .holm
        self.operation = try values.decode(AnalysisOperation.self, forKey: .operation)
    }
}

/// What to do about testing many hypotheses at once. A ten-variable correlation
/// matrix is forty-five simultaneous tests, and reporting those raw is how a
/// chance result gets written up as a finding.
nonisolated enum PValueAdjustment: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "None"
    case holm = "Holm"
    case benjaminiHochberg = "Benjamini–Hochberg"

    var id: String { self.rawValue }

    /// The raw value is stored in notebooks; this is what the user reads.
    var displayName: String {
        switch self {
        case .none: String(localized: "None", comment: "No p-value adjustment.")
        case .holm: String(localized: "Holm", comment: "Holm p-value adjustment.")
        case .benjaminiHochberg: String(localized: "Benjamini–Hochberg", comment: "Benjamini–Hochberg p-value adjustment.")
        }
    }

    /// Holm controls the family-wise error rate and is uniformly more powerful
    /// than Bonferroni; Benjamini–Hochberg controls the false discovery rate
    /// instead, which is the looser and more usual choice when the matrix is
    /// exploratory. Both are monotone in the raw p-values, so the running
    /// max/min below is what keeps the adjusted values in the same order.
    func adjusted(_ values: [Double]) -> [Double] {
        let count = values.count
        guard self != .none, count > 1 else { return values }
        let ascending = values.indices.sorted { values[$0] < values[$1] }
        var result = [Double](repeating: .nan, count: count)
        switch self {
        case .none:
            return values
        case .holm:
            var running = 0.0
            for (rank, index) in ascending.enumerated() {
                running = max(running, Double(count - rank) * values[index])
                result[index] = min(1, running)
            }
        case .benjaminiHochberg:
            var running = 1.0
            for (rank, index) in ascending.enumerated().reversed() {
                running = min(running, Double(count) / Double(rank + 1) * values[index])
                result[index] = min(1, running)
            }
        }
        return result
    }
}

nonisolated enum CorrelationMethod: String, CaseIterable, Identifiable, Codable, Sendable {
    case pearson = "Pearson Product Moment"
    case spearman = "Spearman Rank Order"

    var id: String { self.rawValue }

    /// The raw value is stored in notebooks; this is what the user reads.
    var displayName: String {
        switch self {
        case .pearson: String(localized: "Pearson Product Moment", comment: "Correlation method.")
        case .spearman: String(localized: "Spearman Rank Order", comment: "Correlation method.")
        }
    }
}

/// How a step treats rows it cannot use. There is no default that is right for
/// every analysis, so it is recorded on the step and printed with the result.
nonisolated enum MissingPolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Each statistic uses the rows complete for the columns that statistic needs.
    case pairwise = "Pairwise"
    /// One row set for the whole step: rows complete across every column it reads.
    case listwise = "Listwise"
    /// Any missing or unusable value stops the step instead of dropping a row.
    case fail = "Fail on Missing"

    var id: String { self.rawValue }

    /// The raw value is stored in notebooks; this is what the user reads.
    var displayName: String {
        switch self {
        case .pairwise: String(localized: "Pairwise", comment: "Missing-value policy.")
        case .listwise: String(localized: "Listwise", comment: "Missing-value policy.")
        case .fail: String(localized: "Fail on Missing", comment: "Missing-value policy: stop the step instead of dropping rows.")
        }
    }
}

// MARK: - Results

/// A finished calculation, bound to the exact input it was computed from.
/// Saved inside its step's `AnalysisOutput`.
nonisolated struct AnalysisResult: Hashable, Codable, Sendable {
    let stepID: UUID
    let title: String
    let tables: [AnalysisResultTable]
    /// What the kernel decided that the numbers alone don't show — dropped rows,
    /// header drift, a statistic that needed more data than the column had.
    let notes: [String]
    let input: AnalysisInputSummary
    /// Vector geometry and fitted labels, frozen with this run. Older outputs omit it.
    var pathDiagram: PathDiagramSnapshot? = nil
}

nonisolated struct AnalysisResultTable: Identifiable, Hashable, Codable, Sendable {
    /// For `ForEach` only: never saved, and not part of the table's value.
    let id = UUID()
    var caption: String?
    var columns: [String]
    var rows: [[AnalysisCell]]

    private enum CodingKeys: String, CodingKey { case caption, columns, rows }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.caption == rhs.caption && lhs.columns == rhs.columns && lhs.rows == rhs.rows
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(self.caption)
        hasher.combine(self.columns)
        hasher.combine(self.rows)
    }
}

/// Cells carry their kind, not their formatting: a count and a coefficient print
/// differently, and that decision belongs to the view.
nonisolated enum AnalysisCell: Hashable, Codable, Sendable {
    case text(String)
    case count(Int)
    case number(Double)
    /// A p-value, which is printed to APA convention rather than as a plain
    /// number: three decimals with no leading zero, and `< .001` below that,
    /// because the exact value of a very small p is not what is being reported.
    /// It carries significance stars unless another column in the same row is
    /// the p to judge by — a raw p printed beside its adjusted value.
    case probability(Double, starred: Bool = true)
    /// A statistic marked with the stars of the p that tests it, for a matrix
    /// that has no room for a p column of its own.
    case estimate(Double, p: Double)
    case missing

    var isStarred: Bool {
        switch self {
        case .probability(let p, let starred): starred && NotebookReport.stars(p) != ""
        case .estimate(_, let p): NotebookReport.stars(p) != ""
        default: false
        }
    }
}

/// Identifies the table a result was computed from, so a stale result can be
/// labelled instead of silently redrawn beside data it never saw.
nonisolated struct AnalysisInputSummary: Hashable, Codable, Sendable {
    let dataset: String
    let scope: CSVAnalysisSnapshot.Scope
    let rowCount: Int
    let columnCount: Int
    /// Content hash of the exact table the kernel read.
    let fingerprint: String
    let capturedAt: Date

    var datasetLabel: String { self.dataset.isEmpty ? String(localized: "Open Table") : self.dataset }
}

// MARK: - Output

/// One step's run, kept as it ran: the step, the result, and what it was
/// computed under. A step runs once; analysing changed data is a new step,
/// so the notebook reads as a record of what was run, in order.
///
/// Nothing here follows the dataset afterwards. Comparing `result.input.fingerprint`,
/// `missingCodes` and `kernelVersion` with the notebook as it stands says
/// whether the output still describes it.
nonisolated struct AnalysisOutput: Hashable, Codable, Sendable {
    /// The step as it ran. The notebook's own copy can move on, as when a
    /// column it reads is moved.
    let step: AnalysisStep
    let result: AnalysisResult
    let missingCodes: [String]
    let kernelVersion: Int

    var stepID: UUID { self.step.id }
}

/// The outputs of a `.wrstatx` notebook, stored as its `output.json`.
nonisolated struct AnalysisOutputFile: Codable, Hashable, Sendable {
    static let byteLimit = 16 * 1_024 * 1_024

    var version = 1
    var outputs: [AnalysisOutput] = []

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= Self.byteLimit else {
            throw CSVAnalysisError.unsupportedNotebook(String(localized: "The notebook’s outputs must be a file smaller than \(Self.byteLimit >> 20) MB."))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let file = try decoder.decode(Self.self, from: data)
        guard file.version == 1 else {
            throw CSVAnalysisError.unsupportedNotebook(String(localized: "Unsupported output format version \(file.version)."))
        }
        return file
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try encoder.encode(self)
    }
}

// MARK: - Document

/// The steps and missing-value vocabulary of a `.wrstatx` notebook, stored as
/// its `notebook.json`. Steps name their tables by file name inside the
/// package's datasets folder, so the notebook travels as one file.
nonisolated struct AnalysisNotebookFile: Codable, Hashable, Sendable {
    static let byteLimit = 1_024 * 1_024
    static let stepLimit = 500

    var version = 1
    /// Cell text that counts as missing rather than unusable. CSV has no missing
    /// marker of its own, so the vocabulary is declared rather than guessed.
    ///
    /// `NA` is the default because it is the standard marker for an absent
    /// value, and blanks always count without being listed. `N/A` is
    /// deliberately *not* included: in survey and institutional research it
    /// usually marks a question meaningfully skipped — a qualitative fact about
    /// the respondent — rather than data that went missing. Folding it in by
    /// default would quietly inflate the missing count and shrink the n.
    var missingCodes: [String] = ["NA"]
    var steps: [AnalysisStep] = []
    /// Variable types by dataset file name, then column position. CSV carries
    /// no types, so these are hints kept beside it; the cells are never converted.
    var columnTypes: [String: [Int: CSVArrangement.VariableFlag]] = [:]
    /// Who made and saved the notebook. Absent in older notebooks.
    var provenance: DocumentProvenance? = nil


    func validate() throws {
        guard self.version == 1 else {
            throw CSVAnalysisError.unsupportedNotebook(String(localized: "Unsupported format version \(self.version)."))
        }
        guard self.steps.count <= Self.stepLimit else {
            throw CSVAnalysisError.unsupportedNotebook(String(localized: "Output Notebook holds at most \(Self.stepLimit) steps."))
        }
        for step in self.steps {
            guard step.columns.allSatisfy({ $0.index >= 0 }) else {
                throw CSVAnalysisError.unsupportedNotebook(String(localized: "Cannot refer to a negative column position."))
            }
            guard !step.dataset.contains("/"), step.dataset != "..", step.dataset != "." else {
                throw CSVAnalysisError.unsupportedNotebook(String(localized: "Table not found in the current workspace."))
            }
        }
        guard self.columnTypes.values.allSatisfy({ $0.keys.allSatisfy { $0 >= 0 } }) else {
            throw CSVAnalysisError.unsupportedNotebook(String(localized: "Variable type cannot refer to a negative column position."))
        }
    }
}

nonisolated extension AnalysisNotebookFile {
    /// In an extension so the memberwise initializer survives. Notebooks saved
    /// before variable types existed have no `columnTypes` key, and those
    /// saved before provenance no `provenance`.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try values.decode(Int.self, forKey: .version)
        self.missingCodes = try values.decode([String].self, forKey: .missingCodes)
        self.steps = try values.decode([AnalysisStep].self, forKey: .steps)
        self.columnTypes = try values.decodeIfPresent([String: [Int: CSVArrangement.VariableFlag]].self, forKey: .columnTypes) ?? [:]
        self.provenance = try values.decodeIfPresent(DocumentProvenance.self, forKey: .provenance)
    }
}
