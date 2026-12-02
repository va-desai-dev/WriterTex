//
//  NodeShape.swift
//  PathModelApp
//
//  Created by Vedant A. Desai on 12/1/26.
//


import SwiftUI
import AppKit
import Observation

nonisolated enum NodeShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case observed // Rectangle
    case latent   // Ellipse
    case error    // Small Circle
    var id: String { rawValue }
}

/// How many arrowheads an edge carries. Headless connectors are common in research maps.
nonisolated enum ArrowHeads: String, CaseIterable, Identifiable, Sendable {
    case none, one, two
    var id: String { rawValue }
}

nonisolated enum EdgeType: String, CaseIterable, Identifiable, Codable, Sendable {
    case regression // Single-headed straight arrow
    case covariance // Double-headed curved arc
    case unicovariance // single-headed curved arc
    case biregression // two-headed straight arrow
    case line // headless straight connector
    case arc // headless curved connector
    var id: String { rawValue }

    /// Builds the edge type from its two independent traits (straight vs. curved, arrowhead count).
    init(isCurve: Bool, heads: ArrowHeads) {
        switch (isCurve, heads) {
            case (true, .two): self = .covariance
            case (true, .one): self = .unicovariance
            case (true, .none): self = .arc
            case (false, .two): self = .biregression
            case (false, .one): self = .regression
            case (false, .none): self = .line
        }
    }

    var heads: ArrowHeads {
        switch self {
            case .biregression, .covariance: .two
            case .unicovariance, .regression: .one
            case .line, .arc: .none
        }
    }
    var isCurve: Bool {
        switch self {
            case .unicovariance, .covariance, .arc: true
            case .biregression, .regression, .line: false
        }
    }
}

nonisolated struct PathNode: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var label: String
    var shape: NodeShape
    var column: ColumnReference? = nil
    var position: CGPoint
    var size: CGSize
    /// Optional overrides; nil draws the shape unfilled and the label in the page's body text color.
    var fillColorCode: String? = nil
    var textColorCode: String? = nil
    var borderWidth: CGFloat = 1.5
    var isBorderDashed: Bool = false
    
    init(id: UUID = UUID(), label: String, shape: NodeShape, position: CGPoint) {
        self.id = id
        self.label = label
        self.shape = shape
        self.position = position
        switch shape {
            case .observed: self.size = CGSize(width: 110, height: 50)
            case .latent:   self.size = CGSize(width: 120, height: 65)
            case .error:    self.size = CGSize(width: 36, height: 36)
        }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(label)
        hasher.combine(shape)
        hasher.combine(column)
        hasher.combine(position.x)
        hasher.combine(position.y)
        hasher.combine(size.width)
        hasher.combine(size.height)
        hasher.combine(fillColorCode)
        hasher.combine(textColorCode)
        hasher.combine(borderWidth)
        hasher.combine(isBorderDashed)
    }

    var frame: CGRect {
        CGRect(
            x: position.x - size.width / 2,
            y: position.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}

nonisolated struct PathEdge: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    let sourceID: UUID
    let targetID: UUID
    var type: EdgeType
    var estimateLabel: String // e.g., "0.45**" or "β1"
    var curveOffset: CGFloat = 60 // Used for covariance arcs
    var lineWidth: CGFloat = 1.5
    var isDashed: Bool = false
    /// Optional override for the line, arrowheads, and estimate label; nil uses the body text color.
    var strokeColorCode: String? = nil
}

struct PathGeometry {
    /// Calculates the intersection point on the border of a node from an external point.
    static func boundaryPoint(for node: PathNode, toward targetPoint: CGPoint) -> CGPoint {
        let center = node.position
        let dx = targetPoint.x - center.x
        let dy = targetPoint.y - center.y

        if dx == 0 && dy == 0 { return center }

        let rx = node.size.width / 2
        let ry = node.size.height / 2

        switch node.shape {
            case .observed:
                // Ray-rectangle intersection
                let scaleX = abs(dx) > 0 ? rx / abs(dx) : .infinity
                let scaleY = abs(dy) > 0 ? ry / abs(dy) : .infinity
                let scale = min(scaleX, scaleY)
                return CGPoint(x: center.x + dx * scale, y: center.y + dy * scale)

            case .latent, .error:
                // Ray-ellipse intersection
                let angle = atan2(dy, dx)
                return CGPoint(
                    x: center.x + rx * cos(angle),
                    y: center.y + ry * sin(angle)
                )
        }
    }

