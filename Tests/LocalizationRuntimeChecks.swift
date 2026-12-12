import Foundation
@testable import WriterTex

@main
struct LocalizationRuntimeChecks {
    @MainActor static func main() throws {
        let languages = ["de", "es", "fr", "ja", "nl", "sv", "zh-Hans"]
        guard let index = CommandLine.arguments.firstIndex(of: "--locale") else {
            // Foundation caches the preferred language, so each locale needs a fresh process.
            for language in languages {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
                process.arguments = ["--locale", language, "-AppleLanguages", "(\(language))"]
                try process.run()
                process.waitUntilExit()
                precondition(process.terminationStatus == 0, "Localization failed for \(language)")
            }
            return
        }
        let language = CommandLine.arguments[index + 1]
        let bundle = Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj")!)!
        func expected(_ key: String) -> String {
            bundle.localizedString(forKey: key, value: nil, table: "Localizable")
        }

        let colors = ["Yellow", "Pink", "Purple", "Blue", "Mint", "Orange"]
        precondition(expected("Yellow") != "Yellow", "The language bundle must contain translations")
        precondition(ManuscriptPalette.HighlightSwatch.highlightSwatches.map(\.name) == colors.map(expected),
                     "Highlight tooltips must use the selected language")
        precondition(BibDocument.AppendReport().summary == expected("Nothing to add."))
        let report = BibDocument.AppendReport(added: ["reference"], skipped: 2, renamed: 3)
        let summary = [String(format: expected("Added @%@"), "reference"),
                       String(format: expected("skipped %lld already present"), Int64(2)),
                       String(format: expected("disambiguated %lld clashing keys"), Int64(3))]
            .joined(separator: ", ") + "."
        precondition(report.summary == summary, "Import summaries must localize and preserve their arguments")
        let citation = BibDocument(text: "@article{reference, title = {User-authored title}}").entries[0].citation
        precondition(citation.title == "User-authored title", "Reference content must remain unchanged")
        precondition(citation.nameClean == expected("Anon."))
        precondition(citation.summary == "\(expected("Anon.")) (\(expected("n.d.")))")
        let style = try CSLStyle(xml: Data("<style/>".utf8))
        precondition(style.title == expected("Untitled Style"))
        let tip = AppTip.AnalysisNoteBook.dataset
        precondition(String(localized: tip.title) == expected("Dataset View"))
        precondition(String(localized: tip.message) == expected("Edit values in each column for your dataset. Click on column headers to sort or filter your dataset."))
        print("PASS: \(language) runtime localization, import arguments, and unchanged user content")
    }
}
