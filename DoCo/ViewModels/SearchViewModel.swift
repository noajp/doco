//======================================================================
// MARK: - SearchViewModel.swift
// Function: Search ViewModel
// Overview: Manages combined user + place (POI) search state
// Processing: Query users & MKLocalSearch concurrently → Filter → Update results
//======================================================================

import Foundation
import Combine
import MapKit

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
    @Published var placeResults: [MKMapItem] = []
    @Published var isSearching: Bool = false
    @Published var errorMessage: String?

    /// 場所検索の優先エリア(表示中の地図範囲)。未設定なら全域検索
    var searchRegion: MKCoordinateRegion?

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
            placeResults = []
            return
        }

        isSearching = true
        logger.info("Starting search for query: \(query)")

        searchTask = Task {
            // キーストローク毎のMKLocalSearch発行はレート制限(loadingThrottled)に
            // かかるため、300ms静止するまで待つ(その間に次の入力が来たらキャンセル)
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }

            // ユーザー検索と場所検索を並行実行
            async let userSearch = SupabaseService.shared.searchUsers(query: query)
            async let placeSearch = searchPlaces(query: query)
            let (results, places) = await (userSearch, placeSearch)

            // Check if task was cancelled
            guard !Task.isCancelled else {
                logger.info("Search cancelled for query: \(query)")
                return
            }

            logger.info("Received \(results.count) user / \(places.count) place results")

            // Filter out current user and blocked users
            if let currentUserId = authManager.currentUser?.id {
                searchResults = results.filter {
                    $0.id.lowercased() != currentUserId.lowercased() &&
                    !BlockService.shared.isBlocked(userId: $0.id)
                }
            } else {
                searchResults = results
            }
            placeResults = places

            isSearching = false
        }
    }

    //###########################################################################
    // MARK: - Place Search (MKLocalSearch)
    // Overview: Search POIs/addresses near the visible map region
    //###########################################################################

    private func searchPlaces(query: String) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.pointOfInterest, .address]
        if let region = searchRegion {
            request.region = region
        }
        do {
            let response = try await MKLocalSearch(request: request).start()
            return Array(response.mapItems.prefix(8))
        } catch {
            // 「見つからない」やスロットリングは空結果として扱う(エラー表示しない)
            logger.info("Place search returned no results: \(error.localizedDescription)")
            return []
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
