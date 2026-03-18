//======================================================================
// MARK: - MapSearchViewModel.swift
// Purpose: ViewModel for map location search using MKLocalSearch
// Path: DoCo/ViewModels/MapSearchViewModel.swift
//======================================================================

import Foundation
import MapKit
import Combine

@MainActor
final class MapSearchViewModel: ObservableObject {
    // MARK: - Published Properties
    @Published var searchQuery: String = ""
    @Published var searchResults: [MKMapItem] = []
    @Published var isSearching: Bool = false

    // MARK: - Private Properties
    private var searchTask: Task<Void, Never>?
    private var currentSearchRegion: MKCoordinateRegion?

    // MARK: - Public Methods

    /// Update the region used to bias search results
    func updateSearchRegion(_ region: MKCoordinateRegion) {
        currentSearchRegion = region
    }

    /// Perform a debounced location search
    func performSearch(query: String) {
        searchTask?.cancel()

        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            searchResults = []
            isSearching = false
            return
        }

        isSearching = true

        searchTask = Task {
            // 300ms debounce
            try? await Task.sleep(nanoseconds: 300_000_000)

            guard !Task.isCancelled else { return }

            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = [.address, .pointOfInterest]

            if let region = currentSearchRegion {
                request.region = region
            }

            let search = MKLocalSearch(request: request)

            do {
                let response = try await search.start()
                guard !Task.isCancelled else { return }
                searchResults = response.mapItems
            } catch {
                guard !Task.isCancelled else { return }
                if (error as NSError).code != MKError.placemarkNotFound.rawValue {
                    SecureLogger.shared.error("Map search failed: \(error.localizedDescription)")
                }
                searchResults = []
            }

            isSearching = false
        }
    }

    /// Clear search state
    func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchResults = []
        isSearching = false
    }
}
