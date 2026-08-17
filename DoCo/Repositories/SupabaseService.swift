//======================================================================
// MARK: - SupabaseService.swift
// Purpose: Supabase database operations for posts, profiles, and related metadata
// Path: DoCo/Services/SupabaseService.swift
//======================================================================

import Foundation
import Supabase
import CoreLocation
import Combine

@MainActor
class SupabaseService: ObservableObject {
    static let shared = SupabaseService()

    private let secureConfig = SecureConfig.shared
    private let secureLogger = SecureLogger.shared

    // Supabase client (sync accessor to avoid async init in singleton)
    private let supabaseClient: SupabaseClient

    @Published var posts: [Post] = []
    @Published var isLoading = false
    @Published var error: String?

    /// ユーザーIDをログ用にマスク（先頭8文字のみ表示）
    private func maskedId(_ id: String) -> String {
        if id.count > 8 { return "\(id.prefix(8))..." }
        return id
    }

    private init() {
        // Use sync client for singleton construction
        supabaseClient = SupabaseManager.shared.syncClient
    }

    // MARK: - Follow/Unfollow

    /// Follow a user
    func followUser(userId: String) async -> Bool {
        secureLogger.info("Following user: \(maskedId(userId))")

        do {
            // Get current user ID - prefer AuthManager for development mode support
            guard let currentUserIdString = AuthManager.shared.currentUser?.id,
                  let currentUserId = UUID(uuidString: currentUserIdString) else {
                secureLogger.warning("No authenticated user found")
                return false
            }

            secureLogger.info("Follow: currentUserId=\(maskedId(currentUserId.uuidString)), targetUserId=\(maskedId(userId))")

            guard let followingUUID = UUID(uuidString: userId) else {
                secureLogger.warning("Invalid user ID format: \(userId)")
                return false
            }

            // Prevent following blocked users
            if BlockService.shared.isBlocked(userId: followingUUID.uuidString) {
                secureLogger.warning("Cannot follow a blocked user")
                await MainActor.run {
                    self.error = "このユーザーをフォローできません"
                }
                return false
            }

            // Prevent self-follow
            if currentUserId.uuidString.lowercased() == followingUUID.uuidString.lowercased() {
                secureLogger.warning("Cannot follow yourself")
                await MainActor.run {
                    self.error = "自分自身をフォローすることはできません"
                }
                return false
            }

            // Check if already following or pending (existence only; avoid decoding
            // `created_at`, which can carry fractional seconds and break the decode —
            // the old default decoder failed here too, masking existing follows).
            let existing = try await supabaseClient
                .from("follows")
                .select("id")
                .eq("follower_id", value: currentUserId.uuidString.lowercased())
                .eq("following_id", value: followingUUID.uuidString.lowercased())
                .execute()

            struct FollowExistsRow: Decodable { let id: String }
            let existingRows = (try? JSONDecoder().decode([FollowExistsRow].self, from: existing.data)) ?? []

            if !existingRows.isEmpty {
                secureLogger.info("Already following or pending for user \(maskedId(userId))")
                return true
            }

            // 対象ユーザーが非公開アカウントかチェック
            let profileResponse = try await supabaseClient
                .from("profiles")
                .select("is_private")
                .eq("id", value: followingUUID.uuidString.lowercased())
                .single()
                .execute()

            struct PrivateCheck: Decodable { let is_private: Bool? }
            let isTargetPrivate = (try? JSONDecoder().decode(PrivateCheck.self, from: profileResponse.data))?.is_private ?? false

            let followStatus = isTargetPrivate ? "pending" : "accepted"

            // Create follow record with status
            let followData: [String: String] = [
                "id": UUID().uuidString.lowercased(),
                "follower_id": currentUserId.uuidString.lowercased(),
                "following_id": followingUUID.uuidString.lowercased(),
                "status": followStatus,
                "created_at": ISO8601DateFormatter().string(from: Date())
            ]

            _ = try await supabaseClient
                .from("follows")
                .insert(followData)
                .execute()

            // NOTE: The follow notification is created server-side by the
            // `on_follow_created` trigger (status-aware: pending -> follow_request,
            // accepted -> follow). Inserting it here too produced duplicate
            // notifications, so the client no longer writes it.

            secureLogger.info("Follow \(followStatus) for user \(maskedId(userId))")
            return true

        } catch {
            let errorMessage = error.localizedDescription

            // If already following (duplicate key error), treat as success
            if errorMessage.contains("duplicate key") || errorMessage.contains("follows_follower_id_following_id_key") {
                secureLogger.info("Already following user \(userId) (duplicate key)")
                return true
            }

            secureLogger.error("Failed to follow user: \(errorMessage)")
            await MainActor.run {
                if errorMessage.contains("session") || errorMessage.contains("auth") {
                    self.error = "認証エラー：再度ログインしてください"
                } else {
                    self.error = "フォローに失敗しました"
                }
            }
            return false
        }
    }

