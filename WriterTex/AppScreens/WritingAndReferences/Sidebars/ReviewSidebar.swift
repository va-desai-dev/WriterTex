//
//  ReviewSidebar.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI

//MARK: COMMENT AND REVIEW SIDEBAR
struct ReviewSidebarTab: View {
    let session: EditorSession
    @Binding var confirmsDeleteAll: Bool

    var body: some View {
        let openComments = session.openComments
        List {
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
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar {
                header
            }
        }
        .overlay(alignment: .center) {
            if session.openComments.isEmpty {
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
    }

    private var header: some View {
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
