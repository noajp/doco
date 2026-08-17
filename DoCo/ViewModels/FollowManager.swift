//======================================================================
// MARK: - FollowManager.swift
// Purpose: Unified follow/unfollow logic management
// Path: DoCo/ViewModels/FollowManager.swift
//======================================================================

import Foundation
import SwiftUI
import Combine

//###########################################################################
// MARK: - Follow Manager
// Function: FollowManager
// Overview: Centralized manager for all follow/unfollow operations
// Processing: Handle follow state → Call Supabase → Update counts → Notify observers
//###########################################################################

/// Follow relationship of the current user toward another user.
enum FollowState: Equatable {
    case none        // not following, no pending request
    case pending     // follow request sent to a private account, awaiting approval
    case following   // following (accepted)
}

@MainActor
class FollowManager: ObservableObject {
    static let shared = FollowManager()

    // MARK: - Published Properties
    // Keyed by lowercased(userId) so the same user resolves to one entry regardless of
    // the casing of the id its various call sites pass (e.g. an uppercase notification
    // actorId vs a lowercase profile id). All reads/writes go through .lowercased().
    @Published var followStatusCache: [String: FollowState] = [:] // lowercased(userId) -> FollowState

    // MARK: - Dependencies
    private let supabaseService: SupabaseService
    private let logger = SecureLogger.shared

    // MARK: - Initialization (with DI support for testing)

    /// Initialize with default singleton (production use)
    private convenience init() {
        self.init(supabaseService: SupabaseService.shared)
    }

    /// Initialize with injected dependencies (testing use)
    init(supabaseService: SupabaseService) {
        self.supabaseService = supabaseService
    }

    //###########################################################################
    // MARK: - Follow/Unfollow Operations
    // Function: toggleFollow
    // Overview: Toggle follow status for a user
    // Processing: Check current status → Call follow/unfollow → Update cache → Return success
    //###########################################################################

    func toggleFollow(userId: String) async -> Bool {
        // none -> follow. pending OR following -> unfollow, which also CANCELS a
        // pending follow request to a private account (the row is deleted regardless
        // of status). Previously pending was treated as "not following", so tapping
        // again hit the "already exists" guard and the request could never be cancelled.
        let state = await followState(userId: userId)

        if state == .none {
            return await followUser(userId: userId)
        } else {
            return await unfollowUser(userId: userId)
        }
    }

    func followUser(userId: String) async -> Bool {
        logger.info("Following user: \(userId)")

        let success = await supabaseService.followUser(userId: userId)

        if success {
            // Public target -> .following, private target -> .pending. Re-derive so the
            // cache (and any button reading it) shows the correct state.
            followStatusCache[userId.lowercased()] = await fetchFollowState(userId: userId)
            logger.info("Successfully followed user: \(userId)")
            NotificationCenter.default.post(name: .followGraphDidChange, object: nil)
        } else {
            logger.error("Failed to follow user: \(userId)")
        }

        return success
    }

    func unfollowUser(userId: String) async -> Bool {
        logger.info("Unfollowing user: \(userId)")

        let success = await supabaseService.unfollowUser(userId: userId)

        if success {
            followStatusCache[userId.lowercased()] = FollowState.none
            logger.info("Successfully unfollowed user: \(userId)")
            NotificationCenter.default.post(name: .followGraphDidChange, object: nil)
        } else {
            logger.error("Failed to unfollow user: \(userId)")
        }

        return success
    }

    //###########################################################################
    // MARK: - Status Checking
    // Function: isFollowing
    // Overview: Check if current user is following specified user
    // Processing: Check cache → If not cached, fetch from Supabase → Update cache → Return status
    //###########################################################################

    func isFollowing(userId: String) async -> Bool {
        return await followState(userId: userId) == .following
    }

    /// Resolve the full follow state (cache-first) so callers can distinguish
    /// not-following / pending-request / following.
    func followState(userId: String) async -> FollowState {
        let key = userId.lowercased()
        if let cached = followStatusCache[key] {
            return cached
        }
        let state = await fetchFollowState(userId: userId)
        followStatusCache[key] = state
        return state
    }

    /// Force a fresh fetch from Supabase, ignoring any cached value, and update the
    /// cache under the same key the caller reads. Use where the cached state may be
    /// stale because the relationship changed elsewhere — e.g. a follow-back button in a
    /// notification row after the actor was blocked then unblocked (which removed the
    /// follow). Cache-first `followState` would otherwise keep returning the stale value.
    @discardableResult
    func refreshFollowState(userId: String) async -> FollowState {
        let state = await fetchFollowState(userId: userId)
        followStatusCache[userId.lowercased()] = state
        return state
    }

    /// Fetch the authoritative follow state from Supabase (bypasses the cache).
    /// Single query: resolves accepted / pending / none from one `followStatus` call
    /// instead of sequential isFollowing + isPendingFollow round-trips. followUser()
    /// reuses this, so confirming a new follow's state is also a single query.
    private func fetchFollowState(userId: String) async -> FollowState {
        switch await supabaseService.followStatus(userId: userId) {
        case "accepted": return .following
        case "pending":  return .pending
        default:         return .none
        }
    }

    //###########################################################################
    // MARK: - Count Operations
    // Function: getFollowerCount, getFollowingCount
    // Overview: Get follower/following counts for a user
    // Processing: Call Supabase → Return count
    //###########################################################################

    func getFollowerCount(userId: String) async -> Int {
        return await supabaseService.getFollowerCount(userId: userId)
    }

    func getFollowingCount(userId: String) async -> Int {
        return await supabaseService.getFollowingCount(userId: userId)
    }

    //###########################################################################
    // MARK: - Cache Management
    // Function: clearCache, invalidateCache
    // Overview: Manage follow status cache
    // Processing: Clear all or specific user cache
    //###########################################################################

    func clearCache() {
        followStatusCache.removeAll()
        logger.info("Follow status cache cleared")
    }

    func invalidateCache(for userId: String) {
        followStatusCache.removeValue(forKey: userId)
        followStatusCache.removeValue(forKey: userId.lowercased())
        followStatusCache.removeValue(forKey: userId.uppercased())
        logger.info("Follow status cache invalidated for user: \(userId)")
    }

    //###########################################################################
    // MARK: - Batch Operations
    // Function: checkFollowStatus
    // Overview: Check follow status for multiple users
    // Processing: Batch check → Update cache → Return results
    //###########################################################################

    func checkFollowStatus(for userIds: [String]) async -> [String: Bool] {
        var results: [String: Bool] = [:]

        for userId in userIds {
            results[userId] = await isFollowing(userId: userId)
        }

        return results
    }
}

// MARK: - Follow graph change broadcast
extension Notification.Name {
    /// フォロー/アンフォローが成立したときに送る。
    /// MapManagerがこれを受けてフォロー中IDを取り直し、
    /// 「フォロー中」フィルタと友達ピンの青リングを即座に追従させる
    /// (以前はアプリを再起動するまで反映されなかった)
    static let followGraphDidChange = Notification.Name("DoCo.followGraphDidChange")
}
