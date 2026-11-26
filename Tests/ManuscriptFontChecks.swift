import AppKit
@testable import WriterTex

/// Fonts the author picks in the editor: saved per run in the .wrtx, shown on
/// screen, and kept in export only when the export sheet says so.
@main struct ManuscriptFontChecks {
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        run()
        exit(0)
    }

    @MainActor static func family(_ text: NSAttributedString, at needle: String) -> String? {
        let location = (text.string as NSString).range(of: needle).location
        precondition(location != NSNotFound, "Missing \(needle)")
        return (text.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.familyName
    }

    @MainActor static func run() {
        let chosen = "Helvetica Neue"
        precondition(NSFontManager.shared.availableFontFamilies.contains(chosen), "\(chosen) is installed")
        let screen = MarkdownStyleSheet.editor(.screen)
        let document = MarkdownRichText(baseURL: nil, style: screen)
        let text = NSMutableAttributedString(string: "Sans paragraph.\nPlain paragraph.\n", attributes: screen.bodyAttributes)
        let code = screen.bodyParagraphStyle.mutableCopy() as! NSMutableParagraphStyle
        code.textBlocks = [screen.codeBlock(language: "")]
        var codeAttributes = screen.bodyAttributes
        codeAttributes[.paragraphStyle] = code
        text.append(NSAttributedString(string: "let x = 1", attributes: codeAttributes))
        for needle in ["Sans paragraph.", "let x = 1"] {
            let range = (text.string as NSString).range(of: needle)
            text.addAttribute(.manuscriptFont, value: chosen, range: range)
        }
        screen.restyle(text, in: NSRange(location: 0, length: text.length))
        precondition(family(text, at: "Sans") == chosen, "The editor shows the chosen family")
        precondition(family(text, at: "Plain") != chosen, "Other text keeps the style's font")
        precondition(family(text, at: "let x") == NSFont.monospacedSystemFont(ofSize: 12, weight: .regular).familyName,
                     "Code stays monospaced whatever font it was given")
        print("PASS: The editor sets chosen runs in their family and leaves code monospaced")

        text.addAttribute(.manuscriptAlignment, value: NSTextAlignment.right.rawValue,
                          range: (text.string as NSString).paragraphRange(for: (text.string as NSString).range(of: "Sans")))
        screen.restyle(text, in: NSRange(location: 0, length: text.length))
        let reopened = try! ManuscriptDocument.decode(try! ManuscriptDocument.encode(text), using: document)
        let location = (reopened.string as NSString).range(of: "Sans").location
        precondition(reopened.attribute(.manuscriptFont, at: location, effectiveRange: nil) as? String == chosen
                     && family(reopened, at: "Sans") == chosen, "The chosen family survives saving and reopening")
        precondition(reopened.attribute(.manuscriptFont, at: (reopened.string as NSString).range(of: "Plain").location,
                                        effectiveRange: nil) == nil, "Untouched text saves no font")
        print("PASS: The .wrtx keeps each run's chosen family")

        let apa = ManuscriptManual.apa.settings
        precondition(!apa.style.keepsEditorFonts && !ManuscriptManual.mla.settings.style.keepsEditorFonts
                     && !ManuscriptManual.chicago.settings.style.keepsEditorFonts, "No manual keeps editor fonts")
        let printed = ManuscriptPDF.manuscriptText(reopened, baseURL: nil, style: .export(apa.style), settings: apa, citations: nil).text
        precondition(family(printed, at: "Sans") == "Times New Roman", "APA sets chosen text in Times New Roman")
        var kept = apa
        kept.style.keepsEditorFonts = true
        precondition(ManuscriptManual.matching(kept) == nil, "Keeping editor fonts is a custom setup, not APA")
        let keptText = ManuscriptPDF.manuscriptText(reopened, baseURL: nil, style: .export(kept.style), settings: kept, citations: nil).text
        precondition(family(keptText, at: "Sans") == chosen && family(keptText, at: "Plain") == "Times New Roman",
                     "Kept fonts survive export; the rest takes the export font")
        print("PASS: Manuals override editor fonts; keeping them is the author's choice")

        func alignment(_ text: NSAttributedString) -> NSTextAlignment? {
            (text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment
        }
        precondition(alignment(reopened) == .right, "Alignment survives restyling and reopening")
        precondition(alignment(printed) == .natural, "APA rectifies the paragraph override")
        kept.style.keepsEditorParagraphStyles = true
        let aligned = ManuscriptPDF.manuscriptText(reopened, baseURL: nil, style: .export(kept.style), settings: kept, citations: nil).text
        precondition(alignment(aligned) == .right, "Custom PDF export preserves alignment")
        let alignedWord = ManuscriptDOCX.render(reopened, baseURL: nil, title: "Alignment", settings: kept, citations: nil).data
        precondition(alignedWord.range(of: Data("<w:jc w:val=\"right\"/>".utf8)) != nil,
                     "Custom Word export preserves alignment")
        print("PASS: Paragraph overrides survive saving and custom exports; APA rectifies them")

        let rFonts = Data("<w:rFonts w:ascii=\"\(chosen)\"".utf8)
        let word = ManuscriptDOCX.render(reopened, baseURL: nil, title: "Fonts", settings: apa, citations: nil).data
        precondition(word.range(of: rFonts) == nil, "An APA Word file names no editor font")
        let keptWord = ManuscriptDOCX.render(reopened, baseURL: nil, title: "Fonts", settings: kept, citations: nil).data
        var count = 0, searched = keptWord.startIndex..<keptWord.endIndex
        while let found = keptWord.range(of: rFonts, in: searched) { count += 1; searched = found.upperBound..<keptWord.endIndex }
        precondition(count == 1, "A Word file that keeps editor fonts sets the chosen prose run, and not the code, in it")
        let decoded = try! JSONDecoder().decode(ManuscriptExportSettings.self, from: try! JSONEncoder().encode(kept))
        precondition(decoded.style.keepsEditorFonts, "The choice round-trips through saved export settings")
        print("PASS: Word export writes the chosen family only when the export keeps it")
    }
}
