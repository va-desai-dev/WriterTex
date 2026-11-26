import Foundation
@testable import WriterTex

@main
struct CSVDatasetChecks {
    @MainActor static func main() async throws {
        // Literal pre-variable-types v1 package: independent of today's encoder.
        let legacy = FileWrapper(directoryWithFileWrappers: [
            "notebook.json": FileWrapper(regularFileWithContents: Data(#"{"version":1,"missingCodes":["NA"],"steps":[]}"#.utf8)),
            "Datasets": FileWrapper(directoryWithFileWrappers: [
                "survey.csv": FileWrapper(regularFileWithContents: Data("score,notes\r\n2,\"line one\nline two\"\r\n1,NA\r\n3\r\n".utf8)),
                "untouched.csv": FileWrapper(regularFileWithContents: Data("x\r\n\"a,b\"\r\n".utf8))
            ])
        ])
        let file = NotebookFile()
        file.package = try NotebookPackage(legacy)
        let original = file.package
        let model = NotebookModel(file: file)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        let dataset = try await model.dataset(for: "survey.csv")
        let again = try await model.dataset(for: "survey.csv")
        check(dataset === again, "Dataset identity survives repeated reads without a UI")
        check(file.package == original, "Opening a legacy package does not rewrite its bytes")
        let before = dataset.analysisSnapshot()
        model.setRules(column: 0, direction: .ascending, filter: .init(), in: "survey.csv")
        check(dataset.analysisSnapshot(scope: .visibleRows).sourceRows == [1, 0, 2], "Sorting belongs to the dataset")
        undo.beginUndoGrouping()
        dataset.setValue("0", row: 0, column: 0)
        undo.endUndoGrouping()
        check(dataset.analysisSnapshot(scope: .visibleRows).sourceRows == [0, 1, 2], "Editing a sort key updates the mapping")
        check(before.table.rows[0][0] == "2", "Captured analysis remains immutable")
        undo.undo()
        check(dataset.rows[0][0] == "2", "Undo updates the existing dataset")
        undo.redo()
        check(dataset.rows[0][0] == "0", "Redo updates the existing dataset")
        undo.beginUndoGrouping()
        model.renameColumn(0, to: "renamed", in: "survey.csv")
        model.setColumnType(.numeric, column: 0, in: "survey.csv")
        undo.endUndoGrouping()
        check(dataset.columns[0] == "renamed" && dataset.columnTypes[0] == .numeric, "Shape and metadata changes reach the dataset")
        undo.beginUndoGrouping()
        dataset.setValue("short row filled", row: 2, column: 1)
        undo.endUndoGrouping()
        check(dataset.rows[2] == ["3", "short row filled"], "Editing a short record pads only the missing cells")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wrstatx")
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = try file.package.fileWrapper(reusing: legacy)
        try saved.write(to: folder, options: .atomic, originalContentsURL: nil)
        let reopened = try NotebookPackage(FileWrapper(url: folder))
        check(reopened == file.package, "Legacy open/edit/save/reopen preserves the v1 package")
        check(reopened.notebook.version == 1, "No format bump or destructive migration is needed")
        check(reopened.datasets["untouched.csv"] == original.datasets["untouched.csv"], "Untouched CSV bytes stay identical")
        check(saved.fileWrappers?["Datasets"]?.fileWrappers?["untouched.csv"] === legacy.fileWrappers?["Datasets"]?.fileWrappers?["untouched.csv"], "Saving reuses untouched dataset wrappers")

        // A package from a later version, with parts this one doesn't read.
        let outputs = Data(#"{"annotations":[]}"#.utf8)
        let later = FileWrapper(directoryWithFileWrappers: [
            "notebook.json": FileWrapper(regularFileWithContents: Data(#"{"version":1,"missingCodes":["NA"],"steps":[]}"#.utf8)),
            "Datasets": FileWrapper(directoryWithFileWrappers: [
                "survey.csv": FileWrapper(regularFileWithContents: Data("x\n1\n".utf8))
            ]),
            "annotations.json": FileWrapper(regularFileWithContents: outputs),
            "Figures": FileWrapper(directoryWithFileWrappers: [
                "plot.png": FileWrapper(regularFileWithContents: Data([0x89, 0x50]))
            ])
        ])
        var laterPackage = try NotebookPackage(later)
        laterPackage.datasets["survey.csv"] = Data("x\n2\n".utf8)
        laterPackage.datasets["added.csv"] = Data("y\n3\n".utf8)
        let laterSaved = try laterPackage.fileWrapper(reusing: later)
        check(laterSaved.fileWrappers?["annotations.json"]?.regularFileContents == outputs
              && laterSaved.fileWrappers?["Figures"]?.fileWrappers?["plot.png"] != nil,
              "Saving keeps the parts of a package this version doesn't read")
        check(try NotebookPackage(laterSaved) == laterPackage, "While writing its own parts as edited")
        laterPackage.datasets["added.csv"] = nil
        check(try NotebookPackage(laterPackage.fileWrapper(reusing: laterSaved)).datasets.keys.sorted() == ["survey.csv"],
              "A dataset removed from the notebook isn't carried over")

        let reopenedFile = NotebookFile()
        reopenedFile.package = reopened
        let reopenedModel = NotebookModel(file: reopenedFile)
        let reopenedDataset = try await reopenedModel.dataset(for: "survey.csv")
        check(reopenedDataset.table.rows == dataset.table.rows && reopenedDataset.columnTypes == dataset.columnTypes,
              "Reopened datasets retain edits and variable metadata")
        await model.typesInferred()
        await reopenedModel.typesInferred()
        print("All dataset compatibility checks passed")
    }

    static func check(_ value: Bool, _ description: String) {
        precondition(value, description)
        print("PASS: \(description)")
    }
}
