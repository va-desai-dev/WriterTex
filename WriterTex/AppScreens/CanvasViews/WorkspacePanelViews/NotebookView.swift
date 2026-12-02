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

/// The title, or a note that there's nothing to analyze yet.
struct NotebookTitle: View {
    let model: NotebookModel

    var body: some View {
        Text("Notebook").font(.headline)
        if model.availableDatasets.isEmpty {
            Text("No Data Loaded")
                .foregroundStyle(Color.diffRemoved)
                .help("Import CSV files in the sidebar to analyze them here.")
        }
    }
}



/// Every operation, grouped by family. Picking one hands its kind to whoever
/// presents the composer.
struct NotebookAddStepMenu: CustomizableToolbarContent {
    let model: NotebookModel
    let onMutate: (DataMutation) -> Void
    let onPick: (AnalysisOperationKind) -> Void
    @Binding var selection: String?
    @Binding var showsNotebook: Bool
    @Binding var isImporting: Bool
    @State private var showPopover = false
    /// One family's operations as their own menu, so each family can sit in
    /// its own toolbar item.
    ///
    @ViewBuilder
    private func familyMenu(_ family: AnalysisOperationKind.Family) -> some View {
        Menu {
            ForEach(family.kinds) { kind in
                Button(kind.title) { onPick(kind) }
            }
        } label: {
            Label(family.displayName, systemImage: family.systemImage)
        }
        .disabled(model.availableDatasets.isEmpty)
    }

    private var corrTests: [AnalysisOperationKind.Family] {
        [.regression, .correlate]
    }
    private var compMeans: [AnalysisOperationKind.Family] {
        [.compareMeans, .categorical]
    }

    @ViewBuilder
    private func combineMenu(_ families: [AnalysisOperationKind.Family], title: LocalizedStringKey, symbol: String) -> some View {
        Menu {
            ForEach(families, id: \.self) { family in
                ForEach(family.kinds) { kind in
                    Button(kind.title) { onPick(kind) }
                }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
        .disabled(model.availableDatasets.isEmpty)
    }

    enum AnalysisWorkspaceModes: String, CaseIterable, Identifiable, Hashable, Sendable {
        case analysis = "Analyses"
        case dataset = "Dataset"
        var icon: String {
            switch self {
                case .analysis: "graph.2d"
                case .dataset: "tablecells"
            }
        }
        var id: String { self.rawValue }
    }


    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "nav-content", placement: .navigation) {
            Toggle(isOn: $showsNotebook) {
                Label(showsNotebook ? String(localized: "Analyses") : String(localized: "Dataset"),
                      systemImage: showsNotebook ? "graph.2d" : "tablecells.fill.badge.ellipsis")
            }
            .toggleStyle(.button)
            .disabled(selection == nil)
            .help(showsNotebook ? String(localized: "Show the selected dataset") : String(localized: "Show the analysis steps"))
        }

        ToolbarItem(id: "missing-data-field", placement: .principal) {
            Button {
                showPopover.toggle()
            } label: {
                Label {
                    Text("Missing Fields")
                } icon: {
                    HStack(alignment: .center, spacing: 4) {
                        Image(systemName: "questionmark.circle.dashed")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 6))
                            .fontWeight(.black)
                    }
                }
            }
            .popover(isPresented: $showPopover) {
                VStack {
                    NotebookMissingCodesField(model: model)
                }
                .padding()
            }
            .presentationCompactAdaptation(.popover,)
        }
        ToolbarItem(id: "transform-item", placement: .principal) {
            Menu {
                ForEach(DataMutation.allCases) { mutation in
                    Button(mutation.displayName + "…") { onMutate(mutation) }
                }
            } label: {
                Label("Compute", systemImage: "function")
            }
            .disabled(model.availableDatasets.isEmpty)
        }
        ToolbarItem(id: "descriptive-analyses", placement: .principal) {
            familyMenu(.describe)
        }
        ToolbarItem(id: "categorical-analysis", placement: .principal) {
            combineMenu(compMeans, title: "Compare", symbol: "chart.pie")
        }
        ToolbarItem(id: "linear-analyses", placement: .principal) {
            combineMenu(corrTests, title: "Correlate", symbol: "chart.dots.scatter")
        }
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .principal)
        }
        ToolbarItem(id: "run-item") {
            Button { Task { await model.runAll() } } label: {
                Label("Run All", systemImage: "play.fill")
            }
            .disabled(!model.steps.contains { model.canRun($0) } || !model.runningSteps.isEmpty)
            .help(model.steps.isEmpty
                  ? String(localized: "Add a step to run")
                  : String(localized: "Run every step that hasn’t run yet"))
        }
        ToolbarItem(id: "import-item") {
            Button { isImporting = true } label: {
                Label("Import CSV", image: "table.fill.plus")
            }
            .help("Copy CSV files into this notebook")
        }
    }
}

