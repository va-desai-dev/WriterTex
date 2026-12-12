import AppKit
import SwiftUI

extension PathCanvasState {
    @MainActor
    func figureImage() -> NSImage? {
        guard !nodes.isEmpty else { return nil }

        let targetWidth: CGFloat = 468 // 6.5" US Letter printable width
        let presentation = PathDiagramPresentation(PathDiagramSnapshot(nodes: nodes, edges: edges))
        let scale = min(1, targetWidth / presentation.bounds.width)
        let finalHeight = presentation.bounds.height * scale
        let transform = presentation.transform(in: CGSize(width: targetWidth, height: finalHeight))

        let exportView = PathDiagramCanvas(
            state: self,
            isExporting: true,
            exportTransform: transform
        )
        .frame(width: targetWidth, height: finalHeight)
        .background(Color.white)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: exportView)
        renderer.scale = 300.0 / 72.0

        guard let nsImage = renderer.nsImage else { return nil }

        nsImage.size = NSSize(width: targetWidth, height: finalHeight)

        return nsImage
    }

    @MainActor @discardableResult
    func copyFigure(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let image = figureImage(), let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        let item = NSPasteboardItem()
        item.setData(tiff, forType: .tiff)
        item.setData(png, forType: .png)
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}

/// Read-only presentation of a saved vector drawing. Bounds include curved
/// arrows and fitted labels, including drawings panned beyond the home viewport.
@MainActor struct PathDiagramPresentation {
    let state: PathCanvasState
    let bounds: CGRect
    var aspectRatio: CGFloat { bounds.width / bounds.height }

    init(_ diagram: PathDiagramSnapshot) {
        let state = PathCanvasState()
        state.nodes = diagram.nodes
        state.edges = diagram.edges
        self.state = state
        var bounds = diagram.nodes.reduce(CGRect.null) { $0.union($1.frame) }
        for edge in diagram.edges {
            guard let source = diagram.nodes.first(where: { $0.id == edge.sourceID }),
                  let target = diagram.nodes.first(where: { $0.id == edge.targetID }),
                  let layout = PathGeometry.edgeLayout(for: edge, source: source, target: target) else { continue }
            if let control = layout.control {
                bounds = bounds.union(CGRect(origin: control, size: CGSize(width: 1, height: 1)))
            }
            if let center = state.labelPosition(for: edge) {
                let size = (edge.estimateLabel as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
                ])
                bounds = bounds.union(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                             width: size.width, height: size.height))
            }
        }
        self.bounds = (bounds.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : bounds).insetBy(dx: -24, dy: -24)
    }

    func transform(in size: CGSize) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let scale = min(1, size.width / bounds.width, size.height / bounds.height)
        return (scale, (size.width - bounds.width * scale) / 2 - bounds.minX * scale,
                (size.height - bounds.height * scale) / 2 - bounds.minY * scale)
    }
}
