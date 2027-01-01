//
//  FileSidebar.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

struct FileSidebar: View {
    let session: ManuscriptSession
    @ObservedObject var library: BibLibrary
    @ObservedObject var file: ManuscriptFile

    var body: some View {
        List {
            Section("Manuscript") {
                docRow(title: session.title,
                            detail: session.editor.selectedFile?.deletingLastPathComponent().path ?? String(localized: "Not saved yet"),
                            icon: AppModes.files.fileIcon, url: session.editor.selectedFile)
            }
            Section("Bibliography") {
                bibRow
            }
        }
    }

    @ViewBuilder
    private func docRow(title: String, detail: String, icon: Image, url: URL?) ->  some View {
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

    @ViewBuilder
    private var bibRow: some View {
        if library.hasBibliography {
            docRow(title: library.displayName ?? String(localized: "Bibliography"), detail: String(localized: "\(library.entries.count) citations"),
                        icon: Image(systemName: "books.vertical"), url: library.fileURL)
            .contextMenu {
                Button("Choose from Research Library…", action: library.chooseOtherFile)
                Button("Stop Using This Bibliography") { library.select(nil) }
            }
        } else if let missing = file.unreachableBibliography {
            docRow(title: missing, detail: String(localized: "Not available on this Mac"), icon: Image(systemName: "exclamationmark.triangle"), url: nil)
            Button("Locate…", action: library.chooseOtherFile)
        } else {
            Button("Choose Bibliography…", systemImage: "plus", action: library.chooseOtherFile)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
    }
}
