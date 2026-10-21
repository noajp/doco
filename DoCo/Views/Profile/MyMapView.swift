//======================================================================
// MARK: - MyMapView.swift
// Purpose: The signed-in user's own map — every post they have made,
//          including ones that have left the public map after 7 days
// Path: DoCo/Views/Profile/MyMapView.swift
//======================================================================

import SwiftUI
import MapKit

//###########################################################################
// MARK: - My Map View
// Function: MyMapView
// Overview: Full-screen map of the user's own posts. Live posts are still on
//           the public map; expired ones are visible only here (RLS lets the
//           author read their own expired rows, nobody else).
// Processing: Frame all posts → tap a pin → show its card below the map
//###########################################################################

struct MyMapView: View {
    let posts: [Post]

    @State private var cameraPosition: MapCameraPosition
    @State private var selectedPost: Post?
    /// 投稿から塗った都道府県・国。境界データの読み込みと判定はメインスレッド外で行う
    @State private var visited: VisitedRegions?
    @State private var shareRequest: ShareCardRequest?

    /// - Parameters:
    ///   - posts: the author's own posts (from the profile's view model)
    ///   - focus: a post to centre on and open, e.g. an expired post tapped
    ///     on the profile grid that no longer has a pin on the public map
    init(posts: [Post], focus: Post? = nil) {
        self.posts = posts
        if let focus {
            _cameraPosition = State(initialValue: .region(MKCoordinateRegion(
                center: focus.location,
                span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            )))
            _selectedPost = State(initialValue: focus)
        } else {
            _cameraPosition = State(initialValue: Self.framing(posts))
        }
    }

    /// 全投稿が収まる範囲。.automatic は注釈の大きさを考慮せず端に寄るので自前で計算する
    private static func framing(_ posts: [Post]) -> MapCameraPosition {
        guard let first = posts.first else { return .userLocation(fallback: .automatic) }
        var minLat = first.latitude, maxLat = first.latitude
        var minLng = first.longitude, maxLng = first.longitude
        for post in posts {
            minLat = min(minLat, post.latitude); maxLat = max(maxLat, post.latitude)
            minLng = min(minLng, post.longitude); maxLng = max(maxLng, post.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        // 1件だけ・同じ場所ばかりでも街区が見える程度の最小幅を持たせる
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.6, 0.02),
            longitudeDelta: max((maxLng - minLng) * 1.6, 0.02)
        )
        return .region(MKCoordinateRegion(center: center, span: span))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition) {
                if let visited {
                    ForEach(visited.prefectures) { region in
                        filled(region)
                    }
                    ForEach(visited.countries) { region in
                        filled(region)
                    }
                }
                ForEach(posts) { post in
                    Annotation("", coordinate: post.location) {
                        pin(for: post)
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            // アプリ全体のダークテーマに合わせ、白いタイトルを読めるようにする
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea(edges: .bottom)

            if let post = selectedPost {
                MyMapPostCard(post: post, onShare: { shareRequest = .post(post) }) { selectedPost = nil }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if posts.isEmpty {
                emptyState
                    .padding(.bottom, 40)
            }
        }
        .overlay(alignment: .topLeading) {
            if let visited, !posts.isEmpty {
                MyMapStatsChip(visited: visited)
                    .padding(12)
            }
        }
        .onAppear { Analytics.log(.myMapOpened) }
        .task(id: posts.map(\.id)) {
            // 座標だけを渡してメインスレッド外で判定する（境界データの初回読み込みも含む）
            let locations = posts.map(\.location)
            let result = await Task.detached(priority: .userInitiated) {
                VisitedRegions(locations: locations)
            }.value
            // .task のキャンセルは detached には伝わらないので、古い結果で上書きしない
            guard !Task.isCancelled else { return }
            visited = result
        }
        .animation(.easeInOut(duration: 0.2), value: selectedPost?.id)
        .navigationTitle("My Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(item: $shareRequest) { request in
            ShareCardSheet(request: request)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    if let visited { shareRequest = .myMap(visited, locations: posts.map(\.location)) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                }
                .disabled(visited == nil || posts.isEmpty)
                .accessibilityLabel("Share My Map")
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("My Map")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text(summaryText)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
        }
    }

    //###########################################################################
    // MARK: - Filled Regions
    // Function: filled(_:)
    // Overview: A visited prefecture or country, painted in DoCo red
    //###########################################################################

    @MapContentBuilder
    private func filled(_ region: Region) -> some MapContent {
        ForEach(Array(region.rings.enumerated()), id: \.offset) { _, ring in
            MapPolygon(coordinates: ring)
                .foregroundStyle(MinimalDesign.Colors.accentRed.opacity(0.28))
                .stroke(MinimalDesign.Colors.accentRed.opacity(0.7), lineWidth: 1)
        }
    }

    //###########################################################################
    // MARK: - Pins
    // Function: pin(for:)
    // Overview: Photo posts reuse the map thumbnail, text posts the dot.
    //           Expired posts are dimmed so "still public" stays obvious.
    //###########################################################################

    @ViewBuilder
    private func pin(for post: Post) -> some View {
        let select = { selectedPost = post }
        Group {
            if post.imageUrl != nil || post.imageData != nil {
                PostThumbnailView(post: post, size: 44, onTap: select)
            } else {
                PostDotView(post: post, onTap: select)
            }
        }
        .opacity(post.isExpired ? 0.55 : 1)
        .scaleEffect(selectedPost?.id == post.id ? 1.2 : 1)
    }

    private var summaryText: String {
        let places = Set(posts.compactMap { $0.locationName }).count
        return places > 0 ? "\(posts.count) posts · \(places) places" : "\(posts.count) posts"
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("Your map is empty")
                .font(.system(size: 15, weight: .semibold))
            Text("Everything you post stays here, even after it leaves the public map.")
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .foregroundColor(.white.opacity(0.7))
        }
        .foregroundColor(.white)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 24)
    }
}

