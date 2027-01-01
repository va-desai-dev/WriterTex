//
//  CSVColumnArrangementMenu.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

struct CSVColumnArrangementMenu: View {
    private let onChange: (CSVArrangement.Direction?, CSVArrangement.Filter) -> Void
    private let onTypeChange: (CSVArrangement.VariableFlag?) -> Void
    private let onRename: (String) -> Void

    @State private var columnName: String
    @State private var direction: CSVArrangement.Direction?
    @State private var filter: CSVArrangement.Filter
    @State private var variableType: CSVArrangement.VariableFlag?
    private let inferredType: CSVArrangement.VariableFlag?
    @FocusState private var nameFocused: Bool
    let canRename: Bool

    init(columnName: String,
         direction: CSVArrangement.Direction?,
         filter: CSVArrangement.Filter,
         variableType: CSVArrangement.VariableFlag? = nil,
         inferredType: CSVArrangement.VariableFlag? = nil,
         onTypeChange: @escaping (CSVArrangement.VariableFlag?) -> Void = { _ in },
         canRename: Bool,
         onRename: @escaping (String) -> Void = { _ in },
         onChange: @escaping (CSVArrangement.Direction?, CSVArrangement.Filter) -> Void) {
        self.onChange = onChange
        self.onTypeChange = onTypeChange
        self.onRename = onRename
        _columnName = State(initialValue: columnName)
        _direction = State(initialValue: direction)
        _filter = State(initialValue: filter)
        _variableType = State(initialValue: variableType)
        self.inferredType = inferredType
        self.canRename = canRename
    }

    private var hasRules: Bool { direction != nil || filter.isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !canRename {
                HStack {
                    Text(columnName)
                        .font(.headline)
                        .foregroundStyle(Color.foreground)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    TextField("Untitled Column", text: $columnName)
                        .textFieldStyle(.plain)
                        .font(.headline)
                        .lineLimit(1)
                        .foregroundStyle(Color.foreground)
                        .focused($nameFocused)
                        .onSubmit { onRename(columnName) }
                        .onChange(of: nameFocused) { if !nameFocused { onRename(columnName) } }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()

            Picker("Variable type", selection: $variableType) {
                Text(inferredType.map { String(localized: "Automatic (\($0.displayName))", comment: "%@ is the variable type read from the cells.") } ?? String(localized: "Automatic")).tag(nil as CSVArrangement.VariableFlag?)
                ForEach(CSVArrangement.VariableFlag.allCases) { type in
                    Text(type.displayName).tag(Optional(type))
                }
            }
            .help("Automatic reads the type from the cells. A type set here is saved with the notebook; the CSV itself is never converted.")

            Text("Sort")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Sort", selection: $direction) {
                Text("None").tag(nil as CSVArrangement.Direction?)
                Text("A→Z").tag(CSVArrangement.Direction.ascending)
                Text("Z→A").tag(CSVArrangement.Direction.descending)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider()

            Text("Filter")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Condition", selection: $filter.condition) {
                ForEach(CSVArrangement.Condition.allCases) { condition in
                    Text(condition.displayName).tag(condition)
                }
            }
            .labelsHidden()

            if filter.condition.needsValue {
                TextField("Value", text: $filter.value)
                    .textFieldStyle(.plain)
            }

            Divider()

            Button("Clear Column Rules") {
                direction = nil
                filter = CSVArrangement.Filter()
            }
            .disabled(!hasRules)
        }
        .focusEffectDisabled()
        .padding(12)
        .frame(width: 230)
        .tint(Color.accentColor)
        .onDisappear { onRename(columnName) }
        .onChange(of: variableType) { _, value in onTypeChange(value) }
        .onChange(of: direction) { _, newValue in onChange(newValue, filter) }
        .onChange(of: filter) { _, newValue in onChange(direction, newValue) }
    }
}
