//======================================================================
// MARK: - CommentService.swift
// Purpose: Comment CRUD with security validation and per-post caching
// Path: DoCo/Repositories/CommentService.swift
//======================================================================

import Foundation
import Combine
import Supabase

@MainActor
class CommentService: ObservableObject {
    static let shared = CommentService()

    @Published var comments: [UUID: [Comment]] = [:]
    @Published var commentCounts: [UUID: Int] = [:]

    private let supabase: SupabaseClient
    private let logger = SecureLogger.shared
    /// カウント読み込み済みのpost_id（ピン再描画のたびの再クエリ防止）
    private var countLoadedPostIds: Set<UUID> = []

    // MARK: - Initialization (with DI support for testing)

    private convenience init() {
        self.init(supabaseClient: supabaseSync)
    }

    init(supabaseClient: SupabaseClient) {
        self.supabase = supabaseClient
    }

    // MARK: - Read Operations

    func getComments(for postId: UUID) -> [Comment] {
        return comments[postId] ?? []
    }

    func getCommentCount(for postId: UUID) -> Int {
        return commentCounts[postId] ?? 0
    }

    //###########################################################################
    // MARK: - Add Comment
    // Overview: Create new comment with security validation
    // Processing: Validate content → Insert to DB → Update local cache
    //###########################################################################

    func addComment(to postId: UUID, content: String, authorId: String, authorName: String) async throws {
        // SECURITY: Validate comment content before insertion.
        // DB側にも CHECK (1..1000文字) があるためクライアントでも同じ上限を守る
        let validation = InputValidator.validatePostContent(content)
        guard validation.isValid, let sanitizedContent = validation.value,
              sanitizedContent.count <= 1000 else {
            logger.warning("Invalid comment content blocked")
            throw AppError.invalidInput(validation.errorMessage ?? "コメントは1000文字以内で入力してください")
        }

        // RLS(user_id = auth.uid())と絶対にズレないよう、書き込みのuser_idは
        // currentUserではなく認証セッションから取る
        let sessionUserId = try await supabase.auth.session.user.id.uuidString.lowercased()
        let commentData: [String: AnyJSON] = [
            "user_id": .string(sessionUserId),
            "post_id": .string(postId.uuidString),
            "content": .string(sanitizedContent)
        ]

        let result = try await supabase
            .from("comments")
            .insert(commentData)
            .select()
            .execute()

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let insertedComments = try decoder.decode([CommentResponse].self, from: result.data)

        guard let insertedComment = insertedComments.first else {
            throw AppError.unknown("Failed to insert comment")
        }

        let comment = Comment(
            id: UUID(uuidString: insertedComment.id) ?? UUID(),
            postId: postId,
            text: sanitizedContent,
            authorName: authorName,
            authorId: authorId,
            createdAt: insertedComment.createdAt
        )

        if comments[postId] == nil {
            comments[postId] = []
        }
        comments[postId]?.append(comment)
        commentCounts[postId] = comments[postId]?.count ?? 0

        logger.info("Comment added successfully for post \(postId)")
    }

    //###########################################################################
    // MARK: - Delete Comment
    // Overview: Delete own comment (RLS enforces ownership server-side)
    //###########################################################################

    func deleteComment(_ comment: Comment) async throws {
        try await supabase
            .from("comments")
            .delete()
            .eq("id", value: comment.id.uuidString)
            .execute()

        comments[comment.postId]?.removeAll { $0.id == comment.id }
        commentCounts[comment.postId] = comments[comment.postId]?.count ?? 0
        logger.info("Comment deleted: \(comment.id)")
    }

    //###########################################################################
    // MARK: - Load Comments
    // Overview: Fetch all comments for a post (author name embedded via FK)
    //###########################################################################

    func loadComments(for postId: UUID) async {
        do {
            let result = try await supabase
                .from("comments")
                .select("id,user_id,post_id,content,created_at,profiles!comments_user_id_fkey(display_name,avatar_url)")
                .eq("post_id", value: postId.uuidString)
                .order("created_at", ascending: true)
                .execute()

            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = .iso8601
            let commentResponses = try decoder.decode([CommentResponse].self, from: result.data)

            let loadedComments = commentResponses.compactMap { response -> Comment? in
                guard let commentId = UUID(uuidString: response.id) else { return nil }
                return Comment(
                    id: commentId,
                    postId: postId,
                    text: response.content,
                    authorName: response.profiles?.displayName ?? "ユーザー",
                    authorId: response.userId,
                    authorAvatarUrl: response.profiles?.avatarUrl,
                    createdAt: response.createdAt
                )
            }

            comments[postId] = loadedComments
            commentCounts[postId] = loadedComments.count
            countLoadedPostIds.insert(postId)
        } catch {
            logger.error("Failed to load comments: \(error.localizedDescription)")
            if comments[postId] == nil {
                comments[postId] = []
                commentCounts[postId] = 0
            }
        }
    }

    //###########################################################################
    // MARK: - Load Comment Counts (batch, for map pins)
    //###########################################################################

    func loadCommentCounts(for posts: [Post]) async {
        let newIds = posts.map(\.id).filter { !countLoadedPostIds.contains($0) }
        guard !newIds.isEmpty else { return }
        newIds.forEach { countLoadedPostIds.insert($0) }

        let idStrings = newIds.map(\.uuidString)
        do {
            // いいねと同じく、件数はサーバー側集計(migration 009)。
            // 行を全部引くとPostgRESTの返却上限に当たって件数が過少になる
            let counts = try await fetchCommentCounts(postIds: idStrings)
            for id in newIds {
                commentCounts[id] = counts[id] ?? 0
            }
        } catch {
            newIds.forEach { countLoadedPostIds.remove($0) }
            logger.error("Failed to load comment counts: \(error.localizedDescription)")
        }
    }

    /// 投稿ごとのコメント数。migration 009 のRPCを使い、未適用の環境では
    /// 従来の行カウントにフォールバックする
    private func fetchCommentCounts(postIds: [String]) async throws -> [UUID: Int] {
        struct CountRow: Decodable {
            let post_id: UUID
            let comment_count: Int
        }
        do {
            let result = try await supabase
                .rpc("post_engagement_counts", params: ["post_ids": postIds])
                .execute()
            let rows = try JSONDecoder().decode([CountRow].self, from: result.data)
            return Dictionary(uniqueKeysWithValues: rows.map { ($0.post_id, $0.comment_count) })
        } catch {
            logger.warning("post_engagement_counts unavailable, counting rows instead: \(error.localizedDescription)")
            struct Row: Decodable { let post_id: UUID }
            let result = try await supabase
                .from("comments")
                .select("post_id")
                .in("post_id", values: postIds)
                .execute()
            let rows = try JSONDecoder().decode([Row].self, from: result.data)
            var counts: [UUID: Int] = [:]
            for row in rows { counts[row.post_id, default: 0] += 1 }
            return counts
        }
    }

    /// サインアウトや強制リフレッシュ用の全クリア
    func reset() {
        comments.removeAll()
        commentCounts.removeAll()
        countLoadedPostIds.removeAll()
    }
}

// MARK: - Response Models

private struct CommentResponse: Decodable {
    let id: String
    let userId: String
    let postId: String
    let content: String
    let createdAt: Date
    let profiles: ProfileResponse?

    struct ProfileResponse: Decodable {
        let displayName: String?
        let avatarUrl: String?
    }
}
