import AppKit
import SwiftUI
@testable import WriterTex

@main struct PathCanvasChecks {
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

    @MainActor static func interaction(in view: NSView) -> AppKitCanvasInteractionOverlay.InteractionNSView? {
        if let view = view as? AppKitCanvasInteractionOverlay.InteractionNSView { return view }
        return view.subviews.lazy.compactMap { interaction(in: $0) }.first
    }

    @MainActor static func run() async {
        let bounded = PathCanvasState()
        bounded.resizeViewport(to: CGSize(width: 800, height: 600))
        bounded.pan(by: CGSize(width: 10000, height: -10000))
        precondition(bounded.panOffset == .zero, "An empty canvas must not scroll")
        let inside = PathNode(label: "Inside", shape: .observed, position: CGPoint(x: 200, y: 200))
        bounded.nodes = [inside]
        bounded.pan(by: CGSize(width: -10000, height: 10000))
        precondition(bounded.panOffset == .zero, "Shapes inside the home viewport must not unlock scrolling")

        let outside = PathNode(label: "Outside", shape: .observed, position: CGPoint(x: 1000, y: 800))
        bounded.nodes.append(outside)
        bounded.pan(by: CGSize(width: -10000, height: -10000))
        precondition(bounded.panOffset == CGSize(width: 800 - outside.frame.maxX - 64,
                                                height: 600 - outside.frame.maxY - 64),
                     "Scrolling must stop just beyond the last shape")
        bounded.pan(by: CGSize(width: 10000, height: 10000))
        precondition(bounded.panOffset == .zero, "Expansion to the right/bottom must not unlock empty space to the left/top")
        let negative = PathNode(label: "Negative", shape: .observed, position: CGPoint(x: -200, y: -300))
        bounded.nodes.append(negative)
        bounded.pan(by: CGSize(width: 10000, height: 10000))
        precondition(bounded.panOffset == CGSize(width: -negative.frame.minX + 64,
                                                height: -negative.frame.minY + 64),
                     "Shapes beyond the left/top edges must also remain reachable")
        bounded.selectedNodeID = negative.id
        bounded.deleteSelection()
        precondition(bounded.panOffset == .zero, "Deleting an outlier must remove its extra scroll space")
        bounded.selectedNodeID = outside.id
        bounded.deleteSelection()
        bounded.centerDiagram()
        precondition(bounded.viewportPoint(from: inside.position) == CGPoint(x: 400, y: 300),
                     "Center Diagram must center a small drawing without moving its model coordinates")
        let centeredOffset = bounded.panOffset
        bounded.pan(by: CGSize(width: 10000, height: -10000))
        precondition(bounded.panOffset == centeredOffset, "Centering must establish a new bounded home viewport")
        bounded.resizeViewport(to: CGSize(width: 1000, height: 800))
        bounded.centerDiagram()
        precondition(bounded.viewportPoint(from: inside.position) == CGPoint(x: 500, y: 400))
        bounded.selectedNodeID = inside.id
        bounded.deleteSelection()
        precondition(bounded.panOffset == .zero && bounded.nodes.isEmpty)
        print("PASS: Empty/in-bounds canvases stay fixed; outliers expand each edge; deletion, resize, and centering reset scroll limits")

        let window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 900, height: 650),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PathDiagramEditorView(canInsertFigure: false, onInsertFigure: { _ in false }))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(150))
        guard let view = interaction(in: host), let state = view.state else {
            fatalError("Diagram interaction view did not mount")
        }

        func mouse(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1,
                   flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil),
                              modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                              context: nil, eventNumber: 1, clickCount: clicks, pressure: 1)!
        }
        func assertEditor(at center: CGPoint) -> NSTextView {
            guard let editor = view.subviews.compactMap({ $0 as? NSTextView }).first else {
                fatalError("Double-click must open the native label editor")
            }
            precondition(abs(editor.frame.midX - center.x) < 0.5 && abs(editor.frame.midY - center.y) < 0.5,
                         "Label editor must remain centered on the displayed label: \(editor.frame), expected \(center)")
            return editor
        }
        func snapshot(_ name: String) {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "/tmp/writertex-canvas-\(name).png"))
        }

        for offset in [CGSize.zero, CGSize(width: 125, height: 85), CGSize(width: -900, height: -700)] {
            state.panOffset = offset
            let first = PathNode(label: "Factor", shape: .latent,
                                 position: CGPoint(x: 240 - offset.width, y: 220 - offset.height))
            let second = PathNode(label: "Outcome", shape: .observed,
                                  position: CGPoint(x: 540 - offset.width, y: 220 - offset.height))
            // Outlying objects open enough scroll space to exercise each offset.
            state.nodes = [first, second,
                           PathNode(label: "Extent", shape: .error, position: CGPoint(x: -2000, y: -2000)),
                           PathNode(label: "Extent", shape: .error, position: CGPoint(x: 2500, y: 2500))]
            state.edges = []
            state.selectedNodeID = nil
            state.selectedEdgeID = nil
            try? await Task.sleep(for: .milliseconds(80))

            if offset.width < 0 {
                view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 220)))
                try? await Task.sleep(for: .milliseconds(100))
                snapshot("node-toolbar")
            }

            view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 220), clicks: 2))
            precondition(state.editingNodeID == first.id)
            let editor = assertEditor(at: CGPoint(x: 240, y: 220))
            editor.string = "A multiline\nlabel"
            view.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
            _ = assertEditor(at: CGPoint(x: 240, y: 220))

            let scroll = NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                                wheelCount: 2, wheel1: 35, wheel2: -45, wheel3: 0)!)!
            view.scrollWheel(with: scroll)
            try? await Task.sleep(for: .milliseconds(100))
            let scrolledCenter = CGPoint(x: 240 + scroll.scrollingDeltaX, y: 220 + scroll.scrollingDeltaY)
            _ = assertEditor(at: scrolledCenter)
            precondition(editor.string == "A multiline\nlabel" && state.editingNodeID == first.id,
                         "Scrolling must preserve the current edit")
            if offset.width < 0 { snapshot("label-editor") }

            // A state-driven pan must also update the mounted NSView, without a wheel event.
            state.panOffset = offset
            try? await Task.sleep(for: .milliseconds(80))
            _ = assertEditor(at: CGPoint(x: 240, y: 220))
            view.commitCurrentEdit()
            precondition(state.nodes[0].label == "A multiline\nlabel" && state.editingNodeID == nil)

            view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 220)))
            view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 270, y: 250), flags: .command))
            view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 270, y: 250)))
            precondition(state.nodes[0].position == CGPoint(x: first.position.x + 30, y: first.position.y + 30),
                         "Dragging after panning must move the node by the cursor's travel")

            view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 330, y: 250)))
            view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 350, y: 250), flags: .command))
            view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 350, y: 250)))
            precondition(state.nodes[0].size.width == 140, "Resize handles must hit their displayed positions")

            view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 280, y: 250), flags: .option))
            view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 540, y: 220), flags: .option))
            view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 540, y: 220), flags: .option))
            precondition(state.edges.count == 1 && state.edges[0].sourceID == first.id && state.edges[0].targetID == second.id,
                         "Connections must use canvas coordinates after panning")

            let label = state.labelPosition(for: state.edges[0])!
            let displayedLabel = CGPoint(x: label.x + offset.width, y: label.y + offset.height)
            view.mouseDown(with: mouse(.leftMouseDown, displayedLabel, clicks: 2))
            precondition(state.editingEdgeID == state.edges[0].id)
            let edgeEditor = assertEditor(at: displayedLabel)
            let originalEdgeLabel = state.edges[0].estimateLabel
            edgeEditor.string = "0.75"
            view.scrollWheel(with: scroll)
            try? await Task.sleep(for: .milliseconds(100))
            _ = assertEditor(at: CGPoint(x: displayedLabel.x + scroll.scrollingDeltaX,
                                        y: displayedLabel.y + scroll.scrollingDeltaY))
            view.cancelCurrentEdit()
            precondition(state.edges[0].estimateLabel == originalEdgeLabel && state.editingEdgeID == nil,
                         "Cancelling a scrolled edge edit must preserve its label")
        }
        try? await Task.sleep(for: .milliseconds(100))
        snapshot("edge-toolbar")
        print("PASS: Node and edge editing follow positive and negative pans; multiline edits, commit/cancel, drag, resize, and connections stay aligned")
        window.close()
    }
}
