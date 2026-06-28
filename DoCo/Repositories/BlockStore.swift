//======================================================================
// MARK: - BlockStore.swift
// Purpose: BlockService が必要とする DB I/O を抽象化するプロトコルと、その
//          Supabase 実装。サービス側のロジック（キャッシュ更新・自動アンフォロー・
//          プロフィール結合マッピング）を、実ネットワークなしで単体テストするための seam。
// Path: DoCo/Repositories/BlockStore.swift
//======================================================================

import Foundation
import Supabase

//###########################################################################
// MARK: - Row Models
//###########################################################################

/// `user_blocks` の1行（getBlockedUsers のプロフィール結合に使用）
struct BlockRow: Decodable, Equatable {
    let id: String
    let blocked_id: String
    let created_at: String
}

/// blocked ユーザーの表示用プロフィール行
struct BlockedProfileRow: Decodable, Equatable {
    let id: String
    let display_name: String?
    let avatar_url: String?
}

//###########################################################################
// MARK: - BlockStore Protocol
//###########################################################################

/// BlockService の DB 操作を抽象化。本番は SupabaseBlockStore、テストはモックを注入する。
protocol BlockStore {
    /// 認証中ユーザーの id（`session.user.id.uuidString`。SDK が返す通りの大文字）
    func currentUserId() async throws -> String
    func insertBlock(blockerId: String, blockedId: String) async throws
    func deleteBlock(blockerId: String, blockedId: String) async throws
    func deleteFollow(followerId: String, followingId: String) async throws
    func insertModerationReport(reporterId: String, targetUserId: String) async throws
    func fetchBlockedIds(blockerId: String) async throws -> [String]
    func fetchBlockRows(blockerId: String) async throws -> [BlockRow]
    func fetchProfiles(ids: [String]) async throws -> [BlockedProfileRow]
}

//###########################################################################
// MARK: - Supabase Implementation
//###########################################################################

/// 本番用 BlockStore。BlockService が従来直接行っていたクエリをそのまま移設したもの。
struct SupabaseBlockStore: BlockStore {
    let supabase: SupabaseClient

    func currentUserId() async throws -> String {
        let session = try await supabase.auth.session
        return session.user.id.uuidString
    }

    func insertBlock(blockerId: String, blockedId: String) async throws {
        let data: [String: AnyJSON] = [
            "blocker_id": .string(blockerId),
            "blocked_id": .string(blockedId)
        ]
        try await supabase.from("user_blocks").insert(data).execute()
    }

    func deleteBlock(blockerId: String, blockedId: String) async throws {
        try await supabase.from("user_blocks").delete()
            .eq("blocker_id", value: blockerId)
            .eq("blocked_id", value: blockedId)
            .execute()
    }

    func deleteFollow(followerId: String, followingId: String) async throws {
        try await supabase.from("follows").delete()
            .eq("follower_id", value: followerId)
            .eq("following_id", value: followingId)
            .execute()
    }

    func insertModerationReport(reporterId: String, targetUserId: String) async throws {
        let report: [String: AnyJSON] = [
            "reporter_id": .string(reporterId),
            "target_type": .string("user"),
            "target_id": .string(targetUserId),
            // NOTE: reports_reason_check only permits the standard report reasons; "user_blocked"
            // violated the CHECK so this insert always failed silently (try?), leaving no audit
            // trail. Use the allowed "other" reason; the description marks it as a block event.
            "reason": .string("other"),
            "description": .string("[auto] User was blocked. Content automatically removed from blocker's feed.")
        ]
        try await supabase.from("reports").insert(report).execute()
    }

    func fetchBlockedIds(blockerId: String) async throws -> [String] {
        let result = try await supabase.from("user_blocks")
            .select("blocked_id")
            .eq("blocker_id", value: blockerId)
            .execute()
        struct Row: Decodable { let blocked_id: String }
        let rows = try JSONDecoder().decode([Row].self, from: result.data)
        return rows.map { $0.blocked_id }
    }

    func fetchBlockRows(blockerId: String) async throws -> [BlockRow] {
        let result = try await supabase.from("user_blocks")
            .select("id, blocked_id, created_at")
            .eq("blocker_id", value: blockerId)
            .order("created_at", ascending: false)
            .execute()
        return try JSONDecoder().decode([BlockRow].self, from: result.data)
    }

    func fetchProfiles(ids: [String]) async throws -> [BlockedProfileRow] {
        // Blocked users' profiles are hidden by the mutual-block RLS, so a direct `profiles`
        // query returns nothing. Fetch them through the SECURITY DEFINER RPC that returns
        // only the current user's own blocked users (bypassing that RLS).
        let result = try await supabase.rpc("get_blocked_profiles").execute()
        struct RPCRow: Decodable {
            let blocked_id: String
            let display_name: String?
            let avatar_url: String?
        }
        let rows = (try? JSONDecoder().decode([RPCRow].self, from: result.data)) ?? []
        let wanted = Set(ids.map { $0.lowercased() })
        // デコード失敗は許容して [] にフォールバック（旧実装と同じ挙動）
        return rows
            .filter { wanted.contains($0.blocked_id.lowercased()) }
            .map { BlockedProfileRow(id: $0.blocked_id, display_name: $0.display_name, avatar_url: $0.avatar_url) }
    }
}
