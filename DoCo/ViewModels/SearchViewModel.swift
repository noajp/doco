//======================================================================
// MARK: - SearchViewModel.swift
// Function: Search ViewModel
// Overview: Manages user search state and operations
// Processing: Query users → Filter current user → Update results
//======================================================================

import Foundation
import Combine

//###############################################################################
// MARK: - SearchViewModel Class
//###############################################################################

@MainActor
final class SearchViewModel: ObservableObject {

    //###########################################################################
    // MARK: - Published Properties
    // Function: Reactive state for search
    // Overview: Track search query, results, and loading state
    // Processing: @Published triggers UI updates automatically
    //###########################################################################

    @Published var searchQuery: String = ""
    @Published var searchResults: [UserProfile] = []
    /// 検索窓が空のときに出すおすすめユーザー
    @Published var suggestedUsers: [UserProfile] = []
    @Published var isSearching: Bool = false
    @Published var errorMessage: String?

    //###########################################################################
    // MARK: - Private Properties
    //###########################################################################

    private let logger = SecureLogger.shared
    private let authManager = AuthManager.shared
    private var searchTask: Task<Void, Never>?

    //###########################################################################
    // MARK: - Search Operations
    // Function: performSearch
    // Overview: Search users and filter out current user
    // Processing: Validate query → Call service → Filter results → Update state
    //###########################################################################

    func performSearch(query: String) {
        // Cancel previous search if still running
        searchTask?.cancel()

        guard !query.isEmpty else {
            searchResults = []
            return
        }

        isSearching = true
        logger.info("Starting search for query: \(query)")

        searchTask = Task {
            let results = await SupabaseService.shared.searchUsers(query: query)

            // Check if task was cancelled
            guard !Task.isCancelled else {
                logger.info("Search cancelled for query: \(query)")
                return
            }

            logger.info("Received \(results.count) search results")

            // Filter out current user and blocked users
            if let currentUserId = authManager.currentUser?.id {
                searchResults = results.filter {
                    $0.id.lowercased() != currentUserId.lowercased() &&
                    !BlockService.shared.isBlocked(userId: $0.id)
                }
                logger.info("Filtered to \(searchResults.count) results (excluded current user and blocked)")
            } else {
                searchResults = results
                logger.info("Showing all \(searchResults.count) results")
            }

            isSearching = false
        }
    }

    //###########################################################################
    // MARK: - Suggestions
    // Overview: 検索前の画面で「おすすめ」を出す。自分とブロック済みは除外
    //###########################################################################

    func loadSuggestions() async {
        guard suggestedUsers.isEmpty else { return }   // 開くたびに取り直さない

        let results = await SupabaseService.shared.fetchSuggestedUsers()
        let currentUserId = authManager.currentUser?.id.lowercased()
        suggestedUsers = results.filter {
            $0.id.lowercased() != currentUserId &&
            !BlockService.shared.isBlocked(userId: $0.id)
        }
    }

    // Follow/unfollow is centralized in FollowManager (the single source of truth for the
    // follow-status cache). Search result rows don't show a follow button, so this view
    // model intentionally has no follow API — adding one here would bypass that cache.

    //###########################################################################
    // MARK: - Cleanup
    //###########################################################################

    func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
    }
}
