//
//  NotebookMissingCodesField.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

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
