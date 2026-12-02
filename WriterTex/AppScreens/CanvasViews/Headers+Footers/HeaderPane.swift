//
//  EditorBarItems.swift
//  TypeNBash
//
//  The individual controls that go in an editor pane's `PaneBar`s. Each one
//  takes only what it reads; which ones appear for which document is decided
//  where the bar is assembled, not here.
//

import AppKit
import SwiftUI

// MARK: - Document

/// Saves the window's document.
struct EditorSaveButton: View {
    let model: FileBrowserModel

    var body: some View {
        Button {
            NSApp.sendAction(#selector(NSDocument.save(_:)), to: nil, from: nil)
        } label: {
            Label("Save", systemImage: "checkmark")
        }
        .buttonStyle(.glassButton)
        .disabled(!model.hasUnsavedChanges)
        .help("Save (⌘S)")
    }
}



/// The family the selection is set in, saved with the manuscript. Export keeps
/// it only when the export sheet says to; the manuals set their own type.
struct WordFontMenu: View {
    let session: EditorSession
    private static let families = NSFontManager.shared.availableFontFamilies

    var body: some View {
        Menu {
            Toggle(
                "System Font",
                isOn: Binding(
                    get: { !session.selectionMixesFonts && session.selectedFontFamily == nil },
                    set: { if $0 { session.setFontFamily(nil) } }
                )
            )

            Divider()

            ForEach(Self.families, id: \.self) { family in
                Toggle(
                    family,
                    isOn: Binding(
                        get: { !session.selectionMixesFonts && session.selectedFontFamily == family },
                        set: { if $0 { session.setFontFamily(family) } }
                    )
                )
            }
        } label: {
            Text(
                session.selectionMixesFonts
                    ? String(localized: "Multiple Fonts", comment: "The selection is set in more than one font.")
                    : session.selectedFontFamily ?? String(localized: "System Font", comment: "The system font.")
            )
            .lineLimit(1)
        }
        .labelStyle(.titleOnly)
        .disabled(!session.hasManuscriptEditor)
    }
}

struct TextZoomer: View {
    let session: EditorSession

    enum ZoomLvl: CGFloat, CaseIterable, Sendable, Hashable, Identifiable {
        case minimum = 0.5
        case standard = 1.0
        case half = 1.5
        case double = 2.0
        case maximum = 3.0

        var id: CGFloat { rawValue }

        var label: String {
            switch self {
            case .minimum: String(localized: "Minimum")
            case .standard: String(localized: "Standard")
            case .half: String(localized: "Half")
            case .double: String(localized: "Double")
            case .maximum: String(localized: "Maximum")
            }
        }

        static func nearest(to value: CGFloat, tolerance: CGFloat = 0.045) -> ZoomLvl? {
            allCases.first { abs(value - $0.rawValue) <= tolerance }
        }
    }

    // Or use it directly in zoomBinding to snap and trigger haptics
    private var zoomBinding: Binding<CGFloat> {
        Binding(
            get: { session.textZoom },
            set: { rawValue in
                let matched = ZoomLvl.nearest(to: rawValue)
                let snappedValue = matched?.rawValue ?? rawValue

                guard abs(snappedValue - session.textZoom) > 0.0001 else { return }

                if matched != nil {
                    let performer = NSHapticFeedbackManager.defaultPerformer
                    performer.perform(.generic, performanceTime: .now)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                        performer.perform(.levelChange, performanceTime: .now)
                    }
                }

                session.setTextZoom(snappedValue)
            }
        )
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            Slider(
                value: zoomBinding,
                in: CGFloat(0.5)...CGFloat(3.0),
                neutralValue: CGFloat(1.0),
                label: {
                    Text("Text Zoom")
                },
                ticks: {
                    SliderTick(CGFloat(0.5))
                    SliderTick(CGFloat(1.0))
                    SliderTick(CGFloat(1.5))
                    SliderTick(CGFloat(2.0))
                    SliderTick(CGFloat(3.0))
                }
            )
            .labelsHidden()
            .frame(width: 100)
            .accessibilityLabel("Text Zoom")
            .accessibilityValue(
                Text(session.textZoom, format: .percent.precision(.fractionLength(0)))
            )
            .help("Enlarge text for reading without changing document font sizes.")
            .simultaneousGesture(
                TapGesture(count: 2)
                    .onEnded {
                        withAnimation(.interpolatingSpring) {
                            session.setTextZoom(1.0)
                        }
                    }
            )
        } else {
            Slider(
                value: zoomBinding,
                in: 0.5...3.0,
                step: 0.1
            )
            .frame(width: 100)
            .accessibilityLabel("Text Zoom")
            .accessibilityValue(
                Text(session.textZoom, format: .percent.precision(.fractionLength(0)))
            )
            .help("Enlarge text for reading without changing document font sizes.")
            .simultaneousGesture(
                TapGesture(count: 2)
                    .onEnded {
                        withAnimation(.interpolatingSpring) {
                            session.setTextZoom(1.0)
                        }
                    }
            )
        }
    }
}

