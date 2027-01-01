//
//  EditorItems.swift
//  WriterTex
//
//  The individual controls that go in an editor pane's `PaneBar`s. Each one
//  takes only what it reads; which ones appear for which document is decided
//  where the bar is assembled, not here.
//

import AppKit
import SwiftUI

// MARK: - Document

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

    private func binding(for zoom: ZoomLvl) -> Binding<Bool> {
        Binding(
            get: {
                abs(session.textZoom - zoom.rawValue) < 0.001
            },
            set: { isSelected in
                guard isSelected else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                session.setTextZoom(zoom.rawValue)
            }
        )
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
        LabeledContent("Zoom Level") {
            Menu {
                ForEach(ZoomLvl.allCases) { zoom in
                    Toggle(Double(zoom.rawValue).formatted(.percent), isOn: binding(for: zoom))
                }
            } label: {
                Text(Double(session.textZoom).formatted(.percent))
                    .monospacedDigit()
            }
            .help("Enlarge text for reading without changing document font sizes.")
        }
    }
}

struct PaperDisplayModeToggle: View {
    @AppStorage(.paperMode) private var paperMode: PaperMode

    var body: some View {
        Button {
            paperMode = paperMode.toggled()
        } label: {
            Label {
                Text(paperMode == .dark ? "Show Light Page" : "Show Dark Page")
            } icon: {
                Image(systemName: paperMode == .dark ? "sun.max.fill" : "moon.stars.fill")
                    .foregroundStyle(paperMode == .dark ? Color.yellow : Color.blue)
            }
        }
        .keyboardShortcut("p", modifiers: [.command, .option])
    }
}


struct RTFToolbar: CustomizableToolbarContent {
    let session: EditorSession
    private let style = MarkdownStyleSheet(theme: .screen, manuscript: .screen, medium: .editor)
    @State private var confirmsDeleteAll = false
    @Binding var showsPathMaker: Bool
    let tool = RTFInsertTools.ToolAction.self
    let inline = MarkdownInlineStyle.self


    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "style-picker", placement: .principal) {
            LabeledContent("Paragraph Styles") {
                ParagraphStylePickerView(session: session, isPlain: true)
            }
        }
        ToolbarItem(id: "inline-strong", placement: .principal) {
            EditorToggleView(.inline(.strong), session: session)
        }
        ToolbarItem(id: "inline-emphasis",placement: .principal) {
            EditorToggleView(.inline(.emphasis), session: session)
        }
        ToolbarItem(id: "inline-underline", placement: .principal) {
            EditorToggleView(.inline(.underline), session: session)
        }
        ToolbarItem(id: "text-alignment", placement: .principal) {
            LabeledContent("Text Alignment") {
                RTFAlignmentTools(session: session)
            }
        }
        ToolbarItem(id: "insert-menu", placement: .principal) {
            Menu("Insert", systemImage: "text.badge.plus") {
                RTFInsertTools(session: session, tool: .table, showsPathMaker: $showsPathMaker)
                RTFInsertTools(session: session, tool: .figure, showsPathMaker: $showsPathMaker)
                RTFInsertTools(session: session, tool: .path, showsPathMaker: $showsPathMaker)
                RTFInsertTools(session: session, tool: .symbols, showsPathMaker: $showsPathMaker)
                RTFInsertTools(session: session, tool: .equation, showsPathMaker: $showsPathMaker)
            }
        }
    }
}

struct RTFHiddenInsertableTools: CustomizableToolbarContent {
    let session: EditorSession
    @Binding var showsPathMaker: Bool
    let tool = RTFInsertTools.ToolAction.self
    let inline = MarkdownInlineStyle.self
    @Binding var showsExport: Bool


    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "inline-strikethrough") {
            EditorToggleView(.inline(.strikethrough), session: session)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "inline-highlight") {
            EditorToggleView(.inline(.highlight), session: session)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "inline-code") {
            EditorToggleView(.inline(.code), session: session)
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "inline-baseline") {
            LabeledContent("Text Baseline") {
                ControlGroup {
                    EditorToggleView(.inline(.superScript), session: session)
                    EditorToggleView(.inline(.subScript), session: session)
                }
                .controlGroupStyle(.navigation)
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "review-actions") {
            RTFReviewActionsMenu(session: session)
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "insert-symbols") {
            RTFInsertTools(session: session, tool: .symbols, showsPathMaker: $showsPathMaker)
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "insert-equation") {
            RTFInsertTools(session: session, tool: .equation, showsPathMaker: $showsPathMaker)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "insert-figure") {
            RTFInsertTools(session: session, tool: .figure, showsPathMaker: $showsPathMaker)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "insert-path") {
            RTFInsertTools(session: session, tool: .path, showsPathMaker: $showsPathMaker)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "insert-table") {
            RTFInsertTools(session: session, tool: .table, showsPathMaker: $showsPathMaker)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "track-changes") {
            RTFTrackChangesToggle(session: session)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "manuscript-export") {
            Button { showsExport = true } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export Manuscript")
        }
        .defaultCustomization(.hidden)
    }
}