//###########################################################################
// MARK: - My Map Stats Chip
// Function: MyMapStatsChip
// Overview: How much of the map is filled in — prefectures out of 47, and
//           countries. Tapping lists them.
//###########################################################################

struct MyMapStatsChip: View {
    let visited: VisitedRegions
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    stat(value: "\(visited.prefectures.count)", unit: "/\(RegionCatalog.prefectureCount)", label: "Prefectures")
                    stat(value: "\(visited.countryCount)", unit: "", label: visited.countryCount == 1 ? "Country" : "Countries")
                }
                if expanded {
                    Text(names)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 240, alignment: .leading)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .environment(\.colorScheme, .dark)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel("\(visited.prefectures.count) of \(RegionCatalog.prefectureCount) prefectures, \(visited.countryCount) \(visited.countryCount == 1 ? "country" : "countries")")
    }

    private func stat(value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(size: 20, weight: .bold))
                Text(unit).font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.6))
            }
            Text(label).font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(0.6))
        }
        .foregroundColor(.white)
    }

    private var names: String {
        let all = visited.prefectures.map(\.nameJa) + visited.countries.map(\.nameJa)
        return all.isEmpty ? "None of your posts are in a mapped area yet" : all.joined(separator: "・")
    }
}

//###########################################################################
// MARK: - My Map Post Card
// Function: MyMapPostCard
// Overview: The selected post under the map, with whether it is still on the
//           public map or now visible only to its author
//###########################################################################

struct MyMapPostCard: View {
    let post: Post
    var onShare: (() -> Void)? = nil
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let imageUrl = post.imageUrl, let url = URL(string: imageUrl) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.1)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                ExpiryBadge(post: post)

                if !post.text.isEmpty {
                    Text(post.text)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .lineLimit(3)
                }

                HStack(spacing: 6) {
                    if let name = post.locationName {
                        Label(name, systemImage: "location.fill")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    Text(post.createdAt.formatted(date: .abbreviated, time: .omitted))
                }
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.6))
            }

            Spacer(minLength: 0)

            if let onShare {
                Button(action: onShare) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Share this post")
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("Close")
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .environment(\.colorScheme, .dark)
    }
}

