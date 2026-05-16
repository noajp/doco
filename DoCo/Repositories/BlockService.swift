//======================================================================
// MARK: - BlockService.swift
// Purpose: Handle user blocking for App Store compliance
// Path: DoCo/Repositories/BlockService.swift
//======================================================================

import Foundation
import SwiftUI
import Combine
import Supabase

//###########################################################################
// MARK: - Blocked User Info
//###########################################################################

struct BlockedUserInfo: Identifiable {
    let id: String
    let userId: String
    let displayName: String
    let avatarUrl: String?
    let blockedAt: Date
}

//###########################################################################
// MARK: - BlockService Class
// Function: BlockService
// Overview: Manages user blocking with local cache for fast UI checks
// Processing: Load blocks → Cache IDs → Block/Unblock → Update cache
//###########################################################################

@MainActor
class BlockService: ObservableObject {
    static let shared = BlockService()

    // MARK: - Published Properties
    @Published var blockedUserIds: Set<String> = []

    // MARK: - Dependencies
    private let supabase: SupabaseClient
    private let logger = SecureLogger.shared

    // MARK: - Initialization
    private convenience init() {
        self.init(supabaseClient: supabaseSync)
    }

    init(supabaseClient: SupabaseClient) {
        self.supabase = supabaseClient
    }

    //###########################################################################
    // MARK: - Load Blocked Users
    // Function: loadBlockedUsers
    // Overview: Fetch all blocked user IDs from DB and cache locally
    // Processing: Query user_blocks → Extract IDs → Update Set
    //###########################################################################