    /// Unfollow a user
    func unfollowUser(userId: String) async -> Bool {
        secureLogger.info("Unfollowing user: \(maskedId(userId))")

        do {
            // Get current user ID - prefer AuthManager for development mode support
            guard let currentUserIdString = AuthManager.shared.currentUser?.id,
                  let currentUserId = UUID(uuidString: currentUserIdString) else {
                secureLogger.warning("No authenticated user found")
                return false
            }

            guard let followingUUID = UUID(uuidString: userId) else {
                secureLogger.warning("Invalid user ID format: \(userId)")
                return false
            }

            // Delete follow record
            _ = try await supabaseClient
                .from("follows")
                .delete()
                .eq("follower_id", value: currentUserId.uuidString.lowercased())
                .eq("following_id", value: followingUUID.uuidString.lowercased())
                .execute()

            // フォロー通知も削除（orphaned notification防止）
            _ = try? await supabaseClient
                .from("notifications")
                .delete()
                .eq("actor_id", value: currentUserId.uuidString.lowercased())
                .eq("recipient_id", value: followingUUID.uuidString.lowercased())
                .in("type", values: ["follow", "follow_request"])
                .execute()

            secureLogger.info("Successfully unfollowed user \(maskedId(userId))")
            return true

        } catch {
            secureLogger.error("Failed to unfollow user: \(error.localizedDescription)")
            await MainActor.run {
                self.error = "フォロー解除に失敗しました"
            }
            return false
        }
    }

    /// Check if current user is following a specific user
    func isFollowing(userId: String) async -> Bool {
        do {
            // Get current user ID - prefer AuthManager for development mode support
            guard let currentUserIdString = AuthManager.shared.currentUser?.id,
                  let currentUserId = UUID(uuidString: currentUserIdString) else {
                secureLogger.warning("No authenticated user found")
                return false
            }

            secureLogger.info("isFollowing check: currentUserId=\(maskedId(currentUserId.uuidString)), targetUserId=\(maskedId(userId))")

            guard let followingUUID = UUID(uuidString: userId) else {
                secureLogger.warning("Invalid userId format in isFollowing: \(userId)")
                return false
            }

            let response = try await supabaseClient
                .from("follows")
                .select("id")
                .eq("follower_id", value: currentUserId.uuidString.lowercased())
                .eq("following_id", value: followingUUID.uuidString.lowercased())
                .eq("status", value: "accepted")
                .execute()

            // Only check row existence — do NOT decode `created_at`. PostgREST returns
            // timestamps with fractional seconds (e.g. ...07.735522+00:00) which the
            // `.iso8601` strategy can't parse, so decoding DatabaseFollow would fail and
            // make this wrongly return false even when the follow exists.
            struct FollowExistsRow: Decodable { let id: String }
            let rows = (try? JSONDecoder().decode([FollowExistsRow].self, from: response.data)) ?? []
            return !rows.isEmpty

        } catch {
            secureLogger.error("Failed to check following status: \(error.localizedDescription)")
            return false
        }
    }

    /// Returns the follow status ("accepted" / "pending") from the current user toward
    /// `userId`, or nil if there is no follow row. A single query, so callers can resolve
    /// the full state without separate isFollowing + isPendingFollow round-trips.
    func followStatus(userId: String) async -> String? {
        do {
            guard let currentUserIdString = AuthManager.shared.currentUser?.id,
                  let currentUserId = UUID(uuidString: currentUserIdString),
                  let followingUUID = UUID(uuidString: userId) else {
                return nil
            }
            let response = try await supabaseClient
                .from("follows")
                .select("status")
                .eq("follower_id", value: currentUserId.uuidString.lowercased())
                .eq("following_id", value: followingUUID.uuidString.lowercased())
                .limit(1)
                .execute()
            struct StatusRow: Decodable { let status: String? }
            let rows = (try? JSONDecoder().decode([StatusRow].self, from: response.data)) ?? []
            return rows.first?.status
        } catch {
            secureLogger.error("Failed to fetch follow status: \(error.localizedDescription)")
            return nil
        }
    }

