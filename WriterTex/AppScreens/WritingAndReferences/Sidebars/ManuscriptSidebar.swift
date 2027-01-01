//
//  ManuscriptSidebar.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 10/24/26.
//
import SwiftUI
import UniformTypeIdentifiers
import TipKit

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
                    FileSidebar(
                        session: session,
                        library: session.bibliography,
                        file: session.file
                    )
                case .outline:
                    TableOfContentsSidebar(
                        headings: headings,
                        session: session,
                        editor: editor
                    )
                case .review:
                        ReviewSidebarTab(session: editor, confirmsDeleteAll: $confirmsDeleteAll)
            }
        }
    }
}
