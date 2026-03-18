//======================================================================
// MARK: - MapSearchView.swift
// Purpose: Inline map search bar and result row components
// Path: DoCo/Views/Search/MapSearchView.swift
//======================================================================

import SwiftUI
import MapKit

// MARK: - Inline Search Bar (replaces tab bar when searching)
struct MapSearchBarInline: View {
    @ObservedObject var viewModel: MapSearchViewModel
    let onCancel: () -> Void
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))

                TextField("Search places...", text: $viewModel.searchQuery, prompt: Text("Search places...").foregroundColor(.white.opacity(0.7)))
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .tint(MinimalDesign.Colors.accent)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        viewModel.performSearch(query: viewModel.searchQuery)
                    }
                    .onChange(of: viewModel.searchQuery) { _, newValue in
                        viewModel.performSearch(query: newValue)
                    }

                if viewModel.isSearching {
                    ProgressView()
                        .tint(.white.opacity(0.5))
                        .scaleEffect(0.7)
                } else if !viewModel.searchQuery.isEmpty {
                    Button(action: {
                        viewModel.clearSearch()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.4))
                    }
                }

                // Cancel button
                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .coordinatedGlassEffect(id: "map-search-inline-bar")
        .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isSearchFieldFocused = true
            }
        }
    }
}

// MARK: - Map Search Result Row
struct MapSearchResultRow: View {
    let mapItem: MKMapItem

    private var categoryIcon: String {
        if let category = mapItem.pointOfInterestCategory {
            switch category {
            case .restaurant, .cafe, .bakery:
                return "fork.knife"
            case .hotel:
                return "bed.double"
            case .airport:
                return "airplane"
            case .hospital:
                return "cross.case"
            case .school, .university:
                return "graduationcap"
            case .park, .nationalPark:
                return "leaf"
            case .museum:
                return "building.columns"
            case .store:
                return "bag"
            case .theater:
                return "theatermasks"
            case .stadium:
                return "sportscourt"
            default:
                return "mappin.circle.fill"
            }
        }
        return "mappin.circle.fill"
    }

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            Circle()
                .fill(Color.white.opacity(0.1))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: categoryIcon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                )

            // Place info
            VStack(alignment: .leading, spacing: 3) {
                Text(mapItem.name ?? "Unknown Place")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                if let address = formatAddress(mapItem.placemark) {
                    Text(address)
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Chevron
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func formatAddress(_ placemark: MKPlacemark) -> String? {
        var components: [String] = []

        if let locality = placemark.locality {
            components.append(locality)
        }
        if let administrativeArea = placemark.administrativeArea {
            components.append(administrativeArea)
        }
        if let country = placemark.country {
            components.append(country)
        }

        return components.isEmpty ? nil : components.joined(separator: ", ")
    }
}
