import AppKit
import SwiftUI
@testable import WriterTex

@main struct ManuscriptScriptChecks {
    struct Fixture: View {
        let model: FileBrowserModel
        let session: EditorSession
        var body: some View {
            RichMarkdownEditor(richData: model.richData, model: model, editorIsFocused: .constant(true),
                               session: session, palette: .paper(model.pageColors), styles: model.styles)
        }
    }
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            await run()
            exit(0)
        }
        NSApp.run()
    }
    @MainActor static func settle() async { try? await Task.sleep(for: .milliseconds(150)) }
    @MainActor static func run() async {
        // Measure real TextKit lines, including at single spacing and small zoom.
        for family in ["Times New Roman", "Helvetica", "Menlo"] {
            var manuscriptStyle = ManuscriptStyle.screen
            manuscriptStyle.fontFamily = family
            manuscriptStyle.lineSpacing = 1
            var sheet = MarkdownStyleSheet(theme: .screen, manuscript: manuscriptStyle, medium: .editor)
            for zoom: CGFloat in [0.5, 1, 2, 3] {
                sheet.textZoom = zoom
                var base = sheet.bodyAttributes
                base[.manuscriptFontSize] = CGFloat(18)
                sheet.apply(to: &base)
                for script in [MarkdownInlineStyle.subScript, .superScript] {
                    var scripted = base
                    script.store(in: &scripted)
                    sheet.apply(to: &scripted)
                    let storage = NSTextStorage(string: "Normal line\nNormal x text\nNormal line", attributes: base)
                    storage.setAttributes(scripted, range: NSRange(location: 19, length: 1))
                    let layout = MarkdownLayoutManager()
                    storage.addLayoutManager(layout)
                    let container = NSTextContainer(size: NSSize(width: 1000, height: 1000))
                    layout.addTextContainer(container)
                    layout.ensureLayout(for: container)
                    var heights: [CGFloat] = []
                    layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { rect, _, _, _, _ in
                        heights.append(rect.height)
                    }
                    precondition(heights.count == 3 && abs(heights[1] - heights[0]) < 1.01,
                                 "Script line must stay within TextKit's point rounding: \(family), \(zoom), \(heights)")
                    let normal = ManuscriptDocument.unscaled(NSAttributedString(string: "x", attributes: scripted))
                    let canonical = normal.attributes(at: 0, effectiveRange: nil)
                    let font = canonical[.font] as! NSFont
                    precondition(abs(font.pointSize - 18 * 0.72) < 0.01)
                    let baseline = canonical[.baselineOffset] as! CGFloat
                    precondition(script == .superScript ? baseline > 0 : baseline < 0)
                    precondition(abs((scripted[.baselineOffset] as! CGFloat) - baseline * zoom) < 0.001)
                    precondition(canonical[.manuscriptUnscaledBaseline] == nil)
                }
            }
        }
        print("PASS: font-aware script spacing and baseline scaling across fonts and zoom levels")

        let model = FileBrowserModel(), session = EditorSession()
        model.hostDocument(try! ManuscriptDocument.encode(manuscript("H2O and x2 remain text")), at: nil)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 950, height: 650), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Fixture(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        await settle()
        let view = session.findTextView as! MarkdownRichTextView
        let storage = view.textStorage!
        func select(_ range: NSRange) {
            view.setSelectedRange(range)
            session.updateFormattingState(from: view)
        }
        let water = NSRange(location: 1, length: 1), power = NSRange(location: 9, length: 1)
        select(water)
        let authoredSize = view.selectedFontSize
        session.setInlineStyle(.superScript, enabled: true)
        session.setInlineStyle(.subScript, enabled: true)
        precondition(session.selectedInlineStyle.contains(.subScript) && !session.selectedInlineStyle.contains(.superScript))
        precondition(view.selectedFontSize == authoredSize)
        await settle()
        view.undoManager!.undo()
        await settle()
        // Undo grouping follows native editing events; redo restores their final state.
        view.undoManager!.redo()
        await settle()
        precondition(view.selectedInlineStyle.contains(.subScript) && !view.selectedInlineStyle.contains(.superScript))
        let offset = storage.attribute(.baselineOffset, at: 1, effectiveRange: nil) as! CGFloat
        for zoom: CGFloat in [2, 0.5, 3, 1] {
            session.setTextZoom(zoom)
            precondition(abs((storage.attribute(.baselineOffset, at: 1, effectiveRange: nil) as! CGFloat) - offset * zoom) < 0.001)
        }
        select(power)
        session.setInlineStyle(.superScript, enabled: true)
        let normal = ManuscriptDocument.unscaled(storage)
        let document = MarkdownRichText(baseURL: nil, style: .editor(.screen))
        let reopened = try! ManuscriptDocument.decode(ManuscriptDocument.encode(storage), using: document)
        precondition(MarkdownInlineStyle(reopened.attributes(at: 1, effectiveRange: nil)).contains(.subScript))
        precondition(MarkdownInlineStyle(reopened.attributes(at: 9, effectiveRange: nil)).contains(.superScript))
        let settings = ManuscriptExportSettings()
        let word = String(decoding: ManuscriptDOCX.render(normal, baseURL: nil, title: "Scripts", settings: settings, citations: nil).data, as: UTF8.self)
        precondition(word.contains("w:val=\"subscript\"") && word.contains("w:val=\"superscript\""))
        view.revertToStyle()
        precondition(!view.selectedInlineStyle.contains(.superScript) && storage.attribute(.baselineOffset, at: 9, effectiveRange: nil) == nil)
        var styles = model.styles
        styles[.body].superScript = true
        view.updateStyles(styles)
        select(power)
        session.setInlineStyle(.subScript, enabled: true)
        precondition(view.selectedInlineStyle.contains(.subScript) && !view.selectedInlineStyle.contains(.superScript), "Local script overrides the opposite inherited script")
        session.setInlineStyle(.subScript, enabled: false)
        precondition(view.selectedInlineStyle.intersection([.subScript, .superScript]).isEmpty, "Turning the local script off returns to the baseline")
        view.revertToStyle()
        precondition(view.selectedInlineStyle.contains(.superScript), "Revert restores the inherited script")
        select(NSRange(location: storage.length, length: 0))
        session.setInlineStyle(.subScript, enabled: true)
        view.insertText("3", replacementRange: view.selectedRange())
        precondition(MarkdownInlineStyle(storage.attributes(at: storage.length - 1, effectiveRange: nil)).contains(.subScript))
        window.close()
        print("PASS: exclusive toggles, inherited styles, revert, authored size, undo/redo, typing, zoom, save and Word export")
    }
}
