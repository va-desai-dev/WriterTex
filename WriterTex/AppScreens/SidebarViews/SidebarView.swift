//
//  SidebarView.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 10/24/26.
//
import SwiftUI
import UniformTypeIdentifiers
import TipKit


struct TableOfContentsSidebar: View {
    let headings: [DecodedHeading]
    let session: ManuscriptSession
    @State private var selectedHeaderID: UUID?
    @State private var expandedIDs: Set<Int> = []
    @State private var collapsedIDs: Set<Int> = []
    /// The manuscript editor's session, which scrolls a tapped heading into view.
    let editor: EditorSession
    @State private var isExpanded = false
    // Computes visible rows directly from headings minus anything the user manually collapsed.
    // Because we track `collapsedIDs` (starts empty), EVERYTHING starts 100% expanded on frame 1!
    private var visibleRows: [FlattenedHeading] {
        let tree = HeadingNode.buildTree(from: headings)
        return HeadingNode.flatten(tree, collapsedIDs: collapsedIDs)
    }

    var body: some View {
        List(visibleRows) { row in
            HStack(spacing: 6) {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        if collapsedIDs.contains(row.id) {
                            collapsedIDs.remove(row.id)
                        } else {
                            collapsedIDs.insert(row.id)
                        }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(row.hasChildren ? Color.secondary : Color.clear)
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Text(row.heading.text)
                    .font(fontForLevel(row.heading.level))
                    .foregroundStyle(row.heading.level >= 5 ? .secondary : .primary)
                    .lineLimit(1)
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editor.jump(to: row.heading.location)
                    }

            }
            .padding(.leading, CGFloat(row.depth) * 14)
        }
        .listStyle(.inset)
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.researchAndEditor(.manuscriptOutline))
                .frame(maxWidth: .infinity)
        }
    }

    private func fontForLevel(_ level: Int) -> Font {
        switch level {
        case 1: return .system(.title2).bold()
        case 2: return .system(.title3).weight(.semibold)
        case 3: return .system(.headline).weight(.medium)
        case 4: return .system(.subheadline).weight(.semibold)
        case 5: return .system(.callout).italic()
        case 6: return .system(.footnote).italic()
        default: return .system(.body)
        }
    }
}

enum SidebarTabs: String, CaseIterable, Identifiable {
    case file, outline, review
    var id: String { rawValue }
    var title: String {
        switch self {
            case .file: return String(localized: "File")
            case .outline: return String(localized: "Outline")
            case .review: return String(localized: "Review")
        }
    }
    var icon: String {
        switch self {
            case .file: return "wrtxfile.svg"
            case .outline: return "list.bullet"
            case .review: return "bubble.and.pencil.rtl"
        }
    }
    var nsImage: NSImage? {
        switch self {
            case .file: NSImage(resource: .wrtxfile)
            case .outline: NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            case .review: NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        }
    }
}

struct ReviewSidebarTab: View {
    let session: EditorSession

    var body: some View {
        let openComments = session.openComments
        ForEach(openComments) { comment in
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    AuthorAvatarView(imageData: comment.authorIcon, author: comment.author, size: 16)
                    Text(comment.author)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button {
                        session.resolveComment(id: comment.id)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                    .help("Resolve")
                }
                Text(comment.body.isEmpty ? String(localized: "Empty note...") : comment.body)
                    .font(.caption)
                    .foregroundStyle(comment.body.isEmpty ? .tertiary : .primary)
                    .lineLimit(3)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(
                AppTheme.shared.secondary.opacity(0.4),
                in: RoundedRectangle(
                    cornerRadius: 8,
                    style: .continuous
                )
            )
            .onTapGesture {
                session.showComment(id: comment.id)
            }
        }
    }
}

struct CommentSidebarHeader: View {
    let session: EditorSession

    @Binding var confirmsDeleteAll: Bool


    var body: some View {
        HStack {
            Text("Comments")
                .font(.headline)
                .fontWeight(.bold)
                .lineLimit(1)
                .truncationMode(.tail)
                .help("Comments")
            Spacer()
            DynamicLiquidGlassStrip {
                Toggle(isOn: Bindable(session).isTrackingChanges) {
                    Label(session.isTrackingChanges ? String(localized: "Edit Mode") : String(localized: "Review Mode"), systemImage: session.isTrackingChanges ? "pencil.line" : "bubble.and.pencil.rtl")
                }
                .toggleStyle(.button)
                .buttonStyle(.glassSegment)
                .help("Track Changes")
                Menu {
                    Button("Resolve All Comments") {
                        session.resolveAllComment(ids: session.openComments.map(\.id))
                    }
                    .disabled(session.openComments.isEmpty)
                    // Resolved comments too: deleting is what removes a comment for good.
                    Button("Delete All Comments", role: .destructive) {
                        confirmsDeleteAll = true
                    }
                    .disabled(session.anchoredComments.isEmpty)

                } label: {
                    Label("Comment Options", systemImage: "ellipses.bubble")
                }
                .confirmationDialog("Delete all comments?", isPresented: $confirmsDeleteAll) {
                    Button("Delete All Comments", role: .destructive) {
                        session.deleteAllComments(ids: session.anchoredComments.map(\.id))
                    }
                } message: {
                    Text("Every comment, open or resolved, is removed with its replies, highlight and margin bubble.")
                }
            }
            .buttonStyle(.glassSegment)
            Button {
                session.addCommentAtSelection()
            } label: {
                Label("Add Comment", systemImage: "plus.bubble")
            }
            .buttonStyle(.glassButton)
        }
    }
}