    func loadBlockedUsers() async {
        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            let result = try await supabase
                .from("user_blocks")
                .select("blocked_id")
                .eq("blocker_id", value: userId)
                .execute()

            struct BlockRecord: Decodable {
                let blocked_id: String
            }

            let decoder = JSONDecoder()
            let records = try decoder.decode([BlockRecord].self, from: result.data)
            blockedUserIds = Set(records.map { $0.blocked_id })

            logger.info("Loaded \(blockedUserIds.count) blocked users")

        } catch {
            logger.error("Failed to load blocked users: \(error.localizedDescription)")
        }
    }

    //###########################################################################
    // MARK: - Block User
    // Function: blockUser
    // Overview: Block a user and remove from followers/following
    // Processing: Insert block → Update cache → Unfollow mutually → Remove posts from cache
    //###########################################################################

    func blockUser(userId: String) async -> Bool {
        do {
            let session = try await supabase.auth.session
            let currentUserId = session.user.id.uuidString.lowercased()
            let blockedId = userId.lowercased()

            let blockData: [String: AnyJSON] = [
                "blocker_id": .string(currentUserId),
                "blocked_id": .string(blockedId)
            ]

            try await supabase
                .from("user_blocks")
                .insert(blockData)
                .execute()

            // Update local cache
            blockedUserIds.insert(blockedId)

            // Auto-unfollow in both directions
            await autoUnfollow(currentUserId: currentUserId, blockedUserId: blockedId)

            // Remove blocked user's posts from PostService cache
            PostService.shared.posts.removeAll { $0.authorId.lowercased() == userId.lowercased() }

            // モデレーション用: ブロックイベントをreportsテーブルに自動記録（開発者に通知）
            let moderationReport: [String: AnyJSON] = [
                "reporter_id": .string(currentUserId),
                "target_type": .string("user"),
                "target_id": .string(userId),
                "reason": .string("user_blocked"),
                "description": .string("User was blocked. Content automatically removed from blocker's feed.")
            ]
            _ = try? await supabase
                .from("reports")
                .insert(moderationReport)
                .execute()

            logger.info("User blocked and moderation log created")
            return true

        } catch {
            logger.error("Failed to block user: \(error.localizedDescription)")
            return false
        }
    }

    //###########################################################################
    // MARK: - Unblock User
    // Function: unblockUser
    // Overview: Remove a user block
    // Processing: Delete from DB → Remove from cache
    //###########################################################################

    func unblockUser(userId: String) async -> Bool {
        do {
            let session = try await supabase.auth.session
            let currentUserId = session.user.id.uuidString

            try await supabase
                .from("user_blocks")
                .delete()
                .eq("blocker_id", value: currentUserId)
                .eq("blocked_id", value: userId)
                .execute()

            // Update local cache
            blockedUserIds.remove(userId)

            logger.info("User unblocked: \(userId)")
            return true

        } catch {
            logger.error("Failed to unblock user: \(error.localizedDescription)")
            return false
        }
    }

    //###########################################################################
    // MARK: - Check Block Status
    // Function: isBlocked
    // Overview: Synchronous check if a user is blocked (for UI rendering)
    // Processing: Check local cache Set
    //###########################################################################

    func isBlocked(userId: String) -> Bool {
        return blockedUserIds.contains(userId)
    }

    //###########################################################################
    // MARK: - Get Blocked Users List
    // Function: getBlockedUsers
    // Overview: Fetch blocked users with profile info for settings screen
    // Processing: Query user_blocks joined with profiles → Return list
    //###########################################################################

    func getBlockedUsers() async -> [BlockedUserInfo] {
        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            // Step 1: Get blocked user IDs
            let blockResult = try await supabase
                .from("user_blocks")
                .select("id, blocked_id, created_at")
                .eq("blocker_id", value: userId)
                .order("created_at", ascending: false)
                .execute()

            struct BlockRecord: Decodable {
                let id: String
                let blocked_id: String
                let created_at: String
            }

            let records = try JSONDecoder().decode([BlockRecord].self, from: blockResult.data)
            guard !records.isEmpty else { return [] }

            // Step 2: Fetch profiles for blocked users
            let blockedIds = records.map { $0.blocked_id }
            let profileResult = try await supabase
                .from("profiles")
                .select("id, display_name, avatar_url")
                .in("id", values: blockedIds)
                .execute()

            struct ProfileInfo: Decodable {
                let id: String
                let display_name: String?
                let avatar_url: String?
            }

            let profiles = (try? JSONDecoder().decode([ProfileInfo].self, from: profileResult.data)) ?? []
            let profileMap = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })

            let dateFormatter = ISO8601DateFormatter()
            dateFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

            return records.map { record in
                let profile = profileMap[record.blocked_id]
                return BlockedUserInfo(
                    id: record.id,
                    userId: record.blocked_id,
                    displayName: profile?.display_name ?? "Unknown User",
                    avatarUrl: profile?.avatar_url,
                    blockedAt: dateFormatter.date(from: record.created_at) ?? Date()
                )
            }

        } catch {
            logger.error("Failed to get blocked users list: \(error.localizedDescription)")
            return []
        }
    }

    //###########################################################################
    // MARK: - Auto Unfollow
    // Function: autoUnfollow
    // Overview: Remove follow relationships in both directions when blocking
    // Processing: Delete from follows where either user follows the other
    //###########################################################################

    private func autoUnfollow(currentUserId: String, blockedUserId: String) async {
        let currentId = currentUserId.lowercased()
        let blockedId = blockedUserId.lowercased()

        do {
            // Remove current user following blocked user
            try await supabase
                .from("follows")
                .delete()
                .eq("follower_id", value: currentId)
                .eq("following_id", value: blockedId)
                .execute()

            // Remove blocked user following current user
            try await supabase
                .from("follows")
                .delete()
                .eq("follower_id", value: blockedId)
                .eq("following_id", value: currentId)
                .execute()

            // Invalidate FollowManager cache
            FollowManager.shared.invalidateCache(for: blockedUserId)

            logger.info("Auto-unfollowed after block: \(blockedUserId)")

        } catch {
            logger.error("Failed to auto-unfollow: \(error.localizedDescription)")
        }
    }
}