/// Export the results, as a manuscript or a report, or the steps as a script.
/// Saving is the File menu's.
struct NotebookActions: View {
    let model: NotebookModel
    let notebookURL: URL?

    private var exporter: NotebookExporter { NotebookExporter(model: model, notebookURL: notebookURL) }

    var body: some View {
        // The shell hosts these controls in one stable export toolbar item.
        ControlGroup {
            Menu {
                Button("Export to New Manuscript…") { exporter.exportManuscript() }
                Button("Export as Markdown Report…") { exporter.exportReport() }
            } label: {
                Label("Export Results", systemImage: "square.and.arrow.up")
            }
            .disabled(model.results.isEmpty)
            .help(model.results.isEmpty ? String(localized: "Run a step to have results to export") : String(localized: "Save these results as a manuscript or a Markdown report"))
            Button {
                exporter.exportRScript()
            } label: {
                Label("Export R Script", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .disabled(model.steps.isEmpty)
            .help("Save the steps as an R script that reads this notebook’s datasets")
        }
    }
}

/// The notebook's exports, each behind a save panel. Shared by the toolbar and
/// the Analyze menu.
struct NotebookExporter {
    let model: NotebookModel
    let notebookURL: URL?

    /// Saves the results as a `.wrtx` and opens it in its own manuscript window.
    func exportManuscript() {
        let title = notebookURL.map { String(localized: "\($0.deletingPathExtension().lastPathComponent) Results") } ?? String(localized: "Analysis Results")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.writerTexManuscript]
        panel.nameFieldStringValue = "\(title).wrtx"
        panel.directoryURL = notebookURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            guard await model.writeManuscript(titled: title, to: url) else { return }
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { model.errorMessage = error.localizedDescription }
            }
        }
    }

    func exportReport() { export(model.report, as: "Results.md") }

    func exportRScript() {
        do { export(try model.rScript(notebookURL: notebookURL), as: "Analysis.R") }
        catch { model.errorMessage = error.localizedDescription }
    }

    private func export(_ text: String, as name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.directoryURL = notebookURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.write(text, to: url) }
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

/// Which cell text counts as missing. Commits on Return or when focus leaves.
struct NotebookMissingCodesField: View {
    @Bindable var model: NotebookModel
    @State private var missingCodesField = ""
    @FocusState private var isEditingCodes: Bool

    var body: some View {
        Text("Missing Data Codes")
            .foregroundStyle(.secondary)
        TextField("NA", text: $missingCodesField)
            .focusEffectDisabled()
            .textFieldStyle(.plain)
            .foregroundStyle(Color.foreground)
            .frame(maxWidth: 260)
            .focused($isEditingCodes)
            .onSubmit { self.commitCodes() }
        // Clicking away is how a field in a status bar is usually
        // left, so losing focus commits rather than discarding.
            .onChange(of: isEditingCodes) { _, editing in if !editing { self.commitCodes() } }
            .help("Cell text that counts as missing rather than unusable. Blanks always count. N/A is not included by default, because it usually marks a meaningful skip rather than absent data. Changing this re-runs the steps that have already run.")
            .onChange(of: model.missingCodes, initial: true) {
                missingCodesField = model.missingCodes.joined(separator: ", ")
            }
    }

