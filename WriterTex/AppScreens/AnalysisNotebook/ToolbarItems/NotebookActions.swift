//
//  NotebookActions.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

/// Export the results, as a manuscript or a report, or the steps as a script.
/// Saving is the File menu's.
struct NotebookActions: View {
    let model: NotebookModel
    let notebookURL: URL?

    private var exporter: NotebookExporter { NotebookExporter(model: model, notebookURL: notebookURL) }

    var body: some View {
        // The shell hosts these controls in one stable export toolbar item.
        Menu {
            Button("Export to New Manuscript…") { exporter.exportManuscript() }
                .disabled(model.results.isEmpty)
            Button("Export as Markdown Report…") { exporter.exportReport() }
                .disabled(model.results.isEmpty)
            Divider()
            Button("Export R Script") { exporter.exportRScript() }
                .disabled(model.steps.isEmpty)
                .help("Save the steps as an R script that reads this notebook’s datasets")
        } label: {
            Label("Export Results", systemImage: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .help(model.results.isEmpty ? String(localized: "Run a step to have results to export") : String(localized: "Save these results as a manuscript or a Markdown report"))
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