    /// The quadratic control point for a curved edge: offset perpendicular to the center line by `curveOffset`.
    /// Returns nil when the two nodes share a center.
    static func curveControl(for edge: PathEdge, source: PathNode, target: PathNode) -> CGPoint? {
        let dx = target.position.x - source.position.x
        let dy = target.position.y - source.position.y
        let length = hypot(dx, dy)
        guard length > 0 else { return nil }
        return CGPoint(
            x: (source.position.x + target.position.x) / 2 + (-dy / length) * edge.curveOffset,
            y: (source.position.y + target.position.y) / 2 + (dx / length) * edge.curveOffset
        )
    }

    /// Endpoints, optional curve control, and arrowhead angles for an edge. The canvas and the
    /// SVG export both draw from this so the two can't drift apart.
    struct EdgeLayout {
        let start: CGPoint
        let end: CGPoint
        /// Quadratic control point; nil for straight edges.
        let control: CGPoint?
        let startAngle: CGFloat
        let endAngle: CGFloat
    }

    static func edgeLayout(for edge: PathEdge, source: PathNode, target: PathNode) -> EdgeLayout? {
        if edge.type.isCurve {
            guard let control = curveControl(for: edge, source: source, target: target) else { return nil }
            let start = boundaryPoint(for: source, toward: control)
            let end = boundaryPoint(for: target, toward: control)
            // Heads follow the curve's tangent at each end.
            return EdgeLayout(
                start: start, end: end, control: control,
                startAngle: atan2(start.y - control.y, start.x - control.x),
                endAngle: atan2(end.y - control.y, end.x - control.x)
            )
        }
        let start = boundaryPoint(for: source, toward: target.position)
        let end = boundaryPoint(for: target, toward: source.position)
        return EdgeLayout(
            start: start, end: end, control: nil,
            startAngle: atan2(start.y - end.y, start.x - end.x),
            endAngle: atan2(end.y - start.y, end.x - start.x)
        )
    }

    /// Tip, left wing, and right wing of a triangular arrowhead pointing along an angle.
    static func arrowHeadPoints(at tip: CGPoint, angle: CGFloat, length: CGFloat = 10, width: CGFloat = 6) -> [CGPoint] {
        let backX = tip.x - length * cos(angle)
        let backY = tip.y - length * sin(angle)
        return [
            tip,
            CGPoint(x: backX - width * sin(angle), y: backY + width * cos(angle)),
            CGPoint(x: backX + width * sin(angle), y: backY - width * cos(angle))
        ]
    }

    /// Builds a standard triangular arrowhead path at the tip pointing along an angle.
    static func arrowHead(at tip: CGPoint, angle: CGFloat, length: CGFloat = 10, width: CGFloat = 6) -> Path {
        var path = Path()
        path.addLines(arrowHeadPoints(at: tip, angle: angle, length: length, width: width))
        path.closeSubpath()
        return path
    }
}

@Observable
class PathCanvasState {
    var nodes: [PathNode] = []
    var edges: [PathEdge] = []

    var activeVerticalGuides: [CGFloat] = []
    var activeHorizontalGuides: [CGFloat] = []


    var selectedNodeID: UUID?
    var activeConnectionStartID: UUID?
    var currentDragLocation: CGPoint?
    var pendingEdgeType: EdgeType = .regression

    var editingNodeID: UUID?
    var editingEdgeID: UUID?
    var selectedEdgeID: UUID?
    var panOffset: CGSize = .zero
    private(set) var viewportSize: CGSize = .zero
    private var homeOrigin: CGPoint = .zero