    private func commitCodes() {
        model.setMissingCodes(missingCodesField
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
    }
}

// MARK: - Composing a step

/// The table a sheet works on, as the glass menu in its top bar.
struct NotebookDatasetMenu: View {
    let model: NotebookModel
    @Binding var dataset: String

    var body: some View {
        Menu {
            Picker("Table", selection: $dataset) {
                ForEach(model.availableDatasets, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(dataset.isEmpty ? String(localized: "Select Table", comment: "Dataset menu label before a table is chosen.") : dataset)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 6)
        }
        .menuStyle(.button)
        .buttonStyle(.glassTitleButton)
    }
}

/// A variable by its header, with its type's glyph.
struct NotebookVariableLabel: View {
    let model: NotebookModel
    let dataset: String
    let index: Int
    let header: String

    var body: some View {
        Label(header.isEmpty ? String(localized: "Column \(index + 1)") : header,
              systemImage: model.type(of: index, in: dataset)?.icon ?? "questionmark")
    }
}

/// A variable to pick: a checkmark and a light highlight once it is picked.
///
/// With a `dragPayload` the row can also be dragged out. It is then a tapped
/// view rather than a button, because a button takes the mouse-down and a drag
/// never starts.
struct NotebookVariableButton: View {
    let model: NotebookModel
    let dataset: String
    let index: Int
    let icon: String
    let header: String
    let isPicked: Bool
    var dragPayload: String? = nil
    let action: () -> Void

    var body: some View {
        if let dragPayload {
            self.row
                .onTapGesture(perform: action)
                .draggable(dragPayload)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction(.default, action)
        } else {
            Button(action: action) { self.row }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
        }
    }

