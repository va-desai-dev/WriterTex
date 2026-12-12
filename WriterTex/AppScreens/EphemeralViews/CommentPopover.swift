//
//  CommentPopover.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/5/26.
//


import SwiftUI

struct CommentPopover: View {
    let session: EditorSession
    @State private var replyText: String = ""
    @State private var confirmsDelete = false

    var body: some View {
        // Looked up by id on every read: the thread can be deleted from the
        // sidebar while this is open, which an index binding would crash on.
        if let commentID = session.activeCommentID,
           let comment = session.comments.first(where: { $0.id == commentID }) {

            VStack(alignment: .leading, spacing: 10) {
                // Overlapping comments on the clicked text: page between them.
                if session.commentStack.count > 1, let position = session.commentStack.firstIndex(of: commentID) {
                    HStack {
                        Button { session.showAdjacentComment(-1) } label: { Image(systemName: "chevron.left") }
                            .help("Previous Comment")
                            .fontDesign(.serif)
                        Spacer()
                        Text("Comment \(position + 1) of \(session.commentStack.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fontDesign(.serif)
                        Spacer()
                        Button { session.showAdjacentComment(1) } label: { Image(systemName: "chevron.right") }
                            .help("Next Comment")
                            .fontDesign(.serif)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
                HStack {
                    HStack(spacing: 6) {
                        // The writer's avatar, saved with the comment: not yours.
                        AuthorAvatarView(imageData: comment.authorIcon, author: comment.author, size: 16)
                        Text(comment.author)
                            .font(.caption.weight(.semibold))
                    }
                    Spacer()
                    // Resolving keeps the comment on its text, grayed; Reopen undoes it.
                    if comment.isResolved {
                        Button("Reopen") { session.reopenComment(id: comment.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fontDesign(.serif)
                    } else {
                        Button("Resolve") { session.resolveComment(id: comment.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fontDesign(.serif)
                    }

                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete Comment")
                    .fontDesign(.serif)
                    .confirmationDialog("Delete this comment?", isPresented: $confirmsDelete) {
                        Button("Delete Comment", role: .destructive) { session.deleteComment(id: comment.id) }
                    } message: {
                        Text("The comment, its replies, its highlight and its margin bubble are removed.")
                    }
                }
                if comment.isResolved {
                    Label("Resolved", systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fontDesign(.serif)
                }

                TextField("Write comment...", text: Binding(
                    get: { session.comments.first(where: { $0.id == commentID })?.body ?? "" },
                    set: { session.setCommentBody($0, for: commentID) }
                ), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...6)
                    .fontDesign(.serif)
                    .focusEffectDisabled()

                if !comment.replies.isEmpty {
                    Divider()
                    ForEach(comment.replies) { reply in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                AuthorAvatarView(imageData: reply.authorIcon, author: reply.author, size: 12)
                                Text(reply.author)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .fontDesign(.serif)
                            }
                            Text(reply.body)
                                .font(.caption)
                                .fontDesign(.serif)
                        }
                        .padding(.leading, 6)
                    }
                }

                TextField("Reply and press Return...", text: $replyText)
                    .textFieldStyle(.roundedBorder)
                    .fontDesign(.serif)
                    .font(.caption)
                    .focusEffectDisabled()
                    .onSubmit {
                        session.addReply(to: comment.id, body: replyText)
                        replyText = ""
                    }
            }
            .padding(12)
            .frame(width: 280)
        } else {
            Text("No active comment selected.")
                .font(.caption)
                .fontDesign(.serif)
                .foregroundStyle(.secondary)
                .padding(16)
        }
    }
}