    private var diagramBounds: CGRect? {
        nodes.first.map { first in
            nodes.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        }
    }

    func resizeViewport(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        viewportSize = size
        constrainPan()
    }

    func pan(by delta: CGSize) {
        panOffset.width += delta.width
        panOffset.height += delta.height
        constrainPan()
    }

    func constrainPan() {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        guard let content = diagramBounds else {
            homeOrigin = .zero
            panOffset = .zero
            return
        }
        // Keep the home viewport fixed; only objects beyond its edges open more space.
        let home = CGRect(origin: homeOrigin, size: viewportSize)
        let margin: CGFloat = 64
        let minX = content.minX < home.minX ? content.minX - margin : home.minX
        let maxX = content.maxX > home.maxX ? content.maxX + margin : home.maxX
        let minY = content.minY < home.minY ? content.minY - margin : home.minY
        let maxY = content.maxY > home.maxY ? content.maxY + margin : home.maxY
        panOffset = CGSize(
            width: min(-minX, max(viewportSize.width - maxX, panOffset.width)),
            height: min(-minY, max(viewportSize.height - maxY, panOffset.height))
        )
    }

    func centerDiagram() {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        if let content = diagramBounds {
            homeOrigin = CGPoint(x: content.midX - viewportSize.width / 2,
                                 y: content.midY - viewportSize.height / 2)
        } else {
            homeOrigin = .zero
        }
        panOffset = CGSize(width: -homeOrigin.x, height: -homeOrigin.y)
    }

    func viewportPoint(from point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + panOffset.width, y: point.y + panOffset.height)
    }

    func canvasPoint(from point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - panOffset.width, y: point.y - panOffset.height)
    }

    /// Mutates the edge with this ID in place; does nothing if it no longer exists.
    func updateEdge(_ id: UUID, _ change: (inout PathEdge) -> Void) {
        guard let idx = edges.firstIndex(where: { $0.id == id }) else { return }
        change(&edges[idx])
    }

    func updateNode(_ id: UUID, _ change: (inout PathNode) -> Void) {
        guard let idx = nodes.firstIndex(where: { $0.id == id }) else { return }
        change(&nodes[idx])
    }

    func deleteSelection() {
        if let nodeID = selectedNodeID {
            nodes.removeAll { $0.id == nodeID }
            edges.removeAll { $0.sourceID == nodeID || $0.targetID == nodeID }
            selectedNodeID = nil
        } else if let edgeID = selectedEdgeID {
            edges.removeAll { $0.id == edgeID }
            selectedEdgeID = nil
        }
        constrainPan()
    }


    init() {
    }

    func edgeMidpoint(for edge: PathEdge) -> CGPoint {
        guard let source = nodes.first(where: { $0.id == edge.sourceID }),
              let target = nodes.first(where: { $0.id == edge.targetID }) else {
            return .zero
        }
        let start = PathGeometry.boundaryPoint(for: source, toward: target.position)
        let end = PathGeometry.boundaryPoint(for: target, toward: source.position)
        return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
    }


    func node(at point: CGPoint) -> PathNode? {
        // Iterate in reverse so top-most nodes hit first
        nodes.last { $0.frame.contains(point) }
    }
}

struct AppKitCanvasInteractionOverlay: NSViewRepresentable {
    var state: PathCanvasState
    // A value input makes SwiftUI update the native editor when the viewport changes.
    var panOffset: CGSize

    func makeNSView(context: Context) -> InteractionNSView {
        let view = InteractionNSView()
        view.state = state
        return view
    }

    func updateNSView(_ nsView: InteractionNSView, context: Context) {
        nsView.state = state
        nsView.updateTextEditorPosition()
    }