struct RTFInsertTools: View {
    let session: EditorSession
    let tool: ToolAction
    @Binding var showsPathMaker: Bool

    enum ToolAction: String, Identifiable, CaseIterable, Sendable {
        case table, figure, path, equation, symbols
        var id: String { self.rawValue }
    }

    var body: some View {
        switch tool {
            case .equation:
                EditorActionView(.insertEquation, session: session)
            case .figure:
                EditorActionView(.insertFigure, session: session)
            case .path:
                Button { showsPathMaker = true } label: { Label("Draw Path Figure", systemImage: "point.3.filled.connected.trianglepath.dotted") }
                .disabled(!session.canInsertTable)
            case .symbols:
                Button {
                    session.isSymbolPopoverPresented.toggle()
                } label: {
                    Label("Symbols", systemImage: "globe")
                }
                .help("Insert Symbol (⌥⌘S)")
                .popover(
                    isPresented: Binding(
                        get: { session.isSymbolPopoverPresented },
                        set: { session.isSymbolPopoverPresented = $0 }
                    ),
                    arrowEdge: .bottom
                ) {
                    SymbolGridPopover { symbol in
                        session.insertSymbol(symbol)
                    }
                }
            case .table:
                if session.selectionInTable {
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
                    .menuIndicator(.hidden)
                } else {
                    EditorActionView(.insertTable, session: session)
                }
        }
    }
}


struct RTFTrackChangesToggle: View {
    let session: EditorSession

    var body: some View {
        Toggle(isOn: Bindable(session).isTrackingChanges) {
            Label(session.isTrackingChanges ? String(localized: "Edit Mode") : String(localized: "Review Mode"), systemImage: session.isTrackingChanges ? "pencil.line" : "bubble.and.pencil.rtl")
        }
        .help("Track Changes")
    }
}

struct RTFReviewActionsMenu: View {
    let session: EditorSession

    var body: some View {
        Menu {
            Button("Accept Change at Cursor", systemImage: "plus.viewfinder") {
                session.acceptCurrentChange()
            }
            .disabled(!session.selectionInTrackedChange)
            Button("Accept All Changes", systemImage: "plus.circle") {
                session.acceptAllChanges()
            }
            .disabled(!session.hasTrackedChanges)
            Button("Accept All and Stop Tracking", systemImage: "plus.circle.fill") {
                session.acceptAllChanges()
                session.isTrackingChanges = false
            }
            .disabled(!session.hasTrackedChanges)
            Divider()
            Button("Reject Change at Cursor", systemImage: "xmark.viewfinder") {
                session.rejectCurrentChange()
            }
            .disabled(!session.selectionInTrackedChange)
            Button("Reject All Changes", systemImage: "xmark.circle", role: .destructive) {
                session.rejectAllChanges()
            }
            .disabled(!session.hasTrackedChanges)
            Button("Reject All and Stop Tracking", systemImage: "xmark.circle.fill", role: .destructive) {
                session.rejectAllChanges()
                session.isTrackingChanges = false
            }
            .disabled(!session.hasTrackedChanges)
        } label: {
            Label("Review Changes", systemImage: "questionmark.bubble")
        }
        .menuIndicator(.hidden)
        .help("Accept or reject tracked edits")
    }
}


struct RTFAlignmentTools: View {
    let session: EditorSession

    var body: some View {
        if !session.selectionInTable {
            ControlGroup {
                ForEach(EditorToggle.paragraphAlignments) { EditorToggleView($0, session: session) }
            }
            .controlGroupStyle(.navigation)
        } else if session.selectedColumnAlignment != nil {
            ControlGroup {
                ForEach(EditorToggle.columnAlignments) { EditorToggleView($0, session: session) }
            }
            .controlGroupStyle(.navigation)
        }
    }
}


