import SwiftUI
import UniformTypeIdentifiers
import Combine

/// The contents of a `.wrstatx` package:
///
///     Name.wrstatx/
///       notebook.json      steps and missing-value codes
///       output.json        what each step produced when it ran
///       Datasets/
///         survey.csv       each table the steps read, copied in
///
/// Datasets are copies, so the notebook opens the same anywhere it is sent.
nonisolated struct NotebookPackage: Hashable, Sendable {
    static let notebookName = "notebook.json"
    static let outputName = "output.json"
    static let datasetsName = "Datasets"
    static let datasetLimit = 64
    static let datasetByteLimit = 32 * 1_024 * 1_024

    var notebook = AnalysisNotebookFile()
    /// In run order. Absent from notebooks saved before outputs were kept.
    var outputs: [AnalysisOutput] = []
    /// CSV bytes by file name.
    var datasets: [String: Data] = [:]

    var datasetNames: [String] {
        datasets.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    init() {}

    init(_ package: FileWrapper) throws {
        guard package.isDirectory, let children = package.fileWrappers else { throw CocoaError(.fileReadCorruptFile) }
        if let file = children[Self.notebookName] {
            guard let data = file.regularFileContents, data.count <= AnalysisNotebookFile.byteLimit else {
                throw CSVAnalysisError.unsupportedNotebook(String(localized: "The notebook’s steps must be a file smaller than 1 MB."))
            }
            notebook = try JSONDecoder().decode(AnalysisNotebookFile.self, from: data)
            try notebook.validate()
        }
        if let file = children[Self.outputName] {
            guard let data = file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
            outputs = try AnalysisOutputFile.decode(data).outputs
        }
        for (name, file) in children[Self.datasetsName]?.fileWrappers ?? [:] where Self.isDatasetName(name) {
            guard let data = file.regularFileContents else { continue }
            guard data.count <= Self.datasetByteLimit else {
                throw CSVAnalysisError.unsupportedNotebook(String(localized: "“\(name)” is larger than the \(Self.datasetByteLimit >> 20) MB dataset limit."))
            }
            datasets[name] = data
        }
    }

    /// `existing` is the package as last written; datasets it already holds
    /// unchanged are reused rather than written again. Anything else at its top
    /// level is carried over untouched, so parts a later version adds survive
    /// being opened and saved by this one.
    func fileWrapper(reusing existing: FileWrapper?) throws -> FileWrapper {
        try notebook.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let notebookFile = FileWrapper(regularFileWithContents: try encoder.encode(notebook))
        notebookFile.preferredFilename = Self.notebookName

        let previous = existing?.fileWrappers?[Self.datasetsName]?.fileWrappers ?? [:]
        var files: [String: FileWrapper] = [:]
        for (name, data) in datasets {
            if let kept = previous[name], kept.isRegularFile, kept.regularFileContents == data {
                files[name] = kept
            } else {
                let file = FileWrapper(regularFileWithContents: data)
                file.preferredFilename = name
                files[name] = file
            }
        }
        let folder = FileWrapper(directoryWithFileWrappers: files)
        folder.preferredFilename = Self.datasetsName
        let owned = [Self.notebookName, Self.outputName, Self.datasetsName]
        var children = (existing?.fileWrappers ?? [:]).filter { !owned.contains($0.key) }
        children[Self.notebookName] = notebookFile
        children[Self.datasetsName] = folder
        if !outputs.isEmpty {
            let outputFile = FileWrapper(regularFileWithContents: try AnalysisOutputFile(outputs: outputs).encoded())
            outputFile.preferredFilename = Self.outputName
            children[Self.outputName] = outputFile
        }
        return FileWrapper(directoryWithFileWrappers: children)
    }

    /// A plain `.csv` file name, nothing that reaches out of the folder.
    static func isDatasetName(_ name: String) -> Bool {
        !name.hasPrefix(".") && !name.contains("/") && URL(fileURLWithPath: name).pathExtension.lowercased() == "csv"
    }
}

/// A `.wrstatx` analysis notebook: one per window. `NotebookModel` edits
/// `package` and registers each change with the window's Undo, which is what
/// marks the notebook edited.
final class NotebookFile: ReferenceFileDocument {
    static var readableContentTypes: [UTType] { [.writerTexNotebook] }

    var package: NotebookPackage

    nonisolated init() {
        package = NotebookPackage()
    }

    nonisolated init(configuration: ReadConfiguration) throws {
        package = try NotebookPackage(configuration.file)
    }

    /// Restamps who saved the notebook, kept so its author and creation date persist.
    func snapshot(contentType: UTType) throws -> NotebookPackage {
        package.notebook.provenance = .stamped(package.notebook.provenance, by: commentAuthorName())
        return package
    }

    nonisolated func fileWrapper(snapshot: NotebookPackage, configuration: WriteConfiguration) throws -> FileWrapper {
        try snapshot.fileWrapper(reusing: configuration.existingFile)
    }
}