    final class InteractionNSView: NSView, NSTextViewDelegate {
        var state: PathCanvasState?
        private var dragOffset: CGSize = .zero
        private var isLinkingMode = false
        private var activeTextView: NSTextView?
        private var textEditorAnchor: CGPoint?
        private var commitHandler: ((String) -> Void)?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        private var activeResizeHandle: ResizeHandle?
        private var resizeStartFrame: CGRect = .zero
        private var resizeStartLocation: CGPoint = .zero

        private var wasSnappedX = false
        private var wasSnappedY = false

        private func triggerAlignmentHaptic() {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }


        // MARK: - Inline Keynote-Style Text Editor

        func beginEditing(
            text: String,
            inside rect: CGRect,
            font: NSFont = .systemFont(ofSize: 12),
            onCommit: @escaping (String) -> Void
        ) {
            commitCurrentEdit()

            let textView = NSTextView(frame: rect)
            let lineHeight = ceil(font.ascender - font.descender + font.leading)
            let verticalInset = max(0, (rect.height - lineHeight) / 2)

            textView.string = text
            textView.drawsBackground = true
            textView.backgroundColor = .clear
            textView.isRichText = false
            textView.alignment = .center
            textView.font = font
            textView.textColor = .black
            textView.textContainer?.lineFragmentPadding = 0

            textView.isHorizontallyResizable = false
            textView.isVerticallyResizable = true
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.containerSize = CGSize(width: rect.width, height: .greatestFiniteMagnitude)
            textView.textContainerInset = NSSize(width: 4, height: verticalInset)

            addSubview(textView)
            activeTextView = textView
            textEditorAnchor = CGPoint(x: rect.midX, y: rect.midY)
            updateTextEditorPosition()
            commitHandler = onCommit
            window?.makeFirstResponder(textView)
            textView.selectAll(nil)
            textView.delegate = self
        }

        func commitCurrentEdit() {
            guard let textView = activeTextView else { return }
            let finalString = textView.string
            let handler = commitHandler

            activeTextView = nil
            commitHandler = nil
            textEditorAnchor = nil
            state?.editingEdgeID = nil
            state?.editingNodeID = nil   // <--- Add this line so Canvas hides the old node label

            textView.removeFromSuperview()
            handler?(finalString)
            window?.makeFirstResponder(self)
        }

        func cancelCurrentEdit() {
            guard let textView = activeTextView else { return }
            activeTextView = nil
            commitHandler = nil
            textEditorAnchor = nil
            state?.editingEdgeID = nil
            state?.editingNodeID = nil   // <--- Add this line so Canvas hides the old node label


            textView.removeFromSuperview()
            window?.makeFirstResponder(self)
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = activeTextView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }

            layoutManager.ensureLayout(for: textContainer)
            let usedHeight = layoutManager.usedRect(for: textContainer).height + 8
            textView.frame.size.height = usedHeight
            updateTextEditorPosition()
        }

        func updateTextEditorPosition() {
            guard let state, let textView = activeTextView, let textEditorAnchor else { return }
            let center = state.viewportPoint(from: textEditorAnchor)
            textView.setFrameOrigin(CGPoint(
                x: center.x - textView.frame.width / 2,
                y: center.y - textView.frame.height / 2
            ))
        }

