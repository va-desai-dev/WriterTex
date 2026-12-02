import SwiftUI
import UniformTypeIdentifiers

extension PathCanvasState {
    func labelPosition(for edge: PathEdge) -> CGPoint? {
        guard let source = nodes.first(where: { $0.id == edge.sourceID }),
              let target = nodes.first(where: { $0.id == edge.targetID }) else { return nil }

        if !edge.type.isCurve {
            let start = PathGeometry.boundaryPoint(for: source, toward: target.position)
            let end = PathGeometry.boundaryPoint(for: target, toward: source.position)
            return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 10)
        } else {
            guard let control = PathGeometry.curveControl(for: edge, source: source, target: target) else { return nil }
            let start = PathGeometry.boundaryPoint(for: source, toward: control)
            let end = PathGeometry.boundaryPoint(for: target, toward: control)

            let curveMidX = 0.25 * start.x + 0.5 * control.x + 0.25 * end.x
            let curveMidY = 0.25 * start.y + 0.5 * control.y + 0.25 * end.y
            return CGPoint(x: curveMidX, y: curveMidY - 10)
        }
    }

    func edge(near point: CGPoint, tolerance: CGFloat = 14.0) -> PathEdge? {
        for edge in edges.reversed() {
            guard let source = nodes.first(where: { $0.id == edge.sourceID }),
                  let target = nodes.first(where: { $0.id == edge.targetID }) else { continue }
            // 1. Check label area first so clicking the number always hits
            if let labelPos = labelPosition(for: edge) {
                let labelRect = CGRect(x: labelPos.x - 32, y: labelPos.y - 14, width: 64, height: 28)
                if labelRect.contains(point) {
                    return edge
                }
            }

            // 2. Build the exact path (straight or curved) and thicken it for hit-testing
            var path = Path()
            if edge.type.isCurve, let control = PathGeometry.curveControl(for: edge, source: source, target: target) {
                // Same control point the canvas draws with, so the hit zone follows the visible arc.
                path.move(to: PathGeometry.boundaryPoint(for: source, toward: control))
                path.addQuadCurve(to: PathGeometry.boundaryPoint(for: target, toward: control), control: control)
            } else {
                path.move(to: PathGeometry.boundaryPoint(for: source, toward: target.position))
                path.addLine(to: PathGeometry.boundaryPoint(for: target, toward: source.position))
            }

            let hitZone = path.cgPath.copy(
                strokingWithWidth: tolerance,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 1
            )
            if hitZone.contains(point) {
                return edge
            }
        }
        return nil
    }

}


