//======================================================================
// MARK: - LikeService.swift
// Purpose: Handle post like/unlike operations with optimistic UI updates
// Path: DoCo/Repositories/LikeService.swift
//======================================================================

import Foundation
import Combine
import Supabase

@MainActor
class LikeService: ObservableObject {
    static let shared = LikeService()

    @Published var likedPosts: Set<UUID> = []
    @Published var likeCounts: [UUID: Int] = [:]

    private let supabase: SupabaseClient
    private let logger = SecureLogger.shared
    /// すでに読み込み済みのpost_id（マップのピン再描画のたびに同じ投稿を
    /// 再クエリしない。強制更新したい場合はrefreshLikesを使う）
    private var loadedPostIds: Set<UUID> = []
    /// post_idごとの進行中の同期。連打を順番に処理するために保持する
    private var syncTasks: [UUID: Task<Void, Never>] = [:]

    // MARK: - Initialization (with DI support for testing)

    private convenience init() {
        self.init(supabaseClient: supabaseSync)
    }

    init(supabaseClient: SupabaseClient) {
        self.supabase = supabaseClient
    }

    //###########################################################################
    // MARK: - Toggle Like
    // Overview: Like or unlike a post with optimistic UI update
    // Processing: Update UI immediately → Sync to DB → Revert if failed
    //###########################################################################

    @discardableResult
    func toggleLike(for post: Post, userId: String) -> Bool {
        let postId = post.id
        let wasLiked = likedPosts.contains(postId)

        // Optimistic UI update
        if wasLiked {
            likedPosts.remove(postId)
            likeCounts[postId] = max(0, (likeCounts[postId] ?? 0) - 1)
        } else {
            likedPosts.insert(postId)
            likeCounts[postId] = (likeCounts[postId] ?? 0) + 1
        }

        // 投稿ごとに直列化する。以前はタップのたびに独立したTaskを起こしており、
        // 素早い連打でINSERTとDELETEの到達順が入れ替わると、UIは「未いいね」なのに
        // DBには行が残る(またはその逆)状態になった
        let previous = syncTasks[postId]
        syncTasks[postId] = Task { [weak self] in
            _ = await previous?.value
            guard let self else { return }
            await self.syncLike(postId: postId, shouldBeLiked: !wasLiked)
        }

        return !wasLiked
    }

    /// 直列化されたいいね同期の実体。呼ばれた時点の「望ましい状態」を送る
    private func syncLike(postId: UUID, shouldBeLiked: Bool) async {
        do {
            if shouldBeLiked {
                try await likePost(postId: postId)
            } else {
                try await unlikePost(postId: postId)
            }
        } catch {
            // 失敗したぶんだけ楽観的更新を巻き戻す
            if shouldBeLiked {
                likedPosts.remove(postId)
                likeCounts[postId] = max(0, (likeCounts[postId] ?? 0) - 1)
            } else {
                likedPosts.insert(postId)
                likeCounts[postId] = (likeCounts[postId] ?? 0) + 1
            }
            logger.error("Failed to toggle like: \(error.localizedDescription)")
        }
    }

    // MARK: - Database Operations

    /// RLS(user_id = auth.uid())と絶対にズレないよう、書き込みのuser_idは
    /// currentUserではなく認証セッションから取る（postsのINSERTと同じ方針）
    private func sessionUserId() async throws -> String {
        try await supabase.auth.session.user.id.uuidString.lowercased()
    }

    private func likePost(postId: UUID) async throws {
        let likeData: [String: AnyJSON] = [
            "user_id": .string(try await sessionUserId()),
            "post_id": .string(postId.uuidString)
        ]

        try await supabase
            .from("likes")
            .insert(likeData)
            .execute()

        logger.info("Post liked successfully: post_id=\(postId)")
    }

    private func unlikePost(postId: UUID) async throws {
        try await supabase
            .from("likes")
            .delete()
            .eq("user_id", value: try await sessionUserId())
            .eq("post_id", value: postId.uuidString)
            .execute()

        logger.info("Post unliked successfully: post_id=\(postId)")
    }

    //###########################################################################
    // MARK: - Load Likes
    // Overview: Batch-fetch like counts and the user's liked set for posts.
    // Processing: One IN query for counts + one for own likes (map pins call
    //             this per visible batch, so per-post queries would be N+1)
    //###########################################################################

    func loadLikes(for posts: [Post], userId: String?) async {
        let newIds = posts.map(\.id).filter { !loadedPostIds.contains($0) }
        guard !newIds.isEmpty else { return }
        newIds.forEach { loadedPostIds.insert($0) }

        let idStrings = newIds.map(\.uuidString)
        do {
            struct LikeRow: Decodable {
                let post_id: UUID
                let user_id: UUID
            }
            let result = try await supabase
                .from("likes")
                .select("post_id,user_id")
                .in("post_id", values: idStrings)
                .execute()

            let rows = try JSONDecoder().decode([LikeRow].self, from: result.data)

            var counts: [UUID: Int] = [:]
            var mine: Set<UUID> = []
            let myId = userId.flatMap { UUID(uuidString: $0) }
            for row in rows {
                counts[row.post_id, default: 0] += 1
                if let myId, row.user_id == myId {
                    mine.insert(row.post_id)
                }
            }
            for id in newIds {
                likeCounts[id] = counts[id] ?? 0
                if mine.contains(id) {
                    likedPosts.insert(id)
                }
            }
        } catch {
            // 読み込み失敗分は未ロード扱いに戻す（次回表示で再試行される）
            newIds.forEach { loadedPostIds.remove($0) }
            logger.error("Failed to load likes: \(error.localizedDescription)")
        }
    }

    /// サインアウトや強制リフレッシュ用の全クリア
    func reset() {
        // 進行中の同期は前ユーザーのセッション前提なので必ず止める
        syncTasks.values.forEach { $0.cancel() }
        syncTasks.removeAll()
        likedPosts.removeAll()
        likeCounts.removeAll()
        loadedPostIds.removeAll()
    }

    // MARK: - Query Methods

    func isLiked(_ postId: UUID) -> Bool {
        return likedPosts.contains(postId)
    }

    func getLikeCount(for postId: UUID) -> Int {
        return likeCounts[postId] ?? 0
    }
}