    /// Check if current user has a pending follow request for a specific user
    func isPendingFollow(userId: String) async -> Bool {
        do {
            guard let currentUserIdString = AuthManager.shared.currentUser?.id,
                  let currentUserId = UUID(uuidString: currentUserIdString) else {
                return false
            }
            guard let followingUUID = UUID(uuidString: userId) else {
                return false
            }

            let response = try await supabaseClient
                .from("follows")
                .select()
                .eq("follower_id", value: currentUserId.uuidString.lowercased())
                .eq("following_id", value: followingUUID.uuidString.lowercased())
                .eq("status", value: "pending")
                .execute()

            let follows = try? JSONDecoder().decode([DatabaseFollow].self, from: response.data)
            return !(follows?.isEmpty ?? true)
        } catch {
            return false
        }
    }

    /// Get follower count for a user
    func getFollowerCount(userId: String) async -> Int {
        do {
            guard let userUUID = UUID(uuidString: userId) else {
                return 0
            }

            let response = try await supabaseClient
                .from("follows")
                .select("id", head: false, count: .exact)
                .eq("following_id", value: userUUID.uuidString.lowercased())
                .eq("status", value: "accepted")
                .execute()

            return response.count ?? 0

        } catch {
            secureLogger.error("Failed to get follower count: \(error.localizedDescription)")
            return 0
        }
    }

    /// Get following count for a user
    func getFollowingCount(userId: String) async -> Int {
        do {
            guard let userUUID = UUID(uuidString: userId) else {
                return 0
            }

            let response = try await supabaseClient
                .from("follows")
                .select("id", head: false, count: .exact)
                .eq("follower_id", value: userUUID.uuidString.lowercased())
                .eq("status", value: "accepted")
                .execute()

            return response.count ?? 0

        } catch {
            secureLogger.error("Failed to get following count: \(error.localizedDescription)")
            return 0
        }
    }

    /// Get list of followers for a user
    func getFollowers(userId: String) async -> [UserProfile] {
        do {
            guard let userUUID = UUID(uuidString: userId) else {
                return []
            }

            // Step 1: Get accepted follower IDs from follows table
            let followResponse = try await supabaseClient
                .from("follows")
                .select("follower_id")
                .eq("following_id", value: userUUID.uuidString.lowercased())
                .eq("status", value: "accepted")
                .order("created_at", ascending: false)
                .execute()

            // Parse follower IDs
            let followData = try JSONDecoder().decode([[String: String]].self, from: followResponse.data)
            let followerIds = followData.compactMap { $0["follower_id"] }

            secureLogger.info("Found \(followerIds.count) followers for user \(maskedId(userId))")

            guard !followerIds.isEmpty else {
                return []
            }

            // Step 2: Fetch profiles for those IDs
            let profilesResponse = try await supabaseClient
                .from("profiles")
                .select("id, display_name, avatar_url, bio, created_at, updated_at")
                .in("id", values: followerIds)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let profiles = try decoder.decode([UserProfile].self, from: profilesResponse.data)

            secureLogger.info("Fetched \(profiles.count) follower profiles")
            return profiles

        } catch {
            secureLogger.error("Failed to get followers: \(error.localizedDescription)")
            return []
        }
    }

    /// Get list of users being followed
    func getFollowing(userId: String) async -> [UserProfile] {
        do {
            guard let userUUID = UUID(uuidString: userId) else {
                return []
            }

            // Step 1: Get accepted following IDs from follows table
            let followResponse = try await supabaseClient
                .from("follows")
                .select("following_id")
                .eq("follower_id", value: userUUID.uuidString.lowercased())
                .eq("status", value: "accepted")
                .order("created_at", ascending: false)
                .execute()

            // Parse following IDs
            let followData = try JSONDecoder().decode([[String: String]].self, from: followResponse.data)
            let followingIds = followData.compactMap { $0["following_id"] }

            secureLogger.info("Found \(followingIds.count) following for user \(maskedId(userId))")

            guard !followingIds.isEmpty else {
                return []
            }

            // Step 2: Fetch profiles for those IDs
            let profilesResponse = try await supabaseClient
                .from("profiles")
                .select("id, display_name, avatar_url, bio, created_at, updated_at")
                .in("id", values: followingIds)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let profiles = try decoder.decode([UserProfile].self, from: profilesResponse.data)

            secureLogger.info("Fetched \(profiles.count) following profiles")
            return profiles

        } catch {
            secureLogger.error("Failed to get following: \(error.localizedDescription)")
            return []
        }
    }

