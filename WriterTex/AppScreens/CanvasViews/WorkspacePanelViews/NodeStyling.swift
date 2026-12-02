import SwiftUI
import AppKit

enum NodeColorItemOptions: String, CaseIterable, Sendable, Identifiable {
    case fill, foreground
    var id: String { self.rawValue }
}



extension ArrowHeads {
    var title: LocalizedStringKey {
        switch self {
            case .none: "No Arrowheads"
            case .one: "One Arrowhead"
            case .two: "Two Arrowheads"
        }
    }

    var symbolName: String {
        switch self {
            case .none: "line.diagonal"
            case .one: "line.diagonal.trianglehead.up.right"
            case .two: "line.diagonal.trianglehead.up.right.left.down"
        }
    }
}

struct EdgeFloatingToolbar: View {
    let edgeType: EdgeType
    let isCurved: () -> Void
    let onChangeHeads: (ArrowHeads) -> Void
    let onFlipDirection: () -> Void
    let onDelete: () -> Void
    @Binding var selectedColor: NSColor
    let onToggleDashed: () -> Void
    let isDashed: Bool
    let onChangeWidth: (Double) -> Void
    var allowsHeadChanges = true


    var body: some View {
        DynamicLiquidGlassStrip {
            // Straight Regression Arrow
            Button { isCurved() } label: {
                Image(systemName: edgeType.isCurve ? "point.topleft.down.curvedto.point.bottomright.up.fill" : "stroke.line.diagonal")
                    .foregroundStyle(edgeType.isCurve ? Color.accentColor : Color.primary)
            }
            .buttonStyle(.glassSegment)
            .help("Change line type")

            // Arrowhead count: headless connector, one head, or two heads
            if allowsHeadChanges {
                Menu {
                    Picker("Arrowheads", selection: Binding(get: { edgeType.heads }, set: onChangeHeads)) {
                        ForEach(ArrowHeads.allCases) { heads in
                            Label(heads.title, systemImage: heads.symbolName).tag(heads)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Image(systemName: edgeType.heads.symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 26, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Number of arrowheads")
            }

            Divider()

            // Reverse Source & Target Nodes
            Button(action: onFlipDirection) {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.glassSegment)
            .help("Reverse Path Direction")
            Divider()
            StrokeStyleControls(
                isDashed: isDashed,
                dashedHelp: "Dashed Line (Indirect / Non-Significant)",
                solidHelp: "Solid Line (Direct Path)",
                widthHelp: "Line Thickness",
                onToggleDashed: onToggleDashed,
                onChangeWidth: onChangeWidth
            )
            TextColorPicker(selectedColor: $selectedColor, labelStyle: .circle)
                .labelsHidden()
                .help("Path Color")
            Divider()
            // Delete Path
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.glassSegment)
            .help("Delete Path")
        }
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }
}


struct NodeFloatingToolbar: View {
    let onDelete: () -> Void
    @Binding var fillColor: NSColor
    @Binding var strokeColor: NSColor
    let isBorderDashed: Bool
    let onToggleBorderDashed: () -> Void
    let onChangeBorderWidth: (Double) -> Void

    var body: some View {
        DynamicLiquidGlassStrip {
            StrokeStyleControls(
                isDashed: isBorderDashed,
                dashedHelp: "Dashed Border",
                solidHelp: "Solid Border",
                widthHelp: "Border Thickness",
                onToggleDashed: onToggleBorderDashed,
                onChangeWidth: onChangeBorderWidth
            )
            Divider()
            TextColorPicker(selectedColor: $fillColor, supportsClear: true, labelStyle: .circle)
                .labelsHidden()
                .help("Fill Color")
            TextColorPicker(selectedColor: $strokeColor, labelStyle: .char)
                .labelsHidden()
                .help("Text Color")
            Divider()
            // Delete Path
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.glassSegment)
            .help("Delete Path")
        }
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }
}





/// Dash toggle and thickness menu shared by the edge and node toolbars.
struct StrokeStyleControls: View {
    let isDashed: Bool
    let dashedHelp: LocalizedStringKey
    let solidHelp: LocalizedStringKey
    let widthHelp: LocalizedStringKey
    let onToggleDashed: () -> Void
    let onChangeWidth: (Double) -> Void

    var body: some View {
        Button {
            onToggleDashed()
        } label: {
            Image(systemName: isDashed ? "line.diagonal" : "minus")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 24)
                .background(isDashed ? Color.accentColor.opacity(0.18) : Color.clear)
                .foregroundStyle(isDashed ? Color.accentColor : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(isDashed ? dashedHelp : solidHelp)

        Menu {
            Button("Thin (1 pt)") { onChangeWidth(1.0) }
            Button("Normal (1.5 pt)") { onChangeWidth(1.5) }
            Button("Medium (2.5 pt)") { onChangeWidth(2.5) }
            Button("Bold (3.5 pt)") { onChangeWidth(3.5) }
        } label: {
            Image(systemName: "lineweight")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(widthHelp)
    }
}


extension PathCanvasState {
    /// Fill behind the selected node's shape.
    func bindingForSelectedNodeFill(defaultColor: NSColor = .clear) -> Binding<NSColor> {
        nodeColorBinding(\.fillColorCode, defaultColor: defaultColor)
    }

    /// Color of the selected node's label.
    func bindingForSelectedNodeText(defaultColor: NSColor = .labelColor) -> Binding<NSColor> {
        nodeColorBinding(\.textColorCode, defaultColor: defaultColor)
    }

    /// Color of the selected edge's line, arrowheads, and estimate label.
    func bindingForSelectedEdgeStroke(defaultColor: NSColor = .labelColor) -> Binding<NSColor> {
        Binding(
            get: { [weak self] in
                guard let self, let edgeID = self.selectedEdgeID,
                      let code = self.edges.first(where: { $0.id == edgeID })?.strokeColorCode else { return defaultColor }
                return NSColor.sRGB(colorCode: code) ?? defaultColor
            },
            set: { [weak self] newColor in
                guard let self, let edgeID = self.selectedEdgeID,
                      let idx = self.edges.firstIndex(where: { $0.id == edgeID }) else { return }
                self.edges[idx].strokeColorCode = newColor.sRGBColorCode
            }
        )
    }

    private func nodeColorBinding(_ keyPath: WritableKeyPath<PathNode, String?>, defaultColor: NSColor) -> Binding<NSColor> {
        Binding(
            get: { [weak self] in
                guard let self, let nodeID = self.selectedNodeID,
                      let code = self.nodes.first(where: { $0.id == nodeID })?[keyPath: keyPath] else { return defaultColor }
                return NSColor.sRGB(colorCode: code) ?? defaultColor
            },
            set: { [weak self] newColor in
                guard let self, let nodeID = self.selectedNodeID,
                      let idx = self.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
                self.nodes[idx][keyPath: keyPath] = newColor.sRGBColorCode
            }
        )
    }
}