#if !os(macOS)
struct TextZoomer: View {
    let session: EditorSession

    var body: some View {
        if #available(macOS 26.0, *) {
            Slider(
                value: Binding(get: { session.textZoom }, set: { session.setTextZoom($0) }),
                in: CGFloat(0.5)...CGFloat(3.0),
                step: CGFloat(0.1),
                neutralValue: CGFloat(1.0),
                label: {
                    Text("Text Zoom")
                },
                tick: { value in
                    if abs(value - 1.0) < 0.001 {
                        SliderTick(value) {
                            Text("100%")
                        }
                    } else {
                        SliderTick(value)
                    }
                }
            )
            .labelsHidden()
            .frame(width: 130)
            .accessibilityLabel("Text Zoom")
            .accessibilityValue(
                Text(session.textZoom, format: .percent.precision(.fractionLength(0)))
            )
            .help("Enlarge text for reading without changing document font sizes.")
            .simultaneousGesture(
                TapGesture(count: 2)
                    .onEnded {
                        withAnimation(.interpolatingSpring) {
                            session.setTextZoom(1.0)
                        }
                    }
            )
        } else {
            Slider(value: Binding(get: { session.textZoom }, set: { session.setTextZoom($0) }), in: 0.5...3, step: 0.1)
                .frame(width: 130)
                .accessibilityLabel("Text Zoom")
                .accessibilityValue(Text(session.textZoom, format: .percent.precision(.fractionLength(0))))
                .help("Enlarge text for reading without changing document font sizes.")
                .simultaneousGesture(
                    TapGesture(count: 2)
                        .onEnded {
                            withAnimation(.interpolatingSpring) {
                                session.setTextZoom(1.0)
                            }
                        }
                )
        }
    }
}
#endif

struct RTFToolbar: CustomizableToolbarContent {
    let session: EditorSession
    private let style = MarkdownStyleSheet(theme: .screen, manuscript: .screen, medium: .editor)
    @Binding var showsPathMaker: Bool
    @State private var confirmsDeleteAll = false


    private func blockQuoteBarImage() -> NSImage {
        let size = NSSize(width: 6, height: 14)
        let image = NSImage(size: size, flipped: false) { _ in
            let barRect = NSRect(x: 1, y: 1, width: 2.5, height: 12)
            let path = NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25)
            NSColor.secondaryLabelColor.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true // Adapts automatically to Light Mode, Dark Mode, and menu hover highlight
        return image
    }