        func textDidEndEditing(_ notification: Notification) {
            commitCurrentEdit()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(insertNewline(_:)) {
                if NSEvent.modifierFlags.contains(.shift) { return false }
                commitCurrentEdit()
                return true
            }
            if commandSelector == #selector(cancelOperation(_:)) {
                cancelCurrentEdit()
                return true
            }
            return false
        }

        // MARK: - Mouse Events

        override func mouseDown(with event: NSEvent) {
            if activeTextView != nil {
                commitCurrentEdit()
            }
            window?.makeFirstResponder(self)
            guard let state else { return }
            let location = canvasLocation(from: event)


            // 1. Double-click to edit node or edge label
            if event.clickCount == 2 {
                if let hitNode = state.node(at: location) {
                    let nodeID = hitNode.id
                    state.selectedNodeID = nodeID
                    state.selectedEdgeID = nil
                    guard hitNode.column == nil else { return }
                    state.editingNodeID = nodeID

                    let editWidth = max(60, hitNode.size.width - 16)
                    let boxHeight: CGFloat = 28

                    let editRect = CGRect(
                        x: hitNode.position.x - (hitNode.size.width / 2) + 8,
                        y: hitNode.position.y - (boxHeight / 2),
                        width: editWidth,
                        height: boxHeight
                    )
                    beginEditing(text: hitNode.label, inside: editRect) { [weak self] newText in
                        guard let self, let state = self.state,
                              let idx = state.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
                        state.nodes[idx].label = newText
                    }
                    return
                } else if let hitEdge = state.edge(near: location) {
                    let edgeID = hitEdge.id
                    state.selectedEdgeID = edgeID
                    state.selectedNodeID = nil
                    guard !state.nodes.contains(where: { $0.column != nil }) else { return }
                    state.editingEdgeID = edgeID

                    let pos = state.labelPosition(for: hitEdge) ?? state.edgeMidpoint(for: hitEdge)
                    let edgeRect = CGRect(x: pos.x - 45, y: pos.y - 11, width: 90, height: 22)
                    beginEditing(
                        text: hitEdge.estimateLabel,
                        inside: edgeRect,
                        font: .monospacedSystemFont(ofSize: 11, weight: .regular)
                    ) { [weak self] newText in
                        guard let self, let state = self.state,
                              let idx = state.edges.firstIndex(where: { $0.id == edgeID }) else { return }
                        state.edges[idx].estimateLabel = newText
                    }
                    return
                }
            }

            state.editingNodeID = nil
            state.editingEdgeID = nil
            activeResizeHandle = nil
            isLinkingMode = false

            // 2. Resize handles of the selected node win over the node body, since each
            //    handle straddles the frame edge and its inner half would otherwise start a move.
            if let selectedID = state.selectedNodeID,
               let selectedNode = state.nodes.first(where: { $0.id == selectedID }),
               let handle = selectedNode.resizeHandle(at: location) {
                activeResizeHandle = handle
                resizeStartFrame = selectedNode.frame
                resizeStartLocation = location
                return
            }

            // 3. Single-click node to select/drag or Option-drag to link
            if let hitNode = state.node(at: location) {
                state.selectedNodeID = hitNode.id
                state.selectedEdgeID = nil

                if event.modifierFlags.contains(.option) || NSEvent.modifierFlags.contains(.option) {
                    triggerAlignmentHaptic()
                    isLinkingMode = true
                    state.activeConnectionStartID = hitNode.id
                    state.currentDragLocation = location
                } else {
                    isLinkingMode = false
                    dragOffset = CGSize(
                        width: location.x - hitNode.position.x,
                        height: location.y - hitNode.position.y
                    )
                }
            } else if let hitEdge = state.edge(near: location) {
                // 4. Single-click edge label area to select the path
                state.selectedNodeID = nil
                state.selectedEdgeID = hitEdge.id
            } else {
                state.selectedNodeID = nil
                state.selectedEdgeID = nil
            }
        }

        override func keyDown(with event: NSEvent) {
            guard let state else {
                super.keyDown(with: event)
                return
            }
            // Key code 51 = Backspace (⌫), Key code 117 = Forward Delete (⌦)
            if event.keyCode == 51 || event.keyCode == 117 {
                state.deleteSelection()
            } else {
                super.keyDown(with: event)
            }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let state else { return }
            let location = canvasLocation(from: event)

            if let handle = activeResizeHandle,
               let selectedID = state.selectedNodeID,
               let idx = state.nodes.firstIndex(where: { $0.id == selectedID }) {
                let snapThreshold: CGFloat = 6.0
                // Work from the frame captured at mouse-down plus the cursor's travel, so the
                // grab offset within the handle never causes a jump and untouched edges stay put.
                let start = resizeStartFrame
                var minX = start.minX
                var maxX = start.maxX
                var minY = start.minY
                var maxY = start.maxY
                var didSnapResizeX = false
                var didSnapResizeY = false

                let minWidth: CGFloat = 44
                let minHeight: CGFloat = 32
                let grid: CGFloat = 10
                let snapToGrid = !(event.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.command))

                // Snap the travel (not the absolute position) so off-grid nodes resize in clean steps.
                var deltaX = location.x - resizeStartLocation.x
                var deltaY = location.y - resizeStartLocation.y
                if snapToGrid {
                    deltaX = (deltaX / grid).rounded() * grid
                    deltaY = (deltaY / grid).rounded() * grid
                }

                switch handle {
                    case .left, .topLeft, .bottomLeft:
                        minX = min(start.minX + deltaX, maxX - minWidth)
                    case .right, .topRight, .bottomRight:
                        maxX = max(start.maxX + deltaX, minX + minWidth)
                    case .top, .bottom:
                        break
                }

                switch handle {
                    case .top, .topLeft, .topRight:
                        minY = min(start.minY + deltaY, maxY - minHeight)
                    case .bottom, .bottomLeft, .bottomRight:
                        maxY = max(start.maxY + deltaY, minY + minHeight)
                    case .left, .right:
                        break
                }
                // Right BEFORE `let newWidth = maxX - minX` (around line 454):
                for other in state.nodes where other.id != selectedID {
                    let otherMinX = other.position.x - other.size.width / 2
                    let otherMaxX = other.position.x + other.size.width / 2
                    let otherMinY = other.position.y - other.size.height / 2
                    let otherMaxY = other.position.y + other.size.height / 2
                    let xTargets = [otherMinX, other.position.x, otherMaxX]
                    let yTargets = [otherMinY, other.position.y, otherMaxY]

                    // Inside your `for other in state.nodes` loop:
                    if [.left, .topLeft, .bottomLeft].contains(handle),
                       let snap = xTargets.first(where: { abs(minX - $0) <= snapThreshold }) {
                        minX = min(snap, maxX - minWidth)
                        didSnapResizeX = true
                    }
                    if [.right, .topRight, .bottomRight].contains(handle),
                       let snap = xTargets.first(where: { abs(maxX - $0) <= snapThreshold }) {
                        maxX = max(snap, minX + minWidth)
                        didSnapResizeX = true
                    }
                    if [.top, .topLeft, .topRight].contains(handle),
                       let snap = yTargets.first(where: { abs(minY - $0) <= snapThreshold }) {
                        minY = min(snap, maxY - minHeight)
                        didSnapResizeY = true
                    }
                    if [.bottom, .bottomLeft, .bottomRight].contains(handle),
                       let snap = yTargets.first(where: { abs(maxY - $0) <= snapThreshold }) {
                        maxY = max(snap, minY + minHeight)
                        didSnapResizeY = true
                    }
                }

                // Snap to 1:1 circle/square when width and height are within 5pt
                if abs((maxX - minX) - (maxY - minY)) <= 5.0 {
                    let side = max(maxX - minX, maxY - minY)
                    if [.left, .topLeft, .bottomLeft].contains(handle) { minX = maxX - side }
                    else if [.right, .topRight, .bottomRight].contains(handle) { maxX = minX + side }
                    if [.top, .topLeft, .topRight].contains(handle) { minY = maxY - side }
                    else if [.bottom, .bottomLeft, .bottomRight].contains(handle) { maxY = minY + side }
                    didSnapResizeX = true
                    didSnapResizeY = true
                }
                if (didSnapResizeX && !wasSnappedX) || (didSnapResizeY && !wasSnappedY) {
                    triggerAlignmentHaptic()
                }
                wasSnappedX = didSnapResizeX
                wasSnappedY = didSnapResizeY

                let newWidth = maxX - minX
                let newHeight = maxY - minY
                state.nodes[idx].size = CGSize(width: newWidth, height: newHeight)
                state.nodes[idx].position = CGPoint(x: minX + newWidth / 2, y: minY + newHeight / 2)
                return
            }

            if isLinkingMode {
                state.currentDragLocation = location
            } else if let selectedID = state.selectedNodeID,
                      let idx = state.nodes.firstIndex(where: { $0.id == selectedID }) {
                let rawX = location.x - dragOffset.width
                let rawY = location.y - dragOffset.height

                // Hold Command (⌘) to temporarily disable snapping
                if event.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.command) {
                    state.nodes[idx].position = CGPoint(x: rawX, y: rawY)
                    state.activeVerticalGuides = []
                    state.activeHorizontalGuides = []
                    return
                }

                let draggedSize = state.nodes[idx].size
                let snapThreshold: CGFloat = 6.0
                let gridSpacing: CGFloat = 10.0

                var snappedX = rawX
                var snappedY = rawY
                var vGuides: [CGFloat] = []
                var hGuides: [CGFloat] = []


                // Check alignment against all other nodes (centers + edges)
                for other in state.nodes where other.id != selectedID {
                    let xAnchors: [(dragOffset: CGFloat, target: CGFloat)] = [
                        (0, other.position.x),                                          // Center X
                        (-draggedSize.width / 2, other.position.x - other.size.width / 2), // Left edge
                        (draggedSize.width / 2, other.position.x + other.size.width / 2)   // Right edge
                    ]
                    for anchor in xAnchors {
                        let candidateCenter = anchor.target - anchor.dragOffset
                        if abs(rawX - candidateCenter) <= snapThreshold {
                            snappedX = candidateCenter
                            vGuides = [anchor.target]
                            break
                        }
                    }

                    let yAnchors: [(dragOffset: CGFloat, target: CGFloat)] = [
                        (0, other.position.y),                                            // Center Y
                        (-draggedSize.height / 2, other.position.y - other.size.height / 2), // Top edge
                        (draggedSize.height / 2, other.position.y + other.size.height / 2)   // Bottom edge
                    ]
                    for anchor in yAnchors {
                        let candidateCenter = anchor.target - anchor.dragOffset
                        if abs(rawY - candidateCenter) <= snapThreshold {
                            snappedY = candidateCenter
                            hGuides = [anchor.target]
                            break
                        }
                    }
                }

                // Fall back to subtle 10pt grid snap when not aligned to another node
                if vGuides.isEmpty {
                    snappedX = (rawX / gridSpacing).rounded() * gridSpacing
                }
                if hGuides.isEmpty {
                    snappedY = (rawY / gridSpacing).rounded() * gridSpacing
                }

                let isSnappedX = !vGuides.isEmpty
                let isSnappedY = !hGuides.isEmpty

                if (isSnappedX && !wasSnappedX) || (isSnappedY && !wasSnappedY) {
                    triggerAlignmentHaptic()
                }

                wasSnappedX = isSnappedX
                wasSnappedY = isSnappedY

                state.nodes[idx].position = CGPoint(x: snappedX, y: snappedY)
                state.activeVerticalGuides = vGuides
                state.activeHorizontalGuides = hGuides
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard let state else { return }
            let location = canvasLocation(from: event)

            if isLinkingMode,
               let startID = state.activeConnectionStartID,
               let targetNode = state.node(at: location),
               startID != targetNode.id {
                let newEdge = PathEdge(
                    sourceID: startID,
                    targetID: targetNode.id,
                    type: state.pendingEdgeType,
                    estimateLabel: ""
                )
                state.edges.append(newEdge)
            }

            isLinkingMode = false
            activeResizeHandle = nil
            state.activeConnectionStartID = nil
            state.currentDragLocation = nil
            state.activeVerticalGuides = []
            state.activeHorizontalGuides = []
            state.constrainPan()
        }
        override func scrollWheel(with event: NSEvent) {
            guard let state else { return }
            state.pan(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
        }
        private func canvasLocation(from event: NSEvent) -> CGPoint {
            let raw = convert(event.locationInWindow, from: nil)
            return state?.canvasPoint(from: raw) ?? raw
        }
    }
}

