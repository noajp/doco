//======================================================================
// MARK: - CommentView.swift
// Purpose: Comment sheet for viewing and adding comments to a post
// Path: DoCo/Views/Components/CommentView.swift
//======================================================================

import SwiftUI
import CoreLocation

struct CommentView: View {
    let post: Post
    @EnvironmentObject var commentService: CommentService
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var blockService: BlockService
    @State private var newCommentText = ""
    @State private var isSubmitting = false
    @State private var reportTargetCommentId: UUID?
    @State private var showingReport = false
    @State private var showingError = false
    @State private var errorMessage = "Failed to post comment. Please try again."
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header: タイトルのみ。閉じる操作はプルダウン
            // (presentationDragIndicator)に任せるので✕ボタンは置かない
            Text("Comments")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .padding(.top, 18)
                .padding(.bottom, 12)

            // Comments list
            commentsList

            Divider()
                .overlay(Color.white.opacity(0.15))

            // Comment input
            commentInputView
        }
        .background(MinimalDesign.Colors.background)
        .task {
            await commentService.loadComments(for: post.id)
        }
        .sheet(isPresented: $showingReport) {
            if let commentId = reportTargetCommentId {
                ReportView(targetType: "comment", targetId: commentId.uuidString)
            }
        }
        .alert("Error", isPresented: $showingError) {
            Button("OK") { }
        } message: {
            Text(errorMessage)
        }
    }

    /// ブロック中ユーザーのコメントを除外（クライアント側フィルタ、投稿と同じ方針）
    private var visibleComments: [Comment] {
        commentService.getComments(for: post.id).filter {
            !blockService.isBlocked(userId: $0.authorId)
        }
    }

    private var commentsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                // ヘッダーとの間に余白を取り、最初のコメントを少し下から始める
                Color.clear.frame(height: 12)
                let comments = visibleComments

                if comments.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "message")
                            .font(.system(size: 40))
                            .foregroundColor(.white.opacity(0.3))

                        Text("No comments yet")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.6))

                        Text("Be the first to comment")
                            .font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    ForEach(comments) { comment in
                        commentRow(comment: comment)
                            .contextMenu {
                                if isOwnComment(comment) {
                                    Button(role: .destructive) {
                                        Task {
                                            do {
                                                try await commentService.deleteComment(comment)
                                            } catch {
                                                // 失敗を黙って捨てると、消えないコメントを前に
                                                // ユーザーが何度も操作することになる
                                                errorMessage = "Failed to delete comment. Please try again."
                                                showingError = true
                                            }
                                        }
                                    } label: {
                                        Label("Delete Comment", systemImage: "trash")
                                    }
                                } else {
                                    Button(role: .destructive) {
                                        reportTargetCommentId = comment.id
                                        showingReport = true
                                    } label: {
                                        Label("Report Comment", systemImage: "flag")
                                    }
                                }
                            }
                    }
                }
            }
            .padding()
        }
    }

    private func isOwnComment(_ comment: Comment) -> Bool {
        guard let myId = authManager.currentUser?.id else { return false }
        return comment.authorId.lowercased() == myId.lowercased()
    }

    private func commentRow(comment: Comment) -> some View {
        HStack(alignment: .top, spacing: 12) {
            commentAvatar(for: comment)
                .frame(width: 32, height: 32)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(comment.authorName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)

                    Spacer()

                    Text(timeAgoText(from: comment.createdAt))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.5))
                }

                Text(comment.text)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.leading)
            }

            Spacer()
        }
    }

    /// コメント投稿者のアバター。未設定・読み込み失敗時はイニシャルにフォールバック
    @ViewBuilder
    private func commentAvatar(for comment: Comment) -> some View {
        if let urlString = comment.authorAvatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    commentInitial(for: comment)
                }
            }
        } else {
            commentInitial(for: comment)
        }
    }

    private func commentInitial(for comment: Comment) -> some View {
        Circle()
            .fill(MinimalDesign.Colors.secondaryBackground)
            .overlay(
                Text(String(comment.authorName.prefix(1)).uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
            )
    }

    private var commentInputView: some View {
        HStack(spacing: 12) {
            TextField("", text: $newCommentText, prompt: Text("Add a comment...").foregroundColor(.white.opacity(0.4)), axis: .vertical)
                .lineLimit(1...4)
                .font(.system(size: 14))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(MinimalDesign.Colors.secondaryBackground)
                .cornerRadius(18)
                // 薄い枠線で入力欄を背景から浮かせる
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )

            Button(action: submitComment) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 28))
                    .foregroundColor(canSubmit ? .white : .white.opacity(0.3))
            }
            .disabled(!canSubmit || isSubmitting)
        }
        .padding()
    }

    private var canSubmit: Bool {
        !newCommentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitComment() {
        guard canSubmit, !isSubmitting else { return }
        guard let userId = authManager.currentUser?.id else { return }

        let trimmedText = newCommentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        isSubmitting = true

        Task {
            do {
                try await commentService.addComment(
                    to: post.id,
                    content: trimmedText,
                    authorId: userId,
                    authorName: "あなた"
                )
                // 表示名はprofiles結合が正なので、投稿直後にサーバーから読み直して
                // ローカルエコーの仮名を上書きする
                await commentService.loadComments(for: post.id)

                newCommentText = ""
                isSubmitting = false
            } catch {
                isSubmitting = false
                // 既定文言に戻してから上書きする。これが無いと、前回の
                // 文字数エラーの文言が通信エラー時にそのまま表示される
                errorMessage = (error as? AppError)?.localizedDescription
                    ?? "Failed to post comment. Please try again."
                showingError = true
            }
        }
    }

    // 相対時刻は既存のTimeFormatter(ja/en対応)を使う
    private func timeAgoText(from date: Date) -> String {
        TimeFormatter.timeAgoString(from: date)
    }
}