struct PathDiagramEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var state = PathCanvasState()
    var canInsertFigure = true
    var observedVariables: [ColumnReference]? = nil
    var onAddVariable: ((ColumnReference) -> Void)? = nil
    var onRun: (() -> Void)? = nil
    let onInsertFigure: (NSImage) -> Bool


    var body: some View {
            canvas
            .safeAreaBarOrInset(edge: .top) {
                PaneBar(edge: .top, showsDivider: false) {
                    toolContent
                }
                .background(AppTheme.shared.paneBackground)
            }
            .safeAreaBarOrInset(edge: .bottom) {
                PaneBar(edge: .bottom, showsDivider: false) {
                    HStack {
                        Text("Hold ⌥ + Drag to connect")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                            .buttonStyle(.glassButton)
                            .keyboardShortcut(.cancelAction)
                        Button(onRun == nil ? String(localized: "Insert Figure") : String(localized: "Run"), systemImage: onRun == nil ? "plus" : "play.fill") {
                            if let onRun {
                                onRun()
                            } else {
                                guard let image = state.figureImage(), onInsertFigure(image) else { return }
                                dismiss()
                            }
                        }
                        .buttonStyle(.glassButton)
                        .disabled(onRun == nil ? (!canInsertFigure || state.nodes.isEmpty) : state.edges.isEmpty)
                        .help(onRun == nil ? String(localized: "Insert the path model into the manuscript") : String(localized: "Estimate direct, indirect, and total effects"))
                    }
                    .padding(10)
                }
                .background(AppTheme.shared.paneBackground)
            }
            .hardScrollEdge(for: .top)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .frame(minWidth: 700, minHeight: 500)
    }

    private var canvas: some View {
            ZStack {
                PathDiagramCanvas(state: state)
                AppKitCanvasInteractionOverlay(state: state, panOffset: state.panOffset)
                // Toolbar actions and color bindings look the selection up by ID at call
                // time; a captured array index goes stale (and traps) once Delete removes it.
                if state.editingEdgeID == nil,
                   let edgeID = state.selectedEdgeID,
                   let edge = state.edges.first(where: { $0.id == edgeID }),
                   let anchor = state.labelPosition(for: edge) {
                    let viewportAnchor = state.viewportPoint(from: anchor)

                    EdgeFloatingToolbar(
                        edgeType: edge.type,
                        isCurved: {
                            state.updateEdge(edgeID) { $0.type = EdgeType(isCurve: !$0.type.isCurve, heads: $0.type.heads) }
                        },
                        onChangeHeads: { heads in
                            state.updateEdge(edgeID) { $0.type = EdgeType(isCurve: $0.type.isCurve, heads: heads) }
                        },
                        onFlipDirection: {
                            guard let idx = state.edges.firstIndex(where: { $0.id == edgeID }) else { return }
                            let current = state.edges[idx]
                            let flipped = PathEdge(
                                sourceID: current.targetID,
                                targetID: current.sourceID,
                                type: current.type,
                                estimateLabel: current.estimateLabel,
                                curveOffset: current.curveOffset,
                                lineWidth: current.lineWidth,
                                isDashed: current.isDashed,
                                strokeColorCode: current.strokeColorCode
                            )
                            state.edges[idx] = flipped
                            // The rebuilt edge has a new ID; keep it selected.
                            state.selectedEdgeID = flipped.id
                        },
                        onDelete: { state.deleteSelection() },
                        selectedColor: state.bindingForSelectedEdgeStroke(defaultColor: ManuscriptPalette.screen.bodyText),
                        onToggleDashed: { state.updateEdge(edgeID) { $0.isDashed.toggle() } },
                        isDashed: edge.isDashed,
                        onChangeWidth: { newWidth in state.updateEdge(edgeID) { $0.lineWidth = newWidth } },
                        allowsHeadChanges: observedVariables == nil
                    )
                    .fixedSize()
                    .position(x: viewportAnchor.x, y: max(28, viewportAnchor.y - 36))
                    .animation(.snappy(duration: 0.16), value: edgeID)
                }
                if state.editingNodeID == nil,
                   let nodeID = state.selectedNodeID,
                   let node = state.nodes.first(where: { $0.id == nodeID }) {
                    let viewportAnchor = state.viewportPoint(from: node.position)
                    NodeFloatingToolbar(
                        onDelete: { state.deleteSelection() },
                        fillColor: state.bindingForSelectedNodeFill(),
                        strokeColor: state.bindingForSelectedNodeText(defaultColor: ManuscriptPalette.screen.bodyText),
                        isBorderDashed: node.isBorderDashed,
                        onToggleBorderDashed: { state.updateNode(nodeID) { $0.isBorderDashed.toggle() } },
                        onChangeBorderWidth: { newWidth in state.updateNode(nodeID) { $0.borderWidth = newWidth } }
                    )
                    .fixedSize()
                    .position(
                        x: viewportAnchor.x,
                        y: max(28, viewportAnchor.y - (node.size.height / 2) - 26)
                    )
                    .animation(.snappy(duration: 0.16), value: nodeID)
                }
            }
        .background(Color(ManuscriptPalette.screen.page))
        .clipped()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { state.resizeViewport(to: $0) }
    }

    private var toolContent: some View {
        HStack {
            if let observedVariables {
                Menu("Add Variable", systemImage: "square.badge.plus") {
                    ForEach(observedVariables, id: \.index) { column in
                        Button(column.label) { onAddVariable?(column) }
                            .disabled(state.nodes.contains { $0.column?.index == column.index })
                    }
                }
                .disabled(observedVariables.isEmpty)
                .buttonStyle(.glassButton)
                Text(observedVariables.isEmpty ? String(localized: "Choose a dataset with numeric variables") : String(localized: "Observed scalar variables"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("Add Oval", systemImage: "circle.badge.plus") {
                    let offset = CGFloat(state.nodes.count * 20)
                    state.nodes.append(PathNode(label: "", shape: .latent, position: state.canvasPoint(from: CGPoint(x: 160 + offset, y: 240 + offset))))
                }
                .buttonStyle(.glassButton)
                Button("Add Rectangle", systemImage: "square.badge.plus") {
                    let offset = CGFloat(state.nodes.count * 20)
                    state.nodes.append(PathNode(label: "", shape: .observed, position: state.canvasPoint(from: CGPoint(x: 160 + offset, y: 140 + offset))))
                }
                .buttonStyle(.glassButton)
            }
            Spacer()
            Button("Center Diagram", systemImage: "scope") {
                state.centerDiagram()
            }
            .buttonStyle(.glassButton)
            .help("Center the diagram and reset the surrounding scroll area")
            Button("Export SVG", systemImage: "square.and.arrow.up") {
                exportDiagramSVG()
            }
            .buttonStyle(.glassButton)
            if onRun == nil {
                Button("Copy Figure", systemImage: "document.on.document") {
                    state.copyFigure()
                }
                .buttonStyle(.glassButton)
                .disabled(state.nodes.isEmpty)
            }
        }
    }

    ///Preserve For Now
    /// Picker("Path Tool", selection: $state.pendingEdgeType) {
    ///     Text("Regression (→)").tag(EdgeType.regression)
    ///     Text("Covariance (↔)").tag(EdgeType.covariance)
    /// }
    /// .pickerStyle(.segmented)
    /// .frame(width: 240)

    @MainActor
    private func exportDiagramPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "path_model.pdf"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let renderer = ImageRenderer(content: PathDiagramCanvas(state: state).frame(width: 800, height: 600))
        renderer.render { size, context in
            var box = CGRect(origin: .zero, size: size)
            guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            context(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
        }
    }


    // Add this method to PathDiagramEditorView:
    @MainActor
    private func exportDiagramSVG() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "path_model.svg"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let svgContent = generateSVG(width: 800, height: 600)
        do {
            try svgContent.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            print("Failed to save SVG: \(error.localizedDescription)")
        }
    }

    private func generateSVG(width: CGFloat, height: CGFloat) -> String {
        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://w3.org" viewBox="0 0 \(Int(width)) \(Int(height))" width="\(Int(width))" height="\(Int(height))">
          <style>
            .node-shape { fill: #ffffff; stroke: #000000; stroke-width: 1.5; }
            .node-label { font-family: -apple-system, Helvetica, Arial, sans-serif; font-size: 12px; text-anchor: middle; dominant-baseline: central; }
            .edge-line { fill: none; stroke: #000000; stroke-width: 1.5; }
            .edge-label { font-family: ui-monospace, Menlo, monospace; font-size: 11px; text-anchor: middle; dominant-baseline: central; }
          </style>
        
        """

        // 1. Render Edges
        for edge in state.edges {
            guard let source = state.nodes.first(where: { $0.id == edge.sourceID }),
                  let target = state.nodes.first(where: { $0.id == edge.targetID }) else { continue }

            guard let layout = PathGeometry.edgeLayout(for: edge, source: source, target: target) else { continue }
            let color = svgColor(edge.strokeColorCode) ?? "#000000"
            let pathData = layout.control.map { "M \(layout.start.x) \(layout.start.y) Q \($0.x) \($0.y) \(layout.end.x) \(layout.end.y)" }
                ?? "M \(layout.start.x) \(layout.start.y) L \(layout.end.x) \(layout.end.y)"
            let dash = edge.isDashed ? "; stroke-dasharray: 6 4" : ""
            svg += """
              <path d="\(pathData)" class="edge-line" style="stroke: \(color); stroke-width: \(edge.lineWidth)\(dash)" />

            """
            // Arrowheads are filled triangles with the same size and tangent as the canvas, rather
            // than SVG markers, which scale with stroke width and can't inherit the edge color.
            var heads: [(CGPoint, CGFloat)] = []
            if edge.type.heads != .none { heads.append((layout.end, layout.endAngle)) }
            if edge.type.heads == .two { heads.append((layout.start, layout.startAngle)) }
            for (tip, angle) in heads {
                let points = PathGeometry.arrowHeadPoints(at: tip, angle: angle)
                    .map { "\($0.x),\($0.y)" }
                    .joined(separator: " ")
                svg += """
                  <polygon points="\(points)" style="fill: \(color)" />

                """
            }
            if let labelPos = state.labelPosition(for: edge) {
                svg += """
                  <text x="\(labelPos.x)" y="\(labelPos.y)" class="edge-label" style="fill: \(color)">\(escapeXML(edge.estimateLabel))</text>

                """
            }
        }

        // 2. Render Nodes
        for node in state.nodes {
            let rect = node.frame
            switch node.shape {
            case .observed:
                svg += """
                  <rect x="\(rect.minX)" y="\(rect.minY)" width="\(rect.width)" height="\(rect.height)" class="node-shape"\(svgNodeStyle(node)) />
                
                """
            case .latent, .error:
                svg += """
                  <ellipse cx="\(node.position.x)" cy="\(node.position.y)" rx="\(rect.width / 2)" ry="\(rect.height / 2)" class="node-shape"\(svgNodeStyle(node)) />
                
                """
            }

            svg += """
              <text x="\(node.position.x)" y="\(node.position.y)" class="node-label"\(svgStyle("fill", node.textColorCode))>\(escapeXML(node.label))</text>
            
            """
        }

        svg += "</svg>\n"
        return svg
    }
    /// Inline style attribute for a color override; empty when the class default applies.
    private func svgStyle(_ property: String, _ colorCode: String?) -> String {
        guard let code = svgColor(colorCode) else { return "" }
        return " style=\"\(property): \(code)\""
    }

    /// Normalized sRGB hex for a stored color override; nil when no override is set.
    private func svgColor(_ colorCode: String?) -> String? {
        colorCode.flatMap { NSColor.sRGB(colorCode: $0) }?.sRGBColorCode
    }

    /// Inline style for a node's fill override, border width, and dash; inline style beats the `.node-shape` class.
    private func svgNodeStyle(_ node: PathNode) -> String {
        var declarations: [String] = []
        if let code = node.fillColorCode.flatMap({ NSColor.sRGB(colorCode: $0) })?.sRGBColorCode {
            declarations.append("fill: \(code)")
        }
        declarations.append("stroke-width: \(node.borderWidth)")
        if node.isBorderDashed { declarations.append("stroke-dasharray: 6 4") }
        return " style=\"\(declarations.joined(separator: "; "))\""
    }

    private func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

struct PathDiagramCanvas: View {
    var state: PathCanvasState
    var isExporting: Bool = false
    var exportTransform: (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat)? = nil

    var body: some View {
        Canvas { context, size in
            if let t = exportTransform {
                context.translateBy(x: t.offsetX, y: t.offsetY)
                context.scaleBy(x: t.scale, y: t.scale)
            } else {
                context.translateBy(x: state.panOffset.width, y: state.panOffset.height)
            }

            // 1. Draw Edges
            for edge in state.edges {
                guard let source = state.nodes.first(where: { $0.id == edge.sourceID }),
                      let target = state.nodes.first(where: { $0.id == edge.targetID }) else { continue }

                drawEdge(context: &context, edge: edge, source: source, target: target)
            }

            // 2. Draw Rubber-Band Line (Editor only)
            if !isExporting,
               let startID = state.activeConnectionStartID,
               let startNode = state.nodes.first(where: { $0.id == startID }),
               let cursor = state.currentDragLocation {
                let startPt = PathGeometry.boundaryPoint(for: startNode, toward: cursor)
                var line = Path()
                line.move(to: startPt)
                line.addLine(to: cursor)
                context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
            if !isExporting {
                let visibleOrigin = state.canvasPoint(from: .zero)
                for x in state.activeVerticalGuides {
                    var guide = Path()
                    guide.move(to: CGPoint(x: x, y: visibleOrigin.y))
                    guide.addLine(to: CGPoint(x: x, y: visibleOrigin.y + size.height))
                    context.stroke(guide, with: .color(.orange.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                for y in state.activeHorizontalGuides {
                    var guide = Path()
                    guide.move(to: CGPoint(x: visibleOrigin.x, y: y))
                    guide.addLine(to: CGPoint(x: visibleOrigin.x + size.width, y: y))
                    context.stroke(guide, with: .color(.orange.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }

            // 3. Draw Nodes
            for node in state.nodes {
                let showSelection = !isExporting && (node.id == state.selectedNodeID)
                drawNode(context: &context, node: node, isSelected: showSelection)
            }
        }
    }


    private func drawEdge(context: inout GraphicsContext, edge: PathEdge, source: PathNode, target: PathNode) {
        let defaultColor: Color = isExporting ? .black : Color(ManuscriptPalette.screen.bodyText)
        let strokeColor: Color = edge.strokeColorCode
            .flatMap { NSColor.sRGB(colorCode: $0) }
            .map { Color(nsColor: $0) } ?? defaultColor

        let effectiveWidth = edge.lineWidth
        let dashPattern: [CGFloat] = edge.isDashed ? [6, 4] : []

        let style = StrokeStyle(
            lineWidth: effectiveWidth,
            dash: dashPattern
        )

        // Every edge type is a combination of two traits: straight vs. curved, one vs. two heads.
        guard let layout = PathGeometry.edgeLayout(for: edge, source: source, target: target) else { return }
        var path = Path()
        path.move(to: layout.start)
        if let control = layout.control {
            path.addQuadCurve(to: layout.end, control: control)
        } else {
            path.addLine(to: layout.end)
        }


        context.stroke(path, with: .color(strokeColor), style: style)
        if edge.type.heads != .none {
            context.fill(PathGeometry.arrowHead(at: layout.end, angle: layout.endAngle), with: .color(strokeColor))
        }
        if edge.type.heads == .two {
            context.fill(PathGeometry.arrowHead(at: layout.start, angle: layout.startAngle), with: .color(strokeColor))
        }

        if !edge.estimateLabel.isEmpty,
           let labelPos = state.labelPosition(for: edge),
           (isExporting || state.editingEdgeID != edge.id) {
            let label = context.resolve(Text(edge.estimateLabel)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(strokeColor))
            if isExporting {
                let size = label.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
                let backing = CGRect(x: labelPos.x - size.width / 2 - 3, y: labelPos.y - size.height / 2 - 1,
                                     width: size.width + 6, height: size.height + 2)
                context.fill(Path(backing), with: .color(.white))
            }
            context.draw(label, at: labelPos)
        }
    }


    private func drawNode(context: inout GraphicsContext, node: PathNode, isSelected: Bool) {
        let rect = node.frame
        let shapePath: Path = (node.shape == .observed) ? Path(rect) : Path(ellipseIn: rect)

        let defaultInk: Color = isExporting ? .black : Color(ManuscriptPalette.screen.bodyText)
        let fillColor: Color = node.fillColorCode
            .flatMap { NSColor.sRGB(colorCode: $0) }
            .map { Color(nsColor: $0) } ?? .clear
        let strokeColor: Color = isSelected ? .accentColor : defaultInk
        let textColor: Color = node.textColorCode
            .flatMap { NSColor.sRGB(colorCode: $0) }
            .map { Color(nsColor: $0) } ?? defaultInk

        context.fill(shapePath, with: .color(fillColor))
        // Selection thickens the chosen border by 1 pt so it stays visible at every width.
        let borderStyle = StrokeStyle(
            lineWidth: node.borderWidth + (isSelected ? 1 : 0),
            dash: node.isBorderDashed ? [6, 4] : []
        )
        context.stroke(shapePath, with: .color(strokeColor), style: borderStyle)

        // Hide canvas text while the inline editor overlay is open on this node
        if !isExporting && state.editingNodeID == node.id { return }

        // 1. Define the maximum interior box for wrapping & truncation
        let insetScale: CGFloat = (node.shape == .observed) ? 1.0 : 0.74
        let maxBoxSize = CGSize(
            width: max(40, node.size.width * insetScale - 12),
            height: max(24, node.size.height * insetScale - 8)
        )

        let styledText = Text(node.label)
            .font(.system(size: 12))
            .foregroundColor(textColor)

        // 2. Measure wrapped text, then clamp height to maxBoxSize so it never overflows
        let resolved = context.resolve(styledText)
        let measuredSize = resolved.measure(in: maxBoxSize)
        let clampedWidth = min(measuredSize.width, maxBoxSize.width)
        let clampedHeight = min(measuredSize.height, maxBoxSize.height)

        let centeredRect = CGRect(
            x: node.position.x - clampedWidth / 2,
            y: node.position.y - clampedHeight / 2,
            width: clampedWidth,
            height: clampedHeight
        )
        // 3. Draw inside a clipped sub-context so overflow truncates cleanly inside the shape
        context.drawLayer { layerContext in
            layerContext.clip(to: Path(centeredRect))
            layerContext.draw(resolved, in: centeredRect)
        }
        if !isExporting && isSelected {
            // 1. Crisp rectangular bounding guide around the node (shows exact handle frame for ovals/circles too)
            let guideRect = CGRect(
                x: node.position.x - node.size.width / 2,
                y: node.position.y - node.size.height / 2,
                width: node.size.width,
                height: node.size.height
            )
            let guidePath = Path(guideRect)
            context.stroke(
                guidePath,
                with: .color(Color.accentColor.opacity(0.65)),
                style: StrokeStyle(lineWidth: 1.0)
            )

            // 2. 8 Keynote/Freeform resize dots along the bounding guide
            for handle in ResizeHandle.allCases {
                let pt = node.handlePoint(for: handle)
                let dotRect = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                let dotPath = Path(ellipseIn: dotRect)

                // Subtle drop shadow so white dots pop against any canvas or node fill
                var shadowContext = context
                shadowContext.addFilter(.shadow(color: .black.opacity(0.25), radius: 1.5, x: 0, y: 1))
                shadowContext.fill(dotPath, with: .color(.white))

                context.stroke(dotPath, with: .color(.accentColor), lineWidth: 1.5)
            }
        }
    }
}

/// Uses the same vector canvas as the editor, with no bitmap or interaction layer.
struct PathModelResultView: View {
    private let presentation: PathDiagramPresentation

    init(diagram: PathDiagramSnapshot) {
        presentation = PathDiagramPresentation(diagram)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Standardized path estimates (β)")
                    .font(.headline)
                Spacer()
                CopyButton(label: "Copy Diagram", help: "Copy the fitted diagram for pasting into a manuscript") {
                    presentation.state.copyFigure()
                }
            }
            Text(NotebookReport.starLegend).font(.caption).foregroundStyle(.secondary)
            GeometryReader { geometry in
                PathDiagramCanvas(state: presentation.state, isExporting: true,
                                  exportTransform: presentation.transform(in: geometry.size))
            }
            .aspectRatio(presentation.aspectRatio, contentMode: .fit)
            .frame(maxHeight: 480)
            .frame(maxWidth: .infinity)
            .background(.white)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityLabel("Fitted path diagram")
        }
    }
}

/// Icon-only copy button that swaps to a checkmark for two seconds once `copy` reports success.
struct CopyButton: View {
    let label: LocalizedStringKey
    var disabled = false
    let help: LocalizedStringKey
    let copy: () async -> Bool
    @State private var isCopied = false

    var body: some View {
        Button {
            Task {
                if await copy() {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        isCopied = true
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    withAnimation {
                        isCopied = false
                    }
                }
            }
        } label: {
            Label(label, systemImage: isCopied ? "checkmark" : "document.on.document")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassButton)
        .labelStyle(.iconOnly)
        .disabled(disabled)
        .help(help)
    }
}