    // MARK: - Follow Requests (Private Accounts)

    /// Get pending follow requests for the current user
    func getPendingFollowRequests() async -> [UserProfile] {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id.uuidString.lowercased()

            let followResponse = try await supabaseClient
                .from("follows")
                .select("follower_id")
                .eq("following_id", value: currentUserId)
                .eq("status", value: "pending")
                .order("created_at", ascending: false)
                .execute()

            let followData = try JSONDecoder().decode([[String: String]].self, from: followResponse.data)
            let requesterIds = followData.compactMap { $0["follower_id"] }

            guard !requesterIds.isEmpty else { return [] }

            let profilesResponse = try await supabaseClient
                .from("profiles")
                .select("id, display_name, avatar_url, bio, userid, created_at, updated_at")
                .in("id", values: requesterIds)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([UserProfile].self, from: profilesResponse.data)

        } catch {
            secureLogger.error("Failed to get pending follow requests: \(error.localizedDescription)")
            return []
        }
    }

    /// Accept a follow request
    func acceptFollowRequest(fromUserId: String) async -> Bool {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id.uuidString.lowercased()

            _ = try await supabaseClient
                .from("follows")
                .update(["status": "accepted"])
                .eq("follower_id", value: fromUserId.lowercased())
                .eq("following_id", value: currentUserId)
                .eq("status", value: "pending")
                .execute()

            // The follow_accepted notification is created server-side by the
            // trg_on_follow_accepted trigger (pending -> accepted). Clients can no longer
            // INSERT notifications at all, so there is nothing to send here.
            secureLogger.info("Accepted follow request from \(maskedId(fromUserId))")
            return true
        } catch {
            secureLogger.error("Failed to accept follow request: \(error.localizedDescription)")
            return false
        }
    }

    /// Reject a follow request
    func rejectFollowRequest(fromUserId: String) async -> Bool {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id.uuidString.lowercased()

            _ = try await supabaseClient
                .from("follows")
                .delete()
                .eq("follower_id", value: fromUserId.lowercased())
                .eq("following_id", value: currentUserId)
                .eq("status", value: "pending")
                .execute()

            // follow_request通知も削除
            _ = try? await supabaseClient
                .from("notifications")
                .delete()
                .eq("actor_id", value: fromUserId.lowercased())
                .eq("recipient_id", value: currentUserId)
                .eq("type", value: "follow_request")
                .execute()

            secureLogger.info("Rejected follow request from \(maskedId(fromUserId))")
            return true
        } catch {
            secureLogger.error("Failed to reject follow request: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Notifications

    /// Get notifications for current user
    func getNotifications() async -> [AppNotification] {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id

            // Step 1: 通知データを取得（JOINなし）
            let response = try await supabaseClient
                .from("notifications")
                .select("id, recipient_id, actor_id, type, post_id, is_read, created_at")
                .eq("recipient_id", value: currentUserId.uuidString)
                .order("created_at", ascending: false)
                .limit(50)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            struct NotificationResponse: Codable {
                let id: String
                let recipient_id: String
                let actor_id: String
                let type: String
                let post_id: String?
                let is_read: Bool
                let created_at: Date
            }

            let notificationResponses = try decoder.decode([NotificationResponse].self, from: response.data)
            guard !notificationResponses.isEmpty else {
                secureLogger.info("No notifications found")
                return []
            }

            // Step 2: actor_idからプロフィール情報を一括取得
            let actorIds = Array(Set(notificationResponses.map { $0.actor_id }))
            let profileResponse = try await supabaseClient
                .from("profiles")
                .select("id, display_name, avatar_url")
                .in("id", values: actorIds)
                .execute()

            struct ProfileInfo: Codable {
                let id: String
                let display_name: String?
                let avatar_url: String?
            }

            let profiles = (try? JSONDecoder().decode([ProfileInfo].self, from: profileResponse.data)) ?? []
            let profileMap = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id.lowercased(), $0) })

            // Step 3: 通知とプロフィールを結合
            let notifications = notificationResponses.map { notif in
                let profile = profileMap[notif.actor_id.lowercased()]
                return AppNotification(
                    id: notif.id,
                    type: NotificationType(rawValue: notif.type) ?? .follow,
                    actorName: profile?.display_name ?? "Someone",
                    actorId: notif.actor_id,
                    actorAvatarUrl: profile?.avatar_url,
                    postId: notif.post_id,
                    createdAt: notif.created_at,
                    isRead: notif.is_read
                )
            }

            secureLogger.info("Fetched \(notifications.count) notifications")
            return notifications

        } catch {
            secureLogger.error("Failed to get notifications: \(error.localizedDescription)")
            return []
        }
    }

    /// Mark notification as read
    func markNotificationAsRead(notificationId: String) async -> Bool {
        do {
            _ = try await supabaseClient
                .from("notifications")
                .update(["is_read": true])
                .eq("id", value: notificationId)
                .execute()

            secureLogger.info("Marked notification as read: \(notificationId)")
            return true

        } catch {
            secureLogger.error("Failed to mark notification as read: \(error.localizedDescription)")
            return false
        }
    }

    /// Mark all notifications as read for current user
    func markAllNotificationsAsRead() async -> Bool {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id

            _ = try await supabaseClient
                .from("notifications")
                .update(["is_read": true])
                .eq("recipient_id", value: currentUserId.uuidString)
                .eq("is_read", value: false)
                .execute()

            secureLogger.info("Marked all notifications as read")
            return true

        } catch {
            secureLogger.error("Failed to mark all notifications as read: \(error.localizedDescription)")
            return false
        }
    }

    /// Get unread notification count
    /// 未読件数。取得に失敗した場合は nil を返す。
    /// 0 を返すと「未読なし」と区別できず、通信エラーのたびにバッジが消える
    func getUnreadNotificationCount() async -> Int? {
        do {
            let session = try await supabaseClient.auth.session
            let currentUserId = session.user.id

            let response = try await supabaseClient
                .from("notifications")
                .select("id", head: true, count: .exact)
                .eq("recipient_id", value: currentUserId.uuidString)
                .eq("is_read", value: false)
                .execute()

            return response.count ?? 0

        } catch {
            secureLogger.error("Failed to get unread count: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - User Search

    /// Sanitize user search query to prevent SQL injection and pattern matching exploits.
    /// `static` + `internal` (pure function, no instance state) so it can be unit-tested
    /// without instantiating SupabaseService (which has a private init). This is a
    /// CLAUDE.md-mandated injection-prevention path, so it must be verified.
    static func sanitizeSearchQuery(_ query: String) -> String {
        var sanitized = query

        // Limit query length to prevent DoS
        if sanitized.count > 50 {
            sanitized = String(sanitized.prefix(50))
        }

        // Escape special PostgreSQL LIKE/ILIKE pattern characters
        // These characters have special meaning in pattern matching
        sanitized = sanitized
            .replacingOccurrences(of: "\\", with: "\\\\")  // Escape backslash first
            .replacingOccurrences(of: "%", with: "\\%")    // Escape wildcard
            .replacingOccurrences(of: "_", with: "\\_")    // Escape single char wildcard
            .replacingOccurrences(of: "'", with: "''")     // Escape single quotes
            .replacingOccurrences(of: "\"", with: "")      // Remove double quotes
            .replacingOccurrences(of: ";", with: "")       // Remove semicolons
            .replacingOccurrences(of: "--", with: "")      // Remove SQL comments
            .replacingOccurrences(of: "/*", with: "")      // Remove block comment start
            .replacingOccurrences(of: "*/", with: "")      // Remove block comment end
            .replacingOccurrences(of: "*", with: "")       // Remove PostgREST ilike wildcard (* is aliased to %, bypassing the % escaping above)

        // Remove null characters
        sanitized = sanitized.replacingOccurrences(of: "\0", with: "")

        // Trim whitespace
        sanitized = sanitized.trimmingCharacters(in: .whitespacesAndNewlines)

        return sanitized
    }

    /// Search users by display name or username
    func searchUsers(query: String) async -> [UserProfile] {
        secureLogger.info("Searching users with query: \(query)")

        guard !query.isEmpty else {
            return []
        }

        // Sanitize the query to prevent SQL injection
        let sanitizedQuery = Self.sanitizeSearchQuery(query)

        guard !sanitizedQuery.isEmpty else {
            secureLogger.warning("Search query was empty after sanitization")
            return []
        }

        // フィルター演算子構文インジェクションを防止: カンマ・ドット・括弧を除去
        let safeQuery = sanitizedQuery
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")

        guard !safeQuery.isEmpty else {
            secureLogger.warning("Search query was empty after filter sanitization")
            return []
        }

        do {
            // Search by display_name or userid using ilike (case-insensitive)
            let response = try await supabaseClient
                .from("profiles")
                .select("id,display_name,userid,avatar_url,bio,created_at")
                .or("display_name.ilike.%\(safeQuery)%,userid.ilike.%\(safeQuery)%")
                .order("display_name", ascending: true)
                .limit(20)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let profiles = try decoder.decode([UserProfile].self, from: response.data)

            secureLogger.info("Found \(profiles.count) users matching query")
            return profiles

        } catch {
            secureLogger.error("Failed to search users: \(error.localizedDescription)")
            return []
        }
    }

    //###########################################################################
    // MARK: - Suggested Users
    // Function: fetchSuggestedUsers
    // Overview: 検索窓が空のときに出す「おすすめ」。新しく参加した人を返す
    // Processing: profilesを新着順に取得（呼び出し側で自分・ブロック済みを除外）
    //###########################################################################

    //###########################################################################
    // MARK: - Likers
    // Function: fetchLikers
    // Overview: 投稿にいいねしたユーザー一覧（新しい順）
    // Processing: likesとprofilesを結合して取得（ブロック済みは呼び出し側で除外）
    //###########################################################################

    func fetchLikers(postId: UUID) async -> [UserProfile] {
        do {
            let response = try await supabaseClient
                .from("likes")
                .select("created_at,profiles!likes_user_id_fkey(id,display_name,userid,avatar_url,bio,created_at)")
                .eq("post_id", value: postId.uuidString)
                .order("created_at", ascending: false)
                .execute()

            struct LikeRow: Decodable {
                let profiles: UserProfile?
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let rows = try decoder.decode([LikeRow].self, from: response.data)
            let profiles = rows.compactMap(\.profiles)

            secureLogger.info("Loaded \(profiles.count) likers for post")
            return profiles
        } catch {
            secureLogger.error("Failed to load likers: \(error.localizedDescription)")
            return []
        }
    }

    func fetchSuggestedUsers(limit: Int = 24) async -> [UserProfile] {
        do {
            let response = try await supabaseClient
                .from("profiles")
                .select("id,display_name,userid,avatar_url,bio,created_at")
                .order("created_at", ascending: false)
                .limit(limit)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let profiles = try decoder.decode([UserProfile].self, from: response.data)
            secureLogger.info("Loaded \(profiles.count) suggested users")
            return profiles
        } catch {
            secureLogger.error("Failed to load suggested users: \(error.localizedDescription)")
            return []
        }
    }
}

// MARK: - Data Models
struct DatabasePost: Codable {
    let id: UUID
    let user_id: UUID
    let content: String
    let image_url: String?
    let location_name: String?
    let latitude: Double
    let longitude: Double
    let is_public: Bool?
    let is_anonymous: Bool?
    let created_at: Date
    let expires_at: Date?
    let profiles: DatabaseProfile?
}

struct DatabaseProfile: Codable {
    let id: UUID
    let display_name: String?
    let avatar_url: String?
    let userid: String?
    let is_private: Bool?
}

struct DatabaseFollow: Codable {
    let id: UUID
    let follower_id: UUID
    let following_id: UUID
    let created_at: Date
    let status: String?
}

struct DatabaseNotification: Codable {
    let id: String
    let recipient_id: String
    let actor_id: String
    let type: String
    let post_id: String?
    let is_read: Bool
    let created_at: Date
    let actor_display_name: String?
    let actor_avatar_url: String?
}