/// A manuscript window's sidebar: the manuscript and the one .bib it cites.
struct ManuscriptSidebar: View {
    let session: ManuscriptSession
    let editor: EditorSession
    let headings: [DecodedHeading]
    @Binding var selectedTab: SidebarTabs
    @State private var confirmsDeleteAll = false


    var body: some View {
        Group {
            switch selectedTab {
                case .file:
                    List {
                        Section("Manuscript") {
                            DocumentRow(title: session.title,
                                        detail: session.editor.selectedFile?.deletingLastPathComponent().path ?? String(localized: "Not saved yet"),
                                        icon: AppModes.files.fileIcon, url: session.editor.selectedFile)
                        }
                        Section("Bibliography") {
                            ManuscriptBibliographyRow(library: session.bibliography, file: session.file)
                        }
                    }
                case .outline:
                    TableOfContentsSidebar(
                        headings: headings,
                        session: session,
                        editor: editor
                    )
                case .review:
                    List {
                        ReviewSidebarTab(session: editor)
                    }
                    .overlay(alignment: .center) {
                        if editor.openComments.isEmpty {
                            ContentUnavailableView("No Unresolved Comments", systemImage: "checkmark.bubble.fill")
                                .frame(
                                    maxWidth: .infinity,
                                    maxHeight: .infinity,
                                    alignment: .init(horizontal: .center, vertical: .center)
                                )
                        }
                    }
                    .overlay(alignment: .top) {
                        InlineTipBanner(tip: AppTip.researchAndEditor(.reviewComments))
                            .frame(maxWidth: .infinity)
                    }
                    .safeAreaBarOrInset(edge: .top) {
                        PaneBar {
                            CommentSidebarHeader(
                                session: editor,
                                confirmsDeleteAll: $confirmsDeleteAll
                            )
                        }
                    }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }
}

private struct ManuscriptBibliographyRow: View {
    @ObservedObject var library: BibLibrary
    @ObservedObject var file: ManuscriptFile

    var body: some View {
        if library.hasBibliography {
            DocumentRow(title: library.displayName ?? String(localized: "Bibliography"), detail: String(localized: "\(library.entries.count) citations"),
                        icon: Image(systemName: "books.vertical"), url: library.fileURL)
                .contextMenu {
                    Button("Choose from Research Library…", action: library.chooseOtherFile)
                    Button("Stop Using This Bibliography") { library.select(nil) }
                }
        } else if let missing = file.unreachableBibliography {
            DocumentRow(title: missing, detail: String(localized: "Not available on this Mac"), icon: Image(systemName: "exclamationmark.triangle"), url: nil)
            Button("Locate…", action: library.chooseOtherFile)
        } else {
            Button("Choose Bibliography…", systemImage: "plus", action: library.chooseOtherFile)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
    }
}

/// One file: its name, a line of detail, and Reveal in Finder when it has a place on disk.
struct DocumentRow: View {
    let title: String
    let detail: String
    let icon: Image
    let url: URL?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.removingPathExtension).lineLimit(1).truncationMode(.tail)
                    .font(.headline).bold()
            }
        } icon: {
            icon
        }
        .help(url?.path.removingPathExtension ?? title.removingPathExtension)
        .contextMenu {
            if let url {
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }
}

/// A notebook window's sidebar: the datasets packaged in the notebook.
struct NotebookSidebar: View {
    let model: NotebookModel
    @Binding var selection: String?
    @Binding var showsNotebook: Bool
    @Binding var isImporting: Bool
    @State private var importFailure: String?
    @State private var pendingRemoval: String?

    var body: some View {
        List(selection: $selection) {
            Section("Datasets") {
                ForEach(model.availableDatasets, id: \.self) { name in
                    Label(name.removingPathExtension, systemImage: "tablecells")
                        .tag(name)
                        .contextMenu {
                            Button("Duplicate") {
                                if let copy = model.duplicateDataset(name.removingPathExtension) {
                                    selection = copy
                                }
                            }
                            .disabled(model.availableDatasets.count >= NotebookPackage.datasetLimit)
                            Button("Remove from Notebook…", role: .destructive) {
                                pendingRemoval = name.removingPathExtension
                            }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay(alignment: .top) {
            InlineTipBanner(tip: AppTip.analysisNotebook(.sidebar))
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if model.availableDatasets.isEmpty {
                ContentUnavailableView {
                    Label("No Datasets", systemImage: "tablecells")
                } description: {
                    Text("Import CSV files. They’re copied into the notebook, so it opens the same anywhere.")
                } actions: {
                    Button { isImporting = true } label: {
                        HStack {
                            Label("Import CSV", image: "table.fill.plus")
                        }
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(.glassTitleButton)
                }
            }
        }
        // Picking a dataset shows its table; the toggle goes back to the steps.
        .onChange(of: selection) { if selection != nil { showsNotebook = false } }
        .onChange(of: model.availableDatasets) {
            if let selection, !model.availableDatasets.contains(selection) { self.selection = nil }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText], allowsMultipleSelection: true) { result in
            switch result {
                case .success(let urls): Task { importFailure = await model.importDatasets(urls) }
                case .failure(let error): importFailure = error.localizedDescription
            }
        }
        .alert("Couldn’t Import Everything", isPresented: Binding(
            get: { importFailure != nil }, set: { if !$0 { importFailure = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: { Text(importFailure ?? "") }
            .confirmationDialog("Remove “\(pendingRemoval ?? "")” from the notebook?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let pendingRemoval { model.removeDatasets([pendingRemoval]) }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Steps that read it stay and report it missing. Edit ▸ Undo brings it back.")
        }
    }
}