    private var paraStyles: some View {
        Menu {
            ForEach(1...6, id: \.self) { level in
                Toggle(isOn: Binding(
                    get: { !session.isBlockQuote && !session.isCodeBlock && session.selectedListKind == nil && session.selectedHeadingLevel == level },
                    set: { isOn in
                        session.setHeadingLevel(isOn ? level : 0)
                    }
                )) {
                    Text("Heading \(level)")
                }
                .font(Font(style.font(for: [.markdownHeading: level])))
                .disabled(!session.canSetHeadingLevel)
            }
            Toggle("Body", isOn: Binding(
                get: { !session.isBlockQuote && !session.isCodeBlock && !session.selectionContainsList && session.selectedHeadingLevel == 0 },
                set: { _ in
                    session.setBodyStyle()
                }
            ))
            .font(.system(.body))
            .disabled(!session.canSetBodyStyle)
            Divider()
            Toggle(isOn: Binding(get: { session.isBlockQuote }, set: { session.setBlockQuote($0) })) {
                Label {
                    Text("Block Quote")
                } icon: {
                    Image(nsImage: blockQuoteBarImage())
                        .foregroundStyle(Color.secondary)
                }
                .labelStyle(.titleAndIcon)
            }
            .disabled(!session.canSetBlockQuote)
            Toggle(
                isOn: Binding(get: { session.isCodeBlock }, set: { session.setCodeBlock($0) })
            ) {
                Text("Code Block")
                    .monospaced()
            }
            .disabled(!session.canSetCodeBlock)
            Divider()
            // Unchecking the current list style turns it back into body text.
            ForEach(MarkdownListKind.allCases, id: \.self) { kind in
                Toggle(isOn: Binding(get: {
                    session.selectedListKind == kind
                }, set: { _ in
                    session.setListKind(kind)
                })) {
                    switch kind {
                        case .bulleted: Text("• \(kind.title)")
                        case .dashed: Text("– \(kind.title)")
                        case .numbered: Text("1. \(kind.title)")
                    }
                }
            }
            .disabled(!session.canSetListKind)
        } label: {
            Text(session.isCodeBlock ? String(localized: "Code Block") : session.isBlockQuote ? String(localized: "Block Quote") : session.selectedListKind?.title
                 ?? session.selectedHeadingLevel.map { $0 == 0 ? String(localized: "Body") : String(localized: "Heading \($0)") } ?? String(localized: "Mixed"))
        }
        .help("Paragraph Style")
    }

    private func alignmentBinding(for alignment: NSTextAlignment) -> Binding<Bool> {
        Binding(
            get: { session.paragraphAlignment == alignment },
            set: { isOn in
                if isOn { session.alignParagraph(alignment) }
            }
        )
    }

    private var alignmentImage: String {
        switch session.paragraphAlignment {
            case .left: "text.alignleft"
            case .right: "text.alignright"
            case .center: "text.aligncenter"
            case .justified: "text.justify"
            default: "text.alignleft"
        }
    }
    private func inlineBinding(for inline: MarkdownInlineStyle) -> Binding<Bool> {
        Binding(
            get: { session.selectedInlineStyle.contains(inline) },
            set: { session.setInlineStyle(inline, enabled: $0) }
        )
    }

