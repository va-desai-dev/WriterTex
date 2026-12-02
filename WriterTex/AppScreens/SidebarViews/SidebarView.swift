//
//  SidebarView.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 10/24/26.
//
import SwiftUI
import UniformTypeIdentifiers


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
    case file, outline
    var id: String { rawValue }
    var title: String {
        switch self {
            case .file: return String(localized: "File")
            case .outline: return String(localized: "Outline")
        }
    }
    var icon: String {
        switch self {
            case .file: return "wrtxfile.svg"
            case .outline: return "list.bullet"
        }
    }
    var nsImage: NSImage? {
        switch self {
            case .file: NSImage(resource: .wrtxfile)
            case .outline: NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        }
    }
}


/// A manuscript window's sidebar: the manuscript and the one .bib it cites.
struct ManuscriptSidebar: View {
    let session: ManuscriptSession
    let editor: EditorSession

    let headings: [DecodedHeading]
    @Binding var selectedTab: SidebarTabs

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
            DocumentRow(title: missing, detail: "Not available on this Mac", icon: Image(systemName: "exclamationmark.triangle"), url: nil)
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
        .scrollContentBackground(.hidden)
        .overlay {
            if model.availableDatasets.isEmpty {
                ContentUnavailableView {
                    Label("No Datasets", systemImage: "tablecells")
                } description: {
                    Text("Import CSV files. They’re copied into the notebook, so it opens the same anywhere.")
                } actions: {
                    Button("Import CSV…") { isImporting = true }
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
