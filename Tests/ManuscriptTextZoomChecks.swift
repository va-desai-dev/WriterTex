import AppKit
import SwiftUI
@testable import WriterTex

@main struct ManuscriptTextZoomChecks {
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
        let model = FileBrowserModel(), session = EditorSession()
        let source = NSMutableAttributedString(attributedString: manuscript("# Heading\nBody **bold** and `code` with ==highlight==.\n\n" + String(repeating: "Reading text wraps within fixed margins. ", count: 30)))
        let document = MarkdownRichText(baseURL: nil, style: .editor(.screen))
        let image = NSImage(size: NSSize(width: 120, height: 80))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 120, height: 80).fill()
        image.unlockFocus()
        source.append(document.figure(image: image, alt: "Figure", source: "figure.png", width: 120))
        model.hostDocument(try! ManuscriptDocument.encode(source), at: nil)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 950, height: 650), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Fixture(model: model, session: session))
        window.makeKeyAndOrderFront(nil)
        await settle()
        let view = session.findTextView as! MarkdownRichTextView
        let storage = view.textStorage!, layout = view.layoutManager!, container = view.textContainer!
        func select(_ needle: String) { view.setSelectedRange((view.string as NSString).range(of: needle)); session.updateFormattingState(from: view) }
        func size(_ needle: String) -> CGFloat {
            (storage.attribute(.font, at: (view.string as NSString).range(of: needle).location, effectiveRange: nil) as! NSFont).pointSize
        }
        let normal = ManuscriptDocument.unscaled(storage)
        let baselineBody = size("Body"), baselineCode = size("code")
        let attachment = storage.attribute(.attachment, at: storage.length - 2, effectiveRange: nil) as! NSTextAttachment
        let figureBounds = attachment.bounds
        select("Body")
        let selection = view.selectedRange()
        let undo = view.undoManager!.canUndo
        for scale: CGFloat in [2, 0.5, 3, 1.2, 1] {
            session.setTextZoom(scale)
            await settle()
            layout.ensureLayout(for: container)
            precondition(abs(size("Body") - baselineBody * scale) < 0.01)
            precondition(abs(size("code") - baselineCode * scale) < 0.01)
            precondition(view.frame.width == 612 && view.bounds.width == 612 && container.containerSize.width == 468)
            precondition(view.textContainerInset.width == 72 && attachment.bounds == figureBounds,
                         "Accessibility zoom changes neither margins nor figures")
            precondition(view.selectedRange() == selection && session.selectedFontSize == baselineBody)
            precondition(!model.hasUnsavedChanges && view.undoManager!.canUndo == undo, "Zoom is not a document edit")
            let canonical = ManuscriptDocument.unscaled(storage)
            precondition(canonical.isEqual(to: normal), "Canonical formatting is unchanged")
        }
        let pane = view.enclosingScrollView!.superview as! EditorScrollContainer
        let recognizers = pane.gestureRecognizers.compactMap { $0 as? NSMagnificationGestureRecognizer }
        precondition(recognizers.count == 1 && recognizers[0].delaysMagnificationEvents,
                     "One recognizer owns pinch events without forwarding duplicate raw events")
        func pinch(_ state: NSGestureRecognizer.State, _ delta: CGFloat) {
            pane.onTextPinch?(state, delta)
            precondition(session.textZoom == view.textZoomScale, "Pinch and slider share the same scale")
            precondition(view.enclosingScrollView!.magnification == 1.25)
        }
        session.setTextZoom(1.2)
        pinch(.began, 0)
        pinch(.changed, 0.25)
        precondition(session.textZoom == 1.5, "Pinch snaps at milestones")
        pinch(.changed, 0.5)
        precondition(abs(session.textZoom - 1.8) < 0.001, "Cumulative deltas use the gesture's initial scale")
        pinch(.ended, 0.75)
        precondition(abs(session.textZoom - 2.1) < 0.001, "The final gesture value is applied")
        pinch(.began, 0)
        pinch(.changed, -0.5)
        let cancelled = session.textZoom
        pinch(.cancelled, 0)
        pinch(.changed, 0.8)
        precondition(session.textZoom == cancelled, "Cancelled gestures cannot reuse a stale baseline")
        session.setTextZoom(1.5)
        pinch(.began, 0)
        pinch(.ended, 0.34)
        precondition(session.textZoom == 2, "A new gesture starts from the slider's latest scale")
        pinch(.began, 0)
        pinch(.ended, 10)
        precondition(session.textZoom == 3)
        pinch(.began, 0)
        pinch(.ended, -0.99)
        precondition(session.textZoom == 0.5)
        precondition(ManuscriptDocument.unscaled(storage).isEqual(to: normal))
        precondition(!model.hasUnsavedChanges && view.undoManager!.canUndo == undo)
        precondition(view.selectedRange() == selection && attachment.bounds == figureBounds)
        print("PASS: single pinch route, cumulative scale, final delta, cancellation, snapping, bounds and slider synchronization")
        session.setTextZoom(2)
        let encoded = try! ManuscriptDocument.encode(storage)
        let reopened = try! ManuscriptDocument.decode(encoded, using: document)
        let body = (reopened.string as NSString).range(of: "Body").location
        precondition((reopened.attribute(.font, at: body, effectiveRange: nil) as! NSFont).pointSize == baselineBody)
        let pb = NSPasteboard.withUniqueName()
        pb.declareTypes([.rtf], owner: nil)
        precondition(view.writeSelection(to: pb, type: .rtf))
        let copied = try! NSAttributedString(data: pb.data(forType: .rtf)!, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        precondition((copied.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize == baselineBody)
        var settings = ManuscriptManual.apa.settings
        settings.style.keepsEditorFonts = true
        let exported = ManuscriptPDF.manuscriptText(storage, baseURL: nil, style: .export(settings.style), settings: settings, citations: nil).text
        precondition((exported.attribute(.font, at: body, effectiveRange: nil) as! NSFont).pointSize == 12,
                     "Export uses authored/prescribed sizes rather than accessibility scale")
        view.setFontSize(18)
        precondition(size("Body") == 36 && view.selectedFontSize == 18)
        session.setTextZoom(3)
        view.undoManager!.undo()
        await settle()
        precondition(size("Body") == baselineBody * 3, "Undo reapplies the current display scale")
        select("Heading")
        view.setSelectedRange(NSRange(location: NSMaxRange(view.selectedRange()), length: 0))
        view.insertNewline(nil)
        view.insertText("New body", replacementRange: view.selectedRange())
        precondition(size("New body") == baselineBody * 3, "New paragraphs inherit accessibility scaling")
        session.setTextZoom(.nan)
        precondition(session.textZoom == 3 && view.textZoomScale == 3)
        model.setPageColors(PageColors(page: "#FFF4D6FF"), undoManager: nil)
        await settle()
        precondition(view.textZoomScale == 3 && size("New body") == baselineBody * 3, "Page color changes preserve reading scale")
        model.hostDocument(try! ManuscriptDocument.encode(manuscript("Reopened text")), at: nil)
        await settle()
        precondition(view.textZoomScale == 3 && size("Reopened") == baselineBody * 3, "Reloading content preserves the editor's reading scale")
        view.layoutManager!.ensureLayout(for: container)
        precondition((view.enclosingScrollView!.documentView as! PageCanvasView).frame.height >= view.frame.maxY)
        window.close()
        print("PASS: text-only scaling, fixed geometry/figures, no dirty/undo changes, canonical save/copy/export, formatting and typing")
    }
}
