//
//  TableOfContentsSidebar.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

//MARK: TABLE OF CONTENTS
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
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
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
