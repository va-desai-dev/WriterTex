import SwiftUI
import Charts

/// The notebook pane. Presentation only: it builds `AnalysisStep` values and
/// renders `AnalysisResult` values, and never computes a statistic itself.
struct NotebookView: View {
    @Bindable var model: NotebookModel
    /// Where the notebook is saved; its R script reads the datasets there.
    var notebookURL: URL?

    var body: some View {
        Group {
            if model.steps.isEmpty {
                ContentUnavailableView {
                    Label("No Analysis Steps", systemImage: "function")
                } description: {
                    Text("Add a step to summarize, tabulate or correlate one of this notebook’s datasets. Steps are saved in the notebook; results are recomputed.")
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.steps) { step in
                            NotebookStepCard(model: model, step: step)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .alert("Notebook", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: { Text(model.errorMessage ?? "") }
    }
}

/// The operations the composer can build, grouped the way a statistics package
/// groups them. Kept apart from `AnalysisOperation` because that one carries its
/// columns and this one is only a menu choice.
///
/// Each entry is one named test. Nothing here inspects the data and decides on
/// the user's behalf whether they meant a t-test, an ANOVA or a test of
/// independence — choosing that is the analysis.
enum AnalysisOperationKind: String, CaseIterable, Identifiable {
    case describe, frequency, crossTabulation
    case oneSampleT, independentT, pairedT, oneWayANOVA, twoWayANOVA
    case correlation
    case linearRegression, pathModel
    case chiSquareIndependence
    

    var id: String { self.rawValue }

    enum Family: String, CaseIterable, Identifiable {
        case describe = "Descriptives"
        case compareMeans = "Compare Means"
        case correlate = "Correlate"
        case regression = "Regression"
        case categorical = "Categorical"

        var id: String { self.rawValue }

        var displayName: String {
            switch self {
                case .describe: String(localized: "Descriptives", comment: "Analysis menu section.")
                case .compareMeans: String(localized: "Compare Means", comment: "Analysis menu section.")
                case .correlate: String(localized: "Correlate", comment: "Analysis menu section.")
                case .regression: String(localized: "Regression", comment: "Analysis menu section.")
                case .categorical: String(localized: "Categorical", comment: "Analysis menu section.")
            }
        }

        var systemImage: String {
            switch self {
                case .describe: "chart.bar.xaxis"
                case .compareMeans: "arrow.left.arrow.right"
                case .correlate: "chart.dots.scatter"
                case .regression: "chart.line.uptrend.xyaxis"
                case .categorical: "tablecells"
            }
        }

        /// The operations in this family, in menu order.
        var kinds: [AnalysisOperationKind] {
            AnalysisOperationKind.allCases.filter { $0.family == self }
        }
    }

    var family: Family {
        switch self {
            case .describe, .frequency, .crossTabulation: .describe
            case .oneSampleT, .independentT, .pairedT, .oneWayANOVA, .twoWayANOVA: .compareMeans
            case .correlation: .correlate
            case .linearRegression, .pathModel: .regression
            case .chiSquareIndependence: .categorical
        }
    }

    var title: String {
        switch self {
            case .describe: String(localized: "Descriptive Statistics…")
            case .frequency: String(localized: "Frequency Table…")
            case .crossTabulation: String(localized: "Cross-Tabulation…")
            case .oneSampleT: String(localized: "One-Sample T Test…")
            case .independentT: String(localized: "Independent-Samples T Test…")
            case .pairedT: String(localized: "Paired-Samples T Test…")
            case .oneWayANOVA: String(localized: "One-Way ANOVA…")
            case .twoWayANOVA: String(localized: "Two-Way ANOVA…")
            case .correlation: String(localized: "Correlation Matrix…")
            case .linearRegression: String(localized: "Linear Regression…")
            case .chiSquareIndependence: String(localized: "Chi-Square Test of Independence…")
            case .pathModel: String(localized: "Observed Path Model…")
        }
    }

    /// What the step reads, in the order it reads them. The composer shows
    /// these as its right-hand side, whatever their number or size.
    var roles: [StepRole] {
        switch self {
            case .describe: [.many(String(localized: "Variables"))]
            case .correlation: [.many(String(localized: "Variables"), atLeast: 2)]
            case .frequency, .oneSampleT: [.one(String(localized: "Variable"))]
            case .crossTabulation, .chiSquareIndependence: [.one(String(localized: "Rows")), .one(String(localized: "Columns"))]
            case .independentT: [.one(String(localized: "Outcome")), .one(String(localized: "Groups"))]
            case .pairedT: [.one(String(localized: "First")), .one(String(localized: "Second"))]
            case .oneWayANOVA: [.one(String(localized: "Outcome")), .one(String(localized: "Factor"))]
            case .twoWayANOVA: [.one(String(localized: "Outcome")), StepRole(label: String(localized: "Factors"), count: 2...2)]
            case .linearRegression: [.one(String(localized: "Outcome")), .many(String(localized: "Predictors"), codesLevels: true)]
            case .pathModel: [.many(String(localized: "Variables"), atLeast: 2)]
        }
    }

    var needsTestValue: Bool { self == .oneSampleT }
}

// MARK: - One step and its result

private struct NotebookStepCard: View {
    @Bindable var model: NotebookModel
    let step: AnalysisStep
    @State private var isCopied = false

    @State private var didDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(step.title).font(.headline)
                Spacer()
                if model.runningSteps.contains(step.id) {
                    ProgressView().controlSize(.small)
                } else if model.outputs[step.id] != nil {
                    Button("Run Again as New Step", systemImage: "arrow.trianglehead.counterclockwise") {
                        model.runAgainAsNewStep(step)
                    }
                    .buttonStyle(.glassButton)
                    .labelStyle(.iconOnly)
                    .help("A step runs once. This adds a copy at the end and runs it on the data as it is now.")
                } else {
                    Button("Run", systemImage: "play.fill") { Task { await model.run(step) } }
                        .buttonStyle(.glassButton)
                        .labelStyle(.iconOnly)
                }
                Button {
                    Task {
                        let success = await model.didCopy(of: step)
                        if success {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                                isCopied = true
                            }
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            withAnimation {
                                isCopied = false
                            }
                        }
                    }
                } label: {
                    Label("Copy Step's Results", systemImage: isCopied ? "checkmark" : "document.on.document")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassButton)
                .labelStyle(.iconOnly)
                .disabled(model.results[step.id] == nil || model.failures[step.id] != nil)
                .help("Copy this result to paste into a manuscript, a document or a spreadsheet")

                Button {
                    model.remove(step.id)
                } label: {
                    Label("Remove", systemImage: didDelete ? "trash.fill" : "trash")
                }
                .buttonStyle(.glassButton)
                .labelStyle(.iconOnly)
                .help(model.outputs[step.id] == nil ? String(localized: "Remove this step") : String(localized: "Remove this step and its output"))
            }
            if let output = model.outputs[step.id] {
                let result = output.result
                self.summary(output)
                ForEach(model.staleness(of: output), id: \.self) { reason in
                    Label(reason, systemImage: "clock.badge.exclamationmark")
                        .font(.callout)
                        .foregroundStyle(Color.orange)
                }
                ForEach(result.notes, id: \.self) { note in
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
                ForEach(result.tables) { table in
                    AnalysisTableView(table: table)
                }
                if let diagram = output.standardizedPathDiagram {
                    PathModelResultView(diagram: diagram)
                }
            } else if let failure = model.failures[step.id] {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.orange)
                    .font(.callout)
            } else {
                Text("Not run yet.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.foreground.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    /// What the numbers were computed from, so a result stays readable after the
    /// table underneath it has moved on.
    private func summary(_ output: AnalysisOutput) -> some View {
        let input = output.result.input
        return Text("\(input.datasetLabel) · \(input.scope.label) · \(input.rowCount) rows · \(output.step.missing.displayName) · data \(input.fingerprint) · ran \(input.capturedAt.formatted(date: .abbreviated, time: .standard))", comment: "Output summary: dataset · scope · row count · missing policy · data fingerprint · date and time the step ran.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// A result table. Long tables are cut off on screen and complete in the export,
/// because 500 rows of frequencies is a file, not a pane.
private struct AnalysisTableView: View {
    static let displayLimit = 200
    let table: AnalysisResultTable

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let caption = table.caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 3) {
                    GridRow {
                        ForEach(Array(table.columns.enumerated()), id: \.offset) { _, column in
                            Text(column).bold()
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(Array(table.rows.prefix(Self.displayLimit).enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(NotebookReport.text(cell))
                                    .monospacedDigit()
                                    .foregroundStyle(cell == .missing ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                            }
                        }
                    }
                }
                .font(.callout)
                .padding(.vertical, 4)
            }
            if let legend = NotebookReport.legend(for: table) {
                Text(legend).font(.caption).foregroundStyle(.secondary)
            }
            if table.rows.count > Self.displayLimit {
                Text("Showing \(Self.displayLimit) of \(table.rows.count) rows — export for the rest.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
