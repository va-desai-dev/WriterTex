//
//  NotebookStepComposer.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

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
private struct NotebookVariableLabel: View {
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
        .presentationBackground(AppTheme.shared.card)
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
