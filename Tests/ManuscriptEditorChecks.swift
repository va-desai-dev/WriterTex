import AppKit
import SwiftUI
import PDFKit
@testable import WriterTex

@main struct ManuscriptEditorChecks {
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApp.run()
    }

    @MainActor static func run() async throws {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            print("\(condition ? "PASS" : "FAIL"): \(label)")
            if !condition { failures += 1 }
        }
        let model = FileBrowserModel(), session = EditorSession()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Manuscript \(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 550), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WorkspacePane(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(250))
        var view = session.findTextView as! MarkdownRichTextView
        window.makeFirstResponder(view)
        func reset(_ text: NSAttributedString = NSAttributedString()) {
            view.textStorage!.setAttributedString(text)
            view.typingAttributes = view.document.style.bodyAttributes
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.undoManager?.removeAllActions()
        }
        func type(_ string: String) {
            for char in string { view.insertText(String(char), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
        reset(NSAttributedString(string: "Theme", attributes: view.document.style.bodyAttributes))
        let selectionBeforeTheme = view.selectedRange()
        let fontBeforeTheme = view.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let defaults = UserDefaults.standard
        let originalForeground = defaults.object(forKey: DefaultKeys.themePreset.rawValue)
        defaults.set(ThemePreset.azure.rawValue, forKey: DefaultKeys.themePreset.rawValue)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
        try await Task.sleep(for: .milliseconds(150))
        // The interface theme styles the chrome; the manuscript deliberately
        // uses its page palette and document styles, independently of it.
        let foreground = ManuscriptPalette.paper(model.pageColors).bodyText
        let resolve = { (color: NSColor) -> String? in
            var code: String?
            view.effectiveAppearance.performAsCurrentDrawingAppearance { code = color.usingColorSpace(.sRGB)?.sRGBColorCode }
            return code
        }
        check(AppTheme.shared.preset == .azure
              && resolve(ThemePreset.azure.color(.foreground)) != resolve(foreground),
              "The interface theme changes the app chrome independently of manuscript ink")
        check(view.textColor == foreground && view.insertionPointColor == foreground,
              "Appearance changes preserve the manuscript's paper ink and caret")
        check(view.typingAttributes[.foregroundColor] as? NSColor == foreground
              && view.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == foreground,
              "Native text and typing attributes retain manuscript ink after Appearance changes")
        check(view.string == "Theme" && view.selectedRange() == selectionBeforeTheme && view.undoManager?.canUndo != true
              && view.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == fontBeforeTheme,
              "Appearance changes preserve manuscript text, font, selection and undo")
        reset(); type("## Heading"); view.insertNewline(nil); type("Body")
        check(view.typingAttributes[.foregroundColor] as? NSColor == foreground,
              "New body paragraphs keep manuscript ink after Appearance changes")
        if let originalForeground { defaults.set(originalForeground, forKey: DefaultKeys.themePreset.rawValue) }
        else { defaults.removeObject(forKey: DefaultKeys.themePreset.rawValue) }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)

        // Document-level colors still change the native editor and persist.
        reset(NSAttributedString(string: "Styled body and local color", attributes: view.document.style.bodyAttributes))
        let originalStyles = model.styles
        var coloredStyles = originalStyles
        coloredStyles[.body].color = "#7B2640FF"
        model.setStyles(coloredStyles, undoManager: nil, coalescing: false)
        try await Task.sleep(for: .milliseconds(150))
        check((view.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#7B2640FF"
              && (view.typingAttributes[.foregroundColor] as? NSColor)?.sRGBColorCode == "#7B2640FF",
              "Document body color updates mounted text and typing attributes")
        let localColorRange = (view.string as NSString).range(of: "local color")
        view.setSelectedRange(localColorRange)
        view.setTextColor("#2357A0FF")
        defaults.set(ThemePreset.azure.rawValue, forKey: DefaultKeys.themePreset.rawValue)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
        try await Task.sleep(for: .milliseconds(150))
        check((view.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#7B2640FF"
              && (view.textStorage!.attribute(.foregroundColor, at: localColorRange.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#2357A0FF",
              "Appearance changes preserve both document body and selected-text colors")
        let coloredFile = ManuscriptFile(contents: model.richData)
        coloredFile.editor = model
        let coloredData = try coloredFile.snapshot(contentType: .writerTexManuscript)
        model.hostDocument(coloredData, at: nil)
        try await Task.sleep(for: .milliseconds(150))
        view = session.findTextView as! MarkdownRichTextView
        check(model.styles[.body].color == "#7B2640FF"
              && (view.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#7B2640FF"
              && (view.textStorage!.attribute(.foregroundColor, at: localColorRange.location, effectiveRange: nil) as? NSColor)?.sRGBColorCode == "#2357A0FF",
              "Reopening preserves document body and selected-text colors despite the app foreground")
        model.setStyles(originalStyles, undoManager: nil, coalescing: false)
        if let originalForeground { defaults.set(originalForeground, forKey: DefaultKeys.themePreset.rawValue) }
        else { defaults.removeObject(forKey: DefaultKeys.themePreset.rawValue) }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
        try await Task.sleep(for: .milliseconds(150))

        reset(); type("$$ x + y $$")
        check(view.string == "$$ x + y $$" && view.textStorage!.attribute(.markdownSpan, at: 0, effectiveRange: nil) == nil,
              "Dollar delimiters remain ordinary editable text")
        let importedDollars = view.document.load("$$ x + y $$")
        check(importedDollars.attribute(.markdownSpan, at: 0, effectiveRange: nil) == nil, "Markdown import has no LaTeX atomic spans")
        for level in 1...6 {
            reset()
            type(String(repeating: "#", count: level) + " Heading")
            check(view.string == "Heading" && view.textStorage!.attribute(.markdownHeading, at: 0, effectiveRange: nil) as? Int == level, "H\(level) typing shortcut")
            view.insertNewline(nil)
            type("Body")
            check(view.textStorage!.attribute(.markdownHeading, at: view.string.utf16.count - 1, effectiveRange: nil) == nil, "Return leaves H\(level)")
        }
        for (source, expected, style) in [("**bold**", "bold", MarkdownInlineStyle.strong), ("*italic*", "italic", .emphasis), ("~~strike~~", "strike", .strikethrough), ("`code`", "code", .code)] {
            reset(); type(String(source.dropLast()))
            try await Task.sleep(for: .milliseconds(20))
            type(String(source.suffix(1)))
            try await Task.sleep(for: .milliseconds(20))
            check(view.string == expected && view.selectedRange().location == expected.utf16.count && MarkdownInlineStyle(view.textStorage!.attributes(at: 0, effectiveRange: nil)).contains(style), "Inline shortcut \(source)")
            view.undoManager?.undo()
            check(view.string == source, "Undo restores delimiters \(source): \(view.string.debugDescription)")
            view.undoManager?.redo()
            check(view.string == expected, "Redo restores formatting \(source)")
        }
        reset(); type("snake_case_name and \\*literal*")
        check(view.string == "snake_case_name and \\*literal*", "Literal punctuation stays literal")
        reset(); view.insertText("## Pasted **literal**", replacementRange: view.selectedRange())
        check(view.string == "## Pasted **literal**", "Multi-character insertion never parses shortcuts")
        for marker in ["- ", "* ", "1. "] {
            reset(); type(marker + "Item")
            check(view.listSelection.containsList && view.string.contains("Item"), "Native list shortcut \(marker)")
        }
        for useToolbar in [false, true] {
            reset()
            let path = useToolbar ? "toolbar" : "typing shortcut"
            if useToolbar { view.setListKind(.numbered) } else { type("1. ") }
            type("First")
            // Isolate Return from the synthetic typing's event-level undo group.
            view.breakUndoCoalescing()
            try await Task.sleep(for: .milliseconds(20))
            view.undoManager?.removeAllActions()
            view.insertNewline(nil)
            check(view.string == "\t1.\tFirst\n\t2.\t\n", "\(path): Return immediately inserts item 2")
            let afterReturn = view.string
            try await Task.sleep(for: .milliseconds(20))
            check(view.string == afterReturn, "\(path): numbering stays unchanged after the edit settles")
            view.undoManager?.undo()
            check(view.string == "\t1.\tFirst", "\(path): Undo removes the new item: \(view.string.debugDescription)")
            view.undoManager?.redo()
            check(view.string == afterReturn, "\(path): Redo restores item 2")
            type("Second"); view.insertNewline(nil); type("Third")
            let expected = "\t1.\tFirst\n\t2.\tSecond\n\t3.\tThird\n"
            check(view.string == expected, "\(path): native continuation numbers three items in order")
            let reopenedList = try ManuscriptDocument.decode(ManuscriptDocument.encode(view.textStorage!), using: view.document)
            reset(reopenedList)
            view.setSelectedRange(NSRange(location: NSMaxRange((view.string as NSString).range(of: "Third")), length: 0))
            view.insertNewline(nil)
            check(view.string == expected + "\t4.\t\n", "\(path): reopened list continues at item 4")
            view.insertNewline(nil)
            check((view.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.textLists.isEmpty == true
                  && !view.string.contains("\t4.\t"), "\(path): Return on an empty item leaves the list")
        }
        reset(NSAttributedString(string: "\nBody below", attributes: view.document.style.bodyAttributes))
        type("1. First"); view.insertNewline(nil); type("Second")
        check(view.string == "\t1.\tFirst\n\t2.\tSecond\nBody below",
              "Typed list continues before an existing body paragraph")
        let bodyBelow = (view.string as NSString).range(of: "Body below")
        check((view.textStorage!.attribute(.paragraphStyle, at: bodyBelow.location, effectiveRange: nil) as? NSParagraphStyle)?.textLists.isEmpty == true,
              "Starting a list preserves the body paragraph below")
        reset(NSAttributedString(string: "\nNext", attributes: view.document.style.bodyAttributes))
        type("## "); type("Middle")
        check(view.string == "Middle\nNext" && view.textStorage!.attribute(.markdownHeading, at: 0, effectiveRange: nil) as? Int == 2, "Heading shortcut in empty middle paragraph")

        let source = view.document.load("# Title\n\nA **bold** and *italic* manuscript 😀. [@smith2020]\n\n> Quoted text\n\n```swift\nlet x = 1\n```\n\n1. First\n2. Second\n\n| Name | Value |\n| --- | ---: |\n| One | 1 |")
        let encoded = try ManuscriptDocument.encode(source)
        let restored = try ManuscriptDocument.decode(encoded, using: view.document)
        check(encoded.starts(with: Data("bplist00".utf8)), "WriterTex stores a rich-text container")
        check(restored.string == source.string, "Native RTFD preserves exact text and table/list markers")
        check(restored.attribute(.markdownHeading, at: 0, effectiveRange: nil) as? Int == 1, "Heading semantics reopen")
        let boldRange = (restored.string as NSString).range(of: "bold")
        check(MarkdownInlineStyle(restored.attributes(at: boldRange.location, effectiveRange: nil)).contains(.strong), "Bold reopens")
        let quoted = (restored.string as NSString).range(of: "Quoted")
        check((restored.attribute(.paragraphStyle, at: quoted.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.last is MarkdownQuoteBlock, "Quote reopens")
        let cell = (restored.string as NSString).range(of: "One")
        check(view.document.tableGrid(at: cell.location, in: restored)?.cells.count == 2, "Table structure reopens")
        reset(restored); view.didChangeText()
        let savedURL = root.appendingPathComponent("Manuscript.wrtx")
        let saved = try model.documentContents()
        try saved.write(to: savedURL)
        check(!model.hasUnsavedChanges, "Saving clears unsaved changes")
        check(try ManuscriptDocument.decode(saved, using: view.document).string == restored.string, "Saved manuscript opens without Markdown parsing")
        defaults.set(ThemePreset.azure.rawValue, forKey: DefaultKeys.themePreset.rawValue)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
        try await Task.sleep(for: .milliseconds(150))
        check(try !model.hasUnsavedChanges && Data(contentsOf: savedURL) == saved,
              "Changing app foreground leaves the saved manuscript clean")
        model.hostDocument(saved, at: savedURL)
        try await Task.sleep(for: .milliseconds(150))
        let reopenedView = session.findTextView!
        let shown = { (color: Any?) -> NSColor? in
            var resolved: NSColor?
            reopenedView.effectiveAppearance.performAsCurrentDrawingAppearance { resolved = (color as? NSColor)?.usingColorSpace(.sRGB) }
            return resolved
        }
        check(shown(reopenedView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil)) == shown(foreground),
              "Reopening uses manuscript ink independently of the app foreground")
        if let originalForeground { defaults.set(originalForeground, forKey: DefaultKeys.themePreset.rawValue) }
        else { defaults.removeObject(forKey: DefaultKeys.themePreset.rawValue) }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)

        let citation = Citation(fields: ["id": .string("smith2020"), "type": .string("article-journal"), "title": .string("A robust editor"), "container-title": .string("Journal of Writing"), "author": .array([.object(["family": .string("Smith"), "given": .string("Jane")])]), "issued": .object(["date-parts": .array([.array([.number(2020)])])])])
        let citations = ManuscriptCitationSource(style: try CitationStyleLibrary.shared.style("apa"), items: [citation], referencesTitle: "References")
        let result = try await model.exportManuscript(ManuscriptExportSettings(), as: .docx, into: root, citations: citations)
        let docx = try Data(contentsOf: result.url)
        try docx.write(to: URL(fileURLWithPath: "/tmp/writertex-manuscript-check.docx"))
        let xml = String(decoding: docx, as: UTF8.self)
        check(result.missing.isEmpty && xml.contains("Smith") && xml.contains("2020") && !xml.contains("[@smith2020]"), "Word resolves CSL citations")
        check(xml.contains("A robust editor") && xml.contains("Bibliography") && xml.contains("References"), "Word includes CSL bibliography")
        check(xml.contains("<w:tbl>") && xml.contains("Heading1") && xml.contains("<w:numPr>"), "Word contains real headings, table and list numbering")
        check((try model.manuscriptSnapshot()).string == source.string, "Export leaves editable source intact")
        let pdf = ManuscriptPDF.render(restored, baseURL: root, title: "Manuscript", settings: ManuscriptExportSettings(), citations: citations)
        let pdfDocument = PDFDocument(data: pdf.data)
        check((pdfDocument?.pageCount ?? 0) > 0 && pdfDocument?.string?.contains("Smith") == true,
              "PDF export still paginates rich text and formatted CSL citations")

        let legacyText = NSAttributedString(string: "Legacy text")
        let legacy = try legacyText.data(from: NSRange(location: 0, length: legacyText.length),
                                         documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        model.hostDocument(legacy, at: root.appendingPathComponent("Legacy.wrtx"))
        try await Task.sleep(for: .milliseconds(150))
        check(try model.manuscriptSnapshot().string == "Legacy text", "Plain-RTF manuscripts open as rich text")
        check(try model.documentContents().starts(with: Data("bplist".utf8)), "Saving upgrades plain-RTF manuscripts")

        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { bounds in
            NSColor.blue.setFill(); bounds.fill(); return true
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: 0, width: 24, height: 24)
        let figure = NSAttributedString(attachment: attachment)
        let roundTripFigure = try ManuscriptDocument.decode(ManuscriptDocument.encode(figure), using: view.document)
        let restoredAttachment = roundTripFigure.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment
        check(restoredAttachment?.image?.isValid == true && restoredAttachment?.bounds.size == NSSize(width: 24, height: 24),
              "Embedded image pixels and size survive native storage")
        let imageWord = ManuscriptDOCX.render(roundTripFigure, baseURL: nil, title: "Figure", settings: ManuscriptExportSettings(), citations: nil).data
        check(String(decoding: imageWord, as: UTF8.self).contains("word/media/image1.png"), "Reopened images embed in Word exports")
        view = session.findTextView as! MarkdownRichTextView
        for (source, location, expected) in [("", 0, "\u{FFFC}\n\n"),
                                             ("Before", 2, "Before\n\u{FFFC}\n\n"),
                                             ("Before\nAfter", 2, "Before\n\u{FFFC}\nAfter"),
                                             ("Before\n\nAfter", 7, "Before\n\u{FFFC}\nAfter")] {
            reset(NSAttributedString(string: source, attributes: view.document.style.bodyAttributes))
            view.setSelectedRange(NSRange(location: location, length: source == "Before" ? 2 : 0))
            view.insertFigure(image: image, alt: "Blue & square", url: "/missing/source.png")
            check(view.string == expected, "Figure occupies its own paragraph in \(source.debugDescription)")
            let inserted = view.string
            view.undoManager?.undo()
            check(view.string == source, "Figure insertion undoes in one step")
            view.undoManager?.redo()
            check(view.string == inserted, "Figure insertion redoes in one step")
        }
        reset()
        view.insertFigure(image: image, alt: "Blue & square", url: "/missing/source.png")
        type("Following prose")
        check(view.string == "\u{FFFC}\nFollowing prose\n" && view.typingAttributes[.attachment] == nil,
              "Typing after a figure uses a separate body paragraph")
        let savedFigure = try ManuscriptDocument.decode(ManuscriptDocument.encode(view.textStorage!), using: view.document)
        let savedWord = ManuscriptDOCX.render(savedFigure, baseURL: nil, title: "Figure", settings: ManuscriptExportSettings(), citations: nil).data
        let wordXML = String(decoding: savedWord, as: UTF8.self)
        check(wordXML.contains("word/media/image1.png") && wordXML.contains("descr=\"Blue &amp; square\""),
              "Word embeds saved figure pixels and escaped alt text without its source file")
        let figurePDF = ManuscriptPDF.render(savedFigure, baseURL: nil, title: "Figure", settings: ManuscriptExportSettings(), citations: nil).data
        let figurePDFDocument = PDFDocument(data: figurePDF)
        let page = figurePDFDocument?.page(at: 0)
        let thumbnail = page?.thumbnail(of: NSSize(width: 612, height: 792), for: .mediaBox)
        let bitmap = thumbnail?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
        _ = bitmap?.colorAt(x: 0, y: 0) // Materialize the lazily decoded thumbnail before reading its dimensions.
        var bluePixels = 0
        if let bitmap {
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                       color.blueComponent > color.redComponent + 0.3 && color.blueComponent > color.greenComponent + 0.3 { bluePixels += 1 }
                }
            }
        }
        try figurePDF.write(to: URL(fileURLWithPath: "/tmp/WriterTex-figure-check.pdf"))
        check(bluePixels > 20 && page?.string?.contains("Following prose") == true,
              "PDF visibly renders the saved figure and following text")
        withExtendedLifetime(figurePDFDocument) {}
        let wide = NSImage(size: NSSize(width: 2000, height: 1000))
        reset()
        view.insertFigure(image: wide, alt: "Wide", url: "")
        let fitted = view.textStorage!.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment
        check(fitted!.bounds.width <= view.textContainer!.containerSize.width && fitted!.bounds.width / fitted!.bounds.height == 2,
              "Figure bounds fit the editor while preserving aspect ratio")
        let originalBounds = fitted!.bounds
        for width: CGFloat in [240, 600, 1600] {
            let container = NSTextContainer(size: CGSize(width: width, height: 1000))
            let bounds = fitted!.attachmentBounds(for: container, proposedLineFragment: CGRect(x: 0, y: 0, width: width, height: 1000),
                                                  glyphPosition: .zero, characterIndex: 0)
            check(bounds.width <= width - 2 * container.lineFragmentPadding && bounds.width <= originalBounds.width
                  && bounds.width / bounds.height == 2, "Figure fits narrow and full-screen layouts without ballooning")
        }
        let editorSize = view.frame.size
        for width: CGFloat in [750, 350, 1600] {
            view.setFrameSize(NSSize(width: width, height: editorSize.height))
            let container = view.textContainer!
            view.layoutManager!.ensureLayout(for: container)
            let visibleBounds = view.layoutManager!.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
            check(visibleBounds.width <= container.containerSize.width && visibleBounds.width <= originalBounds.width + 1,
                  "Native figure layout fits a \(Int(width))-point editor")
        }
        view.setFrameSize(editorSize)
        check(fitted!.bounds == originalBounds, "Responsive layout leaves saved bounds unchanged")
        check(savedFigure.attribute(.attachment, at: 0, effectiveRange: nil) is ManuscriptFigureAttachment,
              "Reopened figures retain responsive layout")
        let diagram = PathCanvasState()
        check(diagram.figureImage() == nil, "Empty path canvases do not produce figures")
        diagram.nodes = [
            PathNode(label: "Predictor", shape: .observed, position: CGPoint(x: 150, y: 100)),
            PathNode(label: "Outcome", shape: .latent, position: CGPoint(x: 400, y: 200))
        ]
        diagram.edges = [PathEdge(sourceID: diagram.nodes[0].id, targetID: diagram.nodes[1].id,
                                 type: .regression, estimateLabel: "0.45")]
        diagram.editingNodeID = diagram.nodes[0].id
        diagram.selectedNodeID = diagram.nodes[1].id
        let diagramImage = diagram.figureImage()!
        let diagramBitmap = NSBitmapImageRep(data: diagramImage.tiffRepresentation!)!
        check(diagramImage.size.width == 468 && abs(diagramBitmap.pixelsWide - 1950) <= 1,
              "Path figures retain printable width and 300-dpi pixels (within raster rounding)")
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        diagram.copyFigure(to: clipboard)
        check(clipboard.data(forType: .png).flatMap(NSImage.init(data:))?.isValid == true
              && clipboard.data(forType: .tiff) != nil,
              "Copy Figure still provides PNG and TIFF")
        reset(NSAttributedString(string: "Before\nAfter", attributes: view.document.style.bodyAttributes))
        view.setSelectedRange(NSRange(location: 2, length: 3))
        let generalClipboardChange = NSPasteboard.general.changeCount
        let diagramSheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
                                    styleMask: [.titled], backing: .buffered, defer: false)
        diagramSheet.isReleasedWhenClosed = false
        window.beginSheet(diagramSheet, completionHandler: nil)
        check(session.insertFigure(image: diagramImage, alt: "Path model"),
              "Generated figure inserts through the editor session while its sheet is open")
        window.endSheet(diagramSheet)
        diagramSheet.close()
        check(view.string == "Before\n\u{FFFC}\nAfter", "Path figure uses the original paragraph without replacing selected prose")
        check(NSPasteboard.general.changeCount == generalClipboardChange,
              "Direct figure insertion leaves the clipboard unchanged")
        let savedDiagram = try ManuscriptDocument.decode(ManuscriptDocument.encode(view.textStorage!), using: view.document)
        let savedDiagramAttachment = savedDiagram.attribute(.attachment, at: 7, effectiveRange: nil) as? NSTextAttachment
        check(savedDiagramAttachment?.image?.isValid == true,
              "Generated figure reopens with embedded pixels and no source file")
        let diagramWord = ManuscriptDOCX.render(savedDiagram, baseURL: nil, title: "Path model",
                                               settings: ManuscriptExportSettings(), citations: nil).data
        check(String(decoding: diagramWord, as: UTF8.self).contains("word/media/image1.png"),
              "Generated figure is embedded in Word export")
        view.undoManager?.undo()
        check(view.string == "Before\nAfter", "Generated figure insertion undoes in one step")
        view.undoManager?.redo()
        check(view.string == "Before\n\u{FFFC}\nAfter", "Generated figure insertion redoes in one step")
        reset(); view.setListKind(.bulleted)
        let listBeforeFigure = view.string
        check(!session.insertFigure(image: diagramImage, alt: "Path model") && view.string == listBeforeFigure,
              "Generated figures respect the same insertion restrictions as imported figures")
        let empty = try ManuscriptDocument.decode(ManuscriptDocument.encode(NSAttributedString()), using: view.document)
        check(empty.length == 0, "Empty manuscripts round-trip")
        do {
            _ = try ManuscriptDocument.decode(Data("bplist00broken".utf8), using: view.document)
            check(false, "Corrupt files are rejected")
        } catch { check(true, "Corrupt files are rejected") }

        // Compare per-keystroke work on a short and a long manuscript. This is a
        // diagnostic, not a machine-dependent pass/fail wall-clock threshold.
        view = session.findTextView as! MarkdownRichTextView
        for count in [100, 100_000] {
            reset(NSAttributedString(string: String(repeating: "word ", count: count), attributes: view.document.style.bodyAttributes))
            view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
            let started = ContinuousClock.now
            for _ in 0..<100 { type("x"); session.updateFormattingState(from: view) }
            print("TIMING: \(count) words, 100 edits + toolbar updates: \(started.duration(to: .now))")
        }
        precondition(failures == 0, "\(failures) manuscript checks failed")
    }
}
