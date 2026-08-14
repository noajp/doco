//======================================================================
// MARK: - SearchPopupView.swift
// Function: Combined user + place search popup
// Overview: Apple Maps style bottom sheet; one field searches people and POIs
// Processing: Delegate search to SearchViewModel (MVVM compliant)
//======================================================================

import SwiftUI
import MapKit
import CoreLocation

struct SearchPopupView: View {
    @Binding var isPresented: Bool
    @Binding var selectedUserIdForProfile: String?
    /// 距離表示用の現在地(無ければ距離は非表示)
    var userLocation: CLLocation?
    /// 場所検索の優先エリア(表示中の地図範囲)
    var searchRegion: MKCoordinateRegion?
    /// 場所タップ時にマップを移動させる(親が実装)
    var onSelectPlace: ((MKMapItem) -> Void)?

    @StateObject private var viewModel = SearchViewModel()
    @FocusState private var isSearchFieldFocused: Bool
    /// iOS 18のプレイスカード(営業時間・写真・評価)表示対象
    @State private var placeCardItem: MKMapItem?

    var body: some View {
        VStack(spacing: 0) {
            // 自前のグラバー: システムのドラッグインジケータはデテントによって
            // 余白が変わるため、非表示にしてここで固定位置に描く
            Capsule()
                .fill(Color.white.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            // Search field
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Search people and places...", text: $viewModel.searchQuery)
                    .font(.system(size: 17))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isSearchFieldFocused)
                    .onChange(of: viewModel.searchQuery) { _, newValue in
                        viewModel.performSearch(query: newValue)
                    }

                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .modifier(SearchBarGlassModifier())
            .padding(.horizontal, 16)
            // グラバーとの間隔(グラバー10+5+ここ18=上辺から常に一定)
            .padding(.top, 18)
            .padding(.bottom, 16)

            // Content
            let hasResults = !viewModel.searchResults.isEmpty || !viewModel.placeResults.isEmpty

            if viewModel.isSearching && !hasResults {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView()
                    Text("Searching...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if !viewModel.searchQuery.isEmpty && !hasResults {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No results found")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("Try a different name or place")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else if hasResults {
                Divider()
                    .background(Color.white.opacity(0.15))
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // People
                        if !viewModel.searchResults.isEmpty {
                            sectionHeader("People")
                            ForEach(viewModel.searchResults) { user in
                                SearchResultRow(user: user)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        selectedUserIdForProfile = user.id
                                        isPresented = false
                                    }

                                if user.id != viewModel.searchResults.last?.id {
                                    Divider()
                                        .background(Color.white.opacity(0.1))
                                        .padding(.leading, 70)
                                }
                            }
                        }

                        // Places
                        if !viewModel.placeResults.isEmpty {
                            sectionHeader("Places")
                            ForEach(Array(viewModel.placeResults.enumerated()), id: \.offset) { index, item in
                                PlaceResultRow(item: item, userLocation: userLocation)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        onSelectPlace?(item)
                                        placeCardItem = item
                                    }

                                if index != viewModel.placeResults.count - 1 {
                                    Divider()
                                        .background(Color.white.opacity(0.1))
                                        .padding(.leading, 70)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            } else {
                // Empty state - subtle hint text only
                VStack(spacing: 8) {
                    Spacer()
                    Text("Search people and places")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .onAppear {
            // 自動フォーカスしない（キーボードでシートが全画面展開されるのを防ぐ）
            viewModel.searchRegion = searchRegion
        }
        // iOS 18+: タップした場所の詳細カード(写真・営業時間・評価)を表示
        .modifier(PlaceCardSheetModifier(item: $placeCardItem))
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }
}

// MARK: - Search Result Row
struct SearchResultRow: View {
    let user: UserProfile

    var body: some View {
        HStack(spacing: 12) {
            // Avatar
            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 50, height: 50)
                .overlay(
                    Text(user.displayName?.prefix(1).uppercased() ?? "U")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                )

            // User info
            VStack(alignment: .leading, spacing: 4) {
                Text(user.displayName ?? "Unknown User")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)

                if let userid = user.userid {
                    Text("@\(userid)")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Chevron icon
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Place Result Row
struct PlaceResultRow: View {
    let item: MKMapItem
    let userLocation: CLLocation?

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 50, height: 50)
                .overlay(
                    Image(systemName: "mappin")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name ?? "Unknown Place")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// 「600 m ・ 東京都三鷹市…」のような距離+住所のサブタイトル
    private var subtitle: String {
        var parts: [String] = []
        if let userLocation {
            let place = CLLocation(
                latitude: item.placemark.coordinate.latitude,
                longitude: item.placemark.coordinate.longitude
            )
            let meters = userLocation.distance(from: place)
            if meters < 1000 {
                parts.append("\(Int(meters)) m")
            } else {
                parts.append(String(format: "%.1f km", meters / 1000))
            }
        }
        if let address = item.placemark.title, !address.isEmpty {
            parts.append(address)
        }
        return parts.joined(separator: " ・ ")
    }
}

// MARK: - Place Card Sheet Modifier
/// iOS 18+では選択した場所のプレイスカード(写真・営業時間・評価入りのApple製
/// シート)を開く。iOS 17ではマップ移動のみ
private struct PlaceCardSheetModifier: ViewModifier {
    @Binding var item: MKMapItem?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.mapItemDetailSheet(item: $item)
        } else {
            content
        }
    }
}

// MARK: - Search Bar Glass Modifier
struct SearchBarGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }
}

#Preview {
    ZStack {
        Color.blue.opacity(0.3)
            .ignoresSafeArea()
    }
    .sheet(isPresented: .constant(true)) {
        SearchPopupView(
            isPresented: .constant(true),
            selectedUserIdForProfile: .constant(nil)
        )
        .presentationDetents([.height(88), .medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(MinimalDesign.Colors.background)
        .presentationCornerRadius(20)
        .colorScheme(.dark)
    }
}