    var body: some CustomizableToolbarContent {
        if !session.selectionInTable {
            ToolbarItem(id: "paragraph-styles", placement: .principal) {
                paraStyles
            }
        }
        ToolbarItem(id: "zoom-scale", placement: .principal) {
            TextZoomer(session: session)
        }
        ToolbarItem(id: "inline-text-styles", placement: .principal) {
            ControlGroup {
                Toggle(isOn: inlineBinding(for: .strong)) {
                    Label("Bold", systemImage: "bold")
                }
                .help("Bold (⌘B)")
                Toggle(isOn: inlineBinding(for: .emphasis)) {
                    Label("Italics", systemImage: "italic")
                }
                .help("Italic (⌘I)")
                Toggle(isOn: inlineBinding(for: .strikethrough)) {
                    Label("Strikethrough", systemImage: "strikethrough")
                }
                .help("Strikethrough")
                Toggle(isOn: inlineBinding(for: .highlight)) {
                    Label("Highlight", systemImage: "highlighter")
                }
                .help("Highlight")
                Toggle(isOn: inlineBinding(for: .code)) {
                    Label("Inline Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .help("Inline Code")
            }
            .controlGroupStyle(.navigation)
        }
        ToolbarItem(id: "baseline-levels", placement: .principal) {
            ControlGroup {
                Toggle(isOn: inlineBinding(for: .subScript)) {
                    Label("Subscript", systemImage: "textformat.subscript")
                }
                .help("Subscript")
                Toggle(isOn: inlineBinding(for: .superScript)) {
                    Label("Superscript", systemImage: "textformat.superscript")
                }
                .help("Superscript")
            }
            .controlGroupStyle(.navigation)
        }
        if !session.selectionInTable {
            ToolbarItem(id: "paragraph-alignment", placement: .principal) {
                    ControlGroup {
                    Toggle(isOn: alignmentBinding(for: .left)) {
                        Label("Align Left", systemImage: "text.alignleft")
                    }
                    Toggle(isOn: alignmentBinding(for: .center)) {
                        Label("Align Center", systemImage: "text.aligncenter")
                    }
                    Toggle(isOn: alignmentBinding(for: .right)) {
                        Label("Align Right", systemImage: "text.alignright")
                    }
                    Toggle(isOn: alignmentBinding(for: .justified)) {
                        Label("Justify Text", systemImage: "text.justify")
                    }
                }
                    .controlGroupStyle(.navigation)
            }
        } else {
            if session.selectedColumnAlignment != nil {
                ToolbarItem(id: "table-align", placement: .principal) {
                    ControlGroup {
                        alignmentToggle(.left, title: "Align Column Left", systemImage: "text.alignleft")
                        alignmentToggle(.center, title: "Align Column Center", systemImage: "text.aligncenter")
                        alignmentToggle(.right, title: "Align Column Right", systemImage: "text.alignright")
                    }
                    .controlGroupStyle(.navigation)
                }
            }
            ToolbarItem(id: "table-edit-commands") {
                Menu {
                    Section("Add and Remove Rows") {
                        Button("Remove Selected Row") { session.editTable(.deleteRow) }
                        Divider()
                        Button("Add Row Above") { session.editTable(.rowAbove) }
                        Button("Add Row Below") { session.editTable(.rowBelow) }
                    }
                    Section("Add and Remove Columns") {
                        Button("Remove Selected Column") { session.editTable(.deleteColumn) }
                        Divider()
                        Button("Add Column to Left") { session.editTable(.columnLeft) }
                        Button("Add Column to Right") { session.editTable(.columnRight) }
                    }
                    Divider()
                    Button("Delete Table") { session.editTable(.deleteTable) }
                } label: {
                    Label("Edit Table", systemImage: "tablecells.fill.badge.ellipsis")
                }
            }
        }
        if !session.selectionInTable {
            ToolbarItem(id: "table") {
                Button { session.insertTable() } label: { Label("Insert Table", image: "table.fill.plus") }
                    .disabled(!session.canInsertTable)
                    .help("Insert Table")
            }
            ToolbarItem(id: "insert-figure") {
                Button {
                    session.promptInsertFigure()
                } label: {
                    Label("Insert Figure", systemImage: "photo.badge.plus")
                }
                .disabled(!session.canInsertTable)
                .help("Insert Figure")
            }
            ToolbarItem(id: "make-path") {
                Button {
                    showsPathMaker = true
                } label: {
                    Label("Draw Path Figure", systemImage: "point.3.filled.connected.trianglepath.dotted")
                }
                .disabled(!session.canInsertTable)
            }
        }
        ToolbarItem(id: "track-changes") {
            ControlGroup {
                Toggle(isOn: Bindable(session).isTrackingChanges) {
                    Label(session.isTrackingChanges ? "Edit Mode" : "Review Mode", systemImage: session.isTrackingChanges ? "pencil.line" : "bubble.and.pencil.rtl")
                }
                .tint(session.isTrackingChanges ? .blue : .secondary)
                .help("Track Changes")

                Menu {
                    Button("Accept Change at Cursor") {
                        session.acceptCurrentChange()
                    }
                    .disabled(!session.selectionInTrackedChange)
                    Button("Reject Change at Cursor") {
                        session.rejectCurrentChange()
                    }
                    .disabled(!session.selectionInTrackedChange)
                    Divider()
                    Button("Accept All Changes") {
                        session.acceptAllChanges()
                    }
                    .disabled(!session.hasTrackedChanges)
                    Button("Reject All Changes", role: .destructive) {
                        session.rejectAllChanges()
                    }
                    .disabled(!session.hasTrackedChanges)
                    Divider()
                    Button("Accept All and Stop Tracking") {
                        session.acceptAllChanges()
                        session.isTrackingChanges = false
                    }
                    .disabled(!session.hasTrackedChanges)
                    Button("Reject All and Stop Tracking", role: .destructive) {
                        session.rejectAllChanges()
                        session.isTrackingChanges = false
                    }
                    .disabled(!session.hasTrackedChanges)
                } label: {
                    Label("Review Changes", systemImage: "checkmark.circle")
                }
                .help("Accept or reject tracked edits")
            }
            .controlGroupStyle(.navigation)
        }
    }


    /// One of the column alignment toggles; on when the caret's column already uses `alignment`.
    private func alignmentToggle(_ alignment: MarkdownRichText.TableAlignment,
                                 title: LocalizedStringKey, systemImage: String) -> some View {
        Toggle(isOn: Binding(get: {
            session.selectedColumnAlignment == alignment
        }, set: { _ in
            session.alignColumn(alignment)
        })) {
            Label(title, systemImage: systemImage)
        }
        .help(title)
    }
}

/// File name and the last document error. The title bar already says it's edited.
struct EditorDocumentTitle: View {
    let model: FileBrowserModel

    var body: some View {
        Text(model.selectedFile?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled"))
            .lineLimit(1)
        if let saveError = model.saveError {
            Text(saveError)
                .foregroundStyle(Color.red)
        }
    }
}

/// Copies the table grid, with its edits and column headers, as CSV.
struct TableDataMenu: View {
    let session: EditorSession

    @State private var error: String?

    var body: some View {
        Menu {
            Button("Copy All Rows as CSV") { copyCSV(scope: .allRows) }
            Button("Copy Filtered Rows as CSV") { copyCSV(scope: .visibleRows) }
        } label: {
            Label("Copy Data", systemImage: "document.on.document.fill")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .help("Copy the current edited table, including column headers")
        .alert("Couldn’t Prepare CSV", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: { Text(error ?? "") }
    }

    private func copyCSV(scope: CSVAnalysisSnapshot.Scope) {
        do {
            let snapshot = try session.csvAnalysisSnapshot(scope: scope)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(snapshot.csvText, forType: .string)
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Text editing

struct GlassButtonLabelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 26, height: 26)
            .glassOrMaterial(in: Circle())
    }
}

struct GlassTitleLabelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(height: 26)
            .glassOrMaterial(in: Capsule())
    }
}

struct GlassTitleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.95 : 1.0)
            .labelStyle(.titleOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

struct GlassAlternativeTitleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .opacity(configuration.isPressed ? 0.95 : 1.0)
            .labelStyle(.titleOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

struct GlassFullLabelButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .labelStyle(.titleAndIcon)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}



struct GlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassButtonLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

extension ButtonStyle where Self == GlassFullLabelButtonStyle {
    static var glassFullButton: GlassFullLabelButtonStyle { GlassFullLabelButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassButton: GlassButtonStyle { GlassButtonStyle() }
}

extension ButtonStyle where Self == GlassTitleButtonStyle {
    static var glassTitleButton: GlassTitleButtonStyle { GlassTitleButtonStyle() }
}

extension ButtonStyle where Self == GlassAlternativeTitleButtonStyle {
    static var glassAltTitleButton: GlassAlternativeTitleButtonStyle { GlassAlternativeTitleButtonStyle() }
}


struct GlassControlGroupButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 26, height: 26)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
    }
}

extension ButtonStyle where Self == GlassControlGroupButtonStyle {
    static var glassSegment: GlassControlGroupButtonStyle { GlassControlGroupButtonStyle() }
}

/// Icon controls fused into one Liquid Glass capsule with hairlines between
/// them, the way Pages and Notes group their editing controls. One glass
/// shape for the whole strip: per-item unions re-materialize every time a
/// control comes or goes, which is what made the bar assemble a piece at a time.
struct DynamicLiquidGlassStrip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Group(subviews: content) { subviews in
            HStack(spacing: 0) {
                ForEach(subviews) { subview in
                    subview
                    if subview.id != subviews.last?.id {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor).opacity(0.4))
                            .frame(width: 0.5, height: 14)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 26)
        .glassOrMaterial(in: Capsule())
        // The set of controls follows the open document; when it changes the
        // capsule should snap to its new width, not tween through each step.
        .transaction { $0.animation = nil }
    }
}