    private var row: some View {
        HStack {
            NotebookVariableLabel(model: model, dataset: dataset, index: index, header: header)
            Spacer()
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .opacity(isPicked ? 1 : 0)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .contentShape(.rect)
        .background(isPicked ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct NotebookStepComposer: View {
    @Bindable var model: NotebookModel
    let kind: AnalysisOperationKind
    let onAdd: (AnalysisStep) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dataset = ""
    @State private var missing = MissingPolicy.pairwise
    @State private var method = CorrelationMethod.pearson
    @State private var adjustment = PValueAdjustment.holm
    @State private var variance = VarianceAssumption.welch
    @State private var testValue = "0"
    @State private var headers: [String] = []
    /// The variables each of the step's roles reads, in order.
    @State private var assignment: StepRoleAssignment
    /// Variables the user declared categorical in a role that codes levels,
    /// and the baseline each is coded against.
    @State private var categorical: Set<Int> = []
    @State private var baselines: [Int: String] = [:]
    @State private var levels: [Int: [String]] = [:]
    /// The role a drag is over, for its highlight.
    @State private var dropTarget: Int?
    @State private var loadedDataset: String?

    /// `assignment` opens the sheet with its roles already filled, as editing
    /// a step would; it must be built from `kind.roles`.
    init(model: NotebookModel, kind: AnalysisOperationKind, assignment: StepRoleAssignment? = nil,
         onAdd: @escaping (AnalysisStep) -> Void) {
        self.model = model
        self.kind = kind
        self.onAdd = onAdd
        self._assignment = State(initialValue: assignment ?? StepRoleAssignment(kind.roles))
    }

    var body: some View {
        HStack(alignment: .top) {
            self.columnSelection
            VStack(alignment: .leading, spacing: 10) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(assignment.roles.enumerated()), id: \.offset) { role, _ in
                            self.roleSection(role)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                Text(self.hint).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .focusEffectDisabled()
        .hardScrollEdge(for: .all)
        .safeAreaBarOrInset(edge: .bottom) {
            PaneBar(edge: .bottom, showsDivider: true) {
                Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                    .buttonStyle(.glassButton)
                Spacer()
                Button("Add Step", systemImage: "checkmark") { onAdd(self.makeStep()) }
                    .buttonStyle(.glassButton)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!self.isValid)
            }
        }
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(showsDivider: false) {
                Text(kind.title.replacingOccurrences(of: "…", with: "")).font(.title3).bold()
                Spacer()
                NotebookDatasetMenu(model: model, dataset: $dataset)
            } accessory: {
                PaneBar(showsDivider: true) {
                    self.options
                }
            }
        }
        .presentationSizing(.page)
        .padding()
        .presentationBackground(AppTheme.shared.windowBackground)
        .onAppear {
            if dataset.isEmpty, let first = model.availableDatasets.first { dataset = first }
        }
        .task(id: dataset) {
            headers = await model.headers(for: dataset)
            // The roles the sheet opened with belong to its first table; a
            // different table's columns start them over.
            if let loadedDataset, !loadedDataset.isEmpty, loadedDataset != dataset {
                assignment = StepRoleAssignment(kind.roles)
                categorical = []
                baselines = [:]
                levels = [:]
            }
            loadedDataset = dataset
        }
    }

    /// The step's settings, each only where it applies.
    @ViewBuilder private var options: some View {
        Picker("Missing", selection: $missing) {
            ForEach(MissingPolicy.allCases) { Text($0.displayName).tag($0) }
        }
        Spacer()
        if kind == .independentT {
            Picker("Variances", selection: $variance) {
                ForEach(VarianceAssumption.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Welch does not assume the groups share a variance and is the safer default. Levene's test is reported either way.")
        }
        if kind.needsTestValue {
            TextField("Test Value", text: $testValue, prompt: Text("0"))
                .focusEffectDisabled()
                .help("The value the mean is compared against, H₀: μ = this.")
        }
        if kind == .correlation {
            Picker("Method", selection: $method) {
                ForEach(CorrelationMethod.allCases) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            Picker("Adjust p", selection: $adjustment) {
                ForEach(PValueAdjustment.allCases) { Text($0.displayName).tag($0) }
            }
            .help("Every pair of variables is a separate test. Holm controls the family-wise error rate; Benjamini–Hochberg controls the false discovery rate.")
        }
    }

    // MARK: Roles

    /// A variable's position in a role that reads a list, in the order the
    /// step reads them.
    @ViewBuilder private func positionLabel(_ position: Int) -> some View {
        Text("\(position + 1)")
            .font(.caption)
            .monospacedDigit()
            .frame(minWidth: 12)
            .padding(4)
            .foregroundStyle(.foreground)
            .background {
                Circle()
                    .stroke(Color.accentColor)
                    .fill(Color.accentColor.opacity(0.32))
            }
    }

    /// One role: its name, how many it takes, and the variables in it. The
    /// highlighted role is filled by the next click in the variable list, and
    /// any role takes a variable dropped on it.
    @ViewBuilder private func roleSection(_ role: Int) -> some View {
        let spec = assignment.roles[role]
        let columns = assignment.columns[role]
        let isActive = assignment.active == role
        VStack(alignment: .leading, spacing: 4) {
            Button { assignment.active = role } label: {
                HStack {
                    Text(spec.label).bold().foregroundStyle(Color.foreground)
                    Spacer()
                    Text(self.capacity(spec)).font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isActive ? .isSelected : [])

            if columns.isEmpty {
                Text(spec.takesSeveral ? String(localized: "Click or drag variables here…") : String(localized: "Click or drag a variable here…"))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
            ForEach(Array(columns.enumerated()), id: \.element) { position, column in
                self.roleRow(column, at: position, in: role)
            }
        }
        .padding(8)
        .contentShape(.rect)
        .onTapGesture { assignment.active = role }
        .background(isActive || dropTarget == role ? Color.accentColor.opacity(0.15) : Color.foreground.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 8))
        .dropDestination(for: String.self) { items, _ in
            self.drop(items, in: role, at: nil)
        } isTargeted: { dropTarget = $0 ? role : (dropTarget == role ? nil : dropTarget) }
    }

    /// One variable in a role. It can be dragged to another position or role,
    /// moved from its menu, or taken out.
    @ViewBuilder private func roleRow(_ column: Int, at position: Int, in role: Int) -> some View {
        let spec = assignment.roles[role]
        let count = assignment.columns[role].count
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if spec.takesSeveral { self.positionLabel(position) }
                if headers.indices.contains(column) {
                    NotebookVariableLabel(model: model, dataset: dataset, index: column, header: headers[column])
                        .foregroundStyle(Color.foreground)
                }
                Spacer()
                if spec.codesLevels {
                    Toggle("Categorical", isOn: Binding(
                        get: { categorical.contains(column) },
                        set: { isOn in
                            if isOn { categorical.insert(column) } else { categorical.remove(column) }
                            if isOn, levels[column] == nil { self.loadLevels(column) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .help("Enter this column as a set of indicators rather than as a number.")
                }
                Button("Remove", systemImage: "minus.circle") { assignment.remove(column) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Take this variable out of \(spec.label)")
            }
            if spec.codesLevels, categorical.contains(column) {
                self.baselinePicker(column)
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .draggable(Self.payload(column))
        .dropDestination(for: String.self) { items, _ in
            return self.drop(items, in: role, at: position)
        }
        .contextMenu {
            if spec.takesSeveral {
                Button("Move Up") { assignment.move(in: role, fromOffsets: [position], toOffset: position - 1) }
                    .disabled(position == 0)
                Button("Move Down") { assignment.move(in: role, fromOffsets: [position], toOffset: position + 2) }
                    .disabled(position == count - 1)
            }
            ForEach(Array(assignment.roles.enumerated()), id: \.offset) { other, otherSpec in
                if other != role {
                    Button("Move to \(otherSpec.label)") { assignment.place(column, in: other) }
                }
            }
            Divider()
            Button("Remove") { assignment.remove(column) }
        }
    }

    @ViewBuilder private func baselinePicker(_ column: Int) -> some View {
        HStack(spacing: 6) {
            Text("Baseline").font(.caption).foregroundStyle(.secondary)
            Picker("Baseline", selection: Binding(
                get: { baselines[column] ?? levels[column]?.first ?? "" },
                set: { baselines[column] = $0 }
            )) {
                ForEach(levels[column] ?? [], id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .disabled((levels[column] ?? []).isEmpty)
            .help("Every coefficient for this variable is its difference from this level.")
        }
        .padding(.leading, 28)
    }

    private func capacity(_ role: StepRole) -> String {
        switch (role.count.lowerBound, role.isOpen) {
            case (_, false) where role.count.lowerBound == role.count.upperBound:
                role.count.lowerBound == 1 ? String(localized: "One variable") : String(localized: "\(role.count.lowerBound) variables")
            case (let fewest, true): fewest <= 1 ? String(localized: "Any number") : String(localized: "At least \(fewest)")
            case (let fewest, false): String(localized: "\(fewest)–\(role.count.upperBound) variables")
        }
    }

    /// A column as a drag carries it. The prefix keeps text dragged in from
    /// elsewhere from being read as a column.
    private static let payloadPrefix = "writertex.column:"
    private static func payload(_ column: Int) -> String { payloadPrefix + String(column) }

    /// The table's columns a drag carries, ignoring anything else dropped.
    private func columns(in items: [String]) -> [Int] {
        items.compactMap { item -> Int? in
            guard item.hasPrefix(Self.payloadPrefix) else { return nil }
            return Int(item.dropFirst(Self.payloadPrefix.count)).flatMap { headers.indices.contains($0) ? $0 : nil }
        }
    }

    private func drop(_ items: [String], in role: Int, at position: Int?) -> Bool {
        let dropped = self.columns(in: items)
        guard !dropped.isEmpty else { return false }
        for (offset, column) in dropped.enumerated() {
            assignment.place(column, in: role, at: position.map { $0 + offset })
        }
        dropTarget = nil
        return true
    }

    private var hint: String {
        let active = assignment.active
        if assignment.roles.indices.contains(active), !assignment.isFull(active) {
            return String(localized: "Click a variable to add it to \(assignment.roles[active].label), or drag it to any role.")
        }
        if kind.roles.contains(where: \.codesLevels) {
            return String(localized: "Mark a predictor categorical to compare its levels to a baseline. Drag to reorder.")
        }
        return String(localized: "Drag a variable to reorder it, move it to another role, or back to the list to take it out.")
    }

    /// The table's variables. A click adds one to the highlighted role or takes
    /// it out of the role it is in; a drag puts it in any role.
    @ViewBuilder private var columnSelection: some View {
        if headers.isEmpty {
            ContentUnavailableView("No Variables", systemImage: "tablecells",
                                   description: Text("This table has no columns to analyze."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { index, header in
                        let role = assignment.role(of: index)
                        NotebookVariableButton(model: model, dataset: dataset, index: index, icon: "checkmark", header: header,
                                               isPicked: role != nil, dragPayload: Self.payload(index)) { assignment.pick(index) }
                            .help(role.map { String(localized: "In \(assignment.roles[$0].label). Click to take it out.") }
                                  ?? String(localized: "Click to add to \(self.activeLabel), or drag to any role"))
                    }
                }
                .imageScale(.large)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
            }
            .scrollContentBackground(.hidden)
            // A variable dragged back out of a role leaves it.
            .dropDestination(for: String.self) { items, _ in
                let columns = self.columns(in: items)
                columns.forEach { assignment.remove($0) }
                return !columns.isEmpty
            }
        }
    }

    private var activeLabel: String {
        assignment.roles.indices.contains(assignment.active) ? assignment.roles[assignment.active].label : String(localized: "the step")
    }

    private func loadLevels(_ index: Int) {
        Task {
            let found = await model.levels(for: dataset, column: index)
            levels[index] = found
            if baselines[index] == nil { baselines[index] = found.first }
        }
    }

    private func reference(_ index: Int) -> ColumnReference {
        ColumnReference(index: index, name: headers.indices.contains(index) ? headers[index] : "")
    }

    private var isValid: Bool {
        guard !headers.isEmpty, assignment.isComplete else { return false }
        if kind.needsTestValue, Double(testValue.trimmingCharacters(in: .whitespaces)) == nil { return false }
        let coded = zip(assignment.roles, assignment.columns).filter(\.0.codesLevels).flatMap(\.1)
        return coded.filter { categorical.contains($0) }.allSatisfy { !(levels[$0] ?? []).isEmpty }
    }

    private func makeStep() -> AnalysisStep {
        let read = assignment.columns.map { $0.map(self.reference) }
        func one(_ role: Int) -> ColumnReference { read[role].first ?? self.reference(0) }
        let operation: AnalysisOperation = switch kind {
            case .describe: .describe(columns: read[0])
            case .correlation: .correlation(columns: read[0], method: method)
            case .frequency: .frequency(column: one(0))
            case .crossTabulation: .crossTabulation(rows: one(0), columns: one(1))
            case .chiSquareIndependence: .chiSquareIndependence(rows: one(0), columns: one(1))
            case .oneSampleT:
                    .oneSampleT(column: one(0), testValue: Double(testValue.trimmingCharacters(in: .whitespaces)) ?? 0)
            case .independentT: .independentT(outcome: one(0), group: one(1), variance: variance)
            case .pairedT: .pairedT(first: one(0), second: one(1))
            case .oneWayANOVA: .oneWayANOVA(outcome: one(0), factor: one(1))
            case .twoWayANOVA: .factorialANOVA(outcome: one(0), factors: read[1])
            case .linearRegression:
                    .linearRegression(outcome: one(0), predictors: assignment.columns[1].map { index in
                        RegressionPredictor(
                            column: self.reference(index),
                            isCategorical: categorical.contains(index),
                            referenceLevel: categorical.contains(index) ? baselines[index] : nil)
                    })
            case .pathModel: .pathModel(ObservedPathModel(paths: []))
        }
        return AnalysisStep(dataset: dataset, scope: .allRows,
                            missing: missing, adjustment: adjustment, operation: operation)
    }
}