//###########################################################################
// MARK: - Expiry Badge
// Function: ExpiryBadge
// Overview: "On map · Nd left" while public, "Only you" once expired
//###########################################################################

struct ExpiryBadge: View {
    let post: Post

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(post.isExpired ? .white.opacity(0.85) : .black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(post.isExpired ? Color.white.opacity(0.18) : Color.white)
            )
    }

    private var label: String {
        guard !post.isExpired else { return "Only you" }
        let days = Int(ceil(post.timeRemaining / 86_400))
        return days <= 1 ? "On map · last day" : "On map · \(days)d left"
    }
}

//###########################################################################
// MARK: - My Map Route
// Function: MyMapRoute
// Overview: What to show when My Map is opened from outside the profile
//           (a push notification about an expired post)
//###########################################################################

struct MyMapRoute: Identifiable {
    let id = UUID()
    let posts: [Post]
    let focus: Post?
}

//###########################################################################
// MARK: - My Map Entry Row
// Function: MyMapEntryRow
// Overview: The own-profile entry point to My Map, with how much is on it
//###########################################################################

struct MyMapEntryRow: View {
    let posts: [Post]
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "map.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.12)))

                VStack(alignment: .leading, spacing: 2) {
                    Text("My Map")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var subtitle: String {
        let places = Set(posts.compactMap { $0.locationName }).count
        if posts.isEmpty { return "Everything you post stays here" }
        return places > 0 ? "\(places) places · \(posts.count) posts" : "\(posts.count) posts"
    }
}

#if DEBUG
//###########################################################################
// MARK: - Preview Data
// Function: MyMapPreviewData
// Overview: Sample posts for the DOCO_PREVIEW=mymap entry and #Preview —
//           a mix of live and expired, photo and text, around Tokyo
//###########################################################################

enum MyMapPreviewData {
    static let posts: [Post] = {
        let day: TimeInterval = 86_400
        let now = Date()
        func post(_ text: String, _ place: String, _ lat: Double, _ lng: Double,
                  daysAgo: Double, photo: Bool = false) -> Post {
            let created = now.addingTimeInterval(-daysAgo * day)
            return Post(
                createdAt: created,
                expiresAt: created.addingTimeInterval(7 * day),
                location: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                locationName: place,
                imageUrl: photo ? "https://picsum.photos/seed/\(place)/200" : nil,
                text: text,
                authorName: "Preview",
                authorId: "00000000-0000-0000-0000-000000000001"
            )
        }
        return [
            post("Sunset from the deck", "Shibuya", 35.659, 139.700, daysAgo: 1, photo: true),
            post("Best ramen so far", "Shinjuku", 35.690, 139.700, daysAgo: 3),
            post("Morning run", "Yoyogi Park", 35.671, 139.695, daysAgo: 6, photo: true),
            post("Rainy Asakusa", "Asakusa", 35.714, 139.796, daysAgo: 12, photo: true),
            post("Quiet Sunday", "Kichijoji", 35.703, 139.579, daysAgo: 20),
            post("Bay lights", "Odaiba", 35.627, 139.776, daysAgo: 35, photo: true),
            post("Old bookshops", "Jimbocho", 35.696, 139.758, daysAgo: 48),
            post("Hot springs", "Hakone", 35.232, 139.024, daysAgo: 60, photo: true),
            post("Temples", "Kyoto", 35.011, 135.768, daysAgo: 90, photo: true),
            post("Night market", "Taipei", 25.033, 121.565, daysAgo: 120, photo: true),
        ]
    }()
}

#Preview {
    NavigationStack { MyMapView(posts: MyMapPreviewData.posts) }
}
#endif
