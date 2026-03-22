//======================================================================
// MARK: - MapContentView.swift
// Function: Main Map Display View
// Overview: Map-based post display with location tracking and POI selection
// Processing: Render map → Show post pins → Track location → Handle POI taps
//======================================================================

import SwiftUI
import MapKit
import CoreLocation
import Combine

struct MapContentView: View {
    @ObservedObject var mapManager: MapManager
    @ObservedObject var locationManager: MapLocationService
    @ObservedObject var postManager: PostManager
    @ObservedObject var authManager: AuthManager
    @EnvironmentObject var appSettings: AppSettings

    @Binding var showingCreatePost: Bool
    @Binding var shouldMoveToCurrentLocation: Bool
    @Binding var tappedLocation: CLLocationCoordinate2D?
    @Binding var vTipPoint: CGPoint
    var hideAnnotations: Bool = false

    @State private var mapCameraPosition: MapCameraPosition = .camera(
        MapCamera(
            centerCoordinate: LandmarkCoordinates.getCurrentLocaleCoordinate(),
            distance: 1500,
            heading: 0,
            pitch: 45
        )
    )

    @State private var selectedPOI: MKMapItem?
    @State private var showPOISheet = false
    @State private var mapSelection: MapSelection<MKMapItem>? = nil
    @State private var pendingFeature: MapFeature?

    // Debouncing for data fetching
    @State private var fetchDebounceTask: Task<Void, Never>?
    @State private var lastUpdateTime: Date = Date()
    @State private var dragDebounceTask: Task<Void, Never>?

    //###########################################################################
    // MARK: - Map View
    // Function: mapView
    // Overview: Main map with annotations, user location, and post pins
    // Processing: Configure Map → Add user location marker → Display post annotations → Handle POI selection
    //###########################################################################

    private var mapView: some View {
        Map(position: $mapCameraPosition, interactionModes: .all, selection: $mapSelection) {
            // User location marker (iOS位置情報許可に基づいて表示/非表示)
            if appSettings.isLocationAuthorized, let userLocation = locationManager.location {
                Annotation("", coordinate: userLocation.coordinate) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.3))
                            .frame(width: 30, height: 30)
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 12, height: 12)
                        Circle()
                            .stroke(Color.white, lineWidth: 2)
                            .frame(width: 12, height: 12)
                    }
                }
            }

            if !hideAnnotations {
                // Post annotations with zoom-level based display mode
                ForEach(mapManager.visiblePosts, id: \.id) { post in
                    let adjustedLocation = mapManager.getAdjustedPosition(for: post.id, originalLocation: post.location)
                    let opacity = mapManager.getPostOpacity(for: post.id)
                    let displayMode = mapManager.displayMode(for: post)
                    if opacity > 0.0 {
                        Annotation("", coordinate: adjustedLocation) {
                            postAnnotationView(for: post, displayMode: displayMode)
                                .id("\(post.id)-\(displayMode)")
                                .opacity(opacity)
                        }
                        .annotationTitles(.hidden)
                    }
                }

                // Cluster annotations for far distance view
                ForEach(mapManager.postClusters) { cluster in
                    Annotation("", coordinate: cluster.location) {
                        ClusterPin(postCount: cluster.postCount) {
                            mapManager.focusOnLocation(cluster.location, zoomLevel: 0.01)
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.hybrid(elevation: .realistic, pointsOfInterest: .all))
        .mapFeatureSelectionAccessory(.callout())
        .mapFeatureSelectionContent { feature in
            let _ = DispatchQueue.main.async { self.pendingFeature = feature }
            Marker("", coordinate: CLLocationCoordinate2D())
        }
    }

    //###########################################################################
    // MARK: - Post Annotation View Builder
    // Function: postAnnotationView
    // Overview: Returns appropriate view based on display mode and post content
    // Processing: Check display mode -> Return PostPin, Thumbnail, or Dot view
    //###########################################################################

    @ViewBuilder
    private func postAnnotationView(for post: Post, displayMode: MapManager.DisplayMode) -> some View {
        switch displayMode {
        case .fullSize:
            // Full PostPin with all details
            PostPin(post: post) {
                // No popup action
            }
            .environmentObject(authManager)
            .environmentObject(LikeService.shared)
            // .environmentObject(CommentService.shared)

        case .thumbnailLarge:
            // Photo posts as large thumbnails (70px), text posts as dots
            if mapManager.hasImageContent(post) {
                PostThumbnailView(post: post, size: 70) {
                    mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                }
            } else {
                PostDotView(post: post) {
                    mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                }
            }

        case .thumbnailSmall:
            // Photo posts as small thumbnails (50px), text posts as dots
            if mapManager.hasImageContent(post) {
                PostThumbnailView(post: post, size: 50) {
                    mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                }
            } else {
                PostDotView(post: post) {
                    mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                }
            }

        case .dot:
            // All posts as dots
            PostDotView(post: post) {
                // Zoom to post location on tap
                mapManager.focusOnLocation(post.location, zoomLevel: 0.01)
            }

        case .cluster:
            // No individual posts in cluster mode
            EmptyView()
        }
    }

    var body: some View {
        mapView
        .mapControls {
            MapCompass()
                .mapControlVisibility(.hidden)
        }
        .onMapCameraChange(frequency: .continuous) { context in
            // Throttle updates to reduce stuttering (max 10 updates per second)
            let now = Date()
            guard now.timeIntervalSince(lastUpdateTime) > 0.1 else { return }
            lastUpdateTime = now

            // Update MapManager's region when map camera changes
            let newRegion = MKCoordinateRegion(
                center: context.camera.centerCoordinate,
                span: context.region.span
            )

            mapManager.region = newRegion

            // プログラムによる移動中でない場合のみ、ユーザーのドラッグと判定
            if !mapManager.isProgrammaticMove && mapManager.isCreatePostViewVisible {
                // まだtrueになっていない場合のみ設定（onChange反応させるため）
                if !mapManager.isMapMoving {
                    mapManager.isMapMoving = true
                }
            }
        }
        .onMapCameraChange { context in
            // Cancel previous fetch task
            fetchDebounceTask?.cancel()
            dragDebounceTask?.cancel()

            // Debounce: wait 0.5 seconds before fetching
            fetchDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds

                guard !Task.isCancelled else { return }

                // マップが止まったことを通知
                await MainActor.run {
                    if mapManager.isCreatePostViewVisible && mapManager.isMapMoving {
                        mapManager.isMapMoving = false
                    }
                }

                // Fetch posts when user stops moving map
                await mapManager.fetchPostsInViewport()

                // Update clusters after fetching
                await MainActor.run {
                    mapManager.updateClusters()
                }
            }

            // Temporarily disable 3D correction to prevent crashes
            // TODO: Re-implement with safer approach
            // let perspectiveCorrectedCenter = calculatePerspectiveCorrectedCenter(
            //     camera: context.camera,
            //     region: context.region
            // )
            // mapManager.draftPostCoordinate = perspectiveCorrectedCenter
        }
        .onAppear {
            locationManager.requestLocation()

            // ユーザーのhome_countryがあれば、その国のランドマークを表示
            Task {
                if let userProfile = authManager.currentUser,
                   let homeCountryCode = userProfile.homeCountry,
                   let country = CountryData.country(for: homeCountryCode) {
                    // ホーム国のランドマークに移動（3Dビュー）
                    mapCameraPosition = .camera(
                        MapCamera(
                            centerCoordinate: country.coordinate,
                            distance: 1000,
                            heading: 0,
                            pitch: 60
                        )
                    )
                    ConsoleLogger.shared.forceLog("MapContentView: Moved to home country \(country.name) at \(country.landmarkName)")
                } else if let location = locationManager.location {
                    // ホーム国が未設定なら現在地を使用
                    mapCameraPosition = .camera(
                        MapCamera(
                            centerCoordinate: location.coordinate,
                            distance: 1000,
                            heading: 0,
                            pitch: 60
                        )
                    )
                } else {
                    // 位置情報もない場合はデバイスのロケールから推測
                    let countryCode = Locale.current.region?.identifier ?? "JP"
                    if let country = CountryData.country(for: countryCode) {
                        mapCameraPosition = .camera(
                            MapCamera(
                                centerCoordinate: country.coordinate,
                                distance: 1000,
                                heading: 0,
                                pitch: 60
                            )
                        )
                        ConsoleLogger.shared.forceLog("MapContentView: Moved to device locale country \(country.name)")
                    }
                }
            }
        }
        .onChange(of: mapManager.shouldUpdateMapPosition) { _, newPosition in
            if let newPosition = newPosition {
                withAnimation(.easeInOut(duration: 0.8)) {
                    mapCameraPosition = newPosition
                }
                // Reset the trigger to allow for subsequent updates
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    mapManager.shouldUpdateMapPosition = nil
                }
            }
        }
        .onChange(of: mapSelection) { _, newSelection in
            if newSelection != nil, let feature = pendingFeature {
                Task {
                    let request = MKMapItemRequest(feature: feature)
                    if let mapItem = try? await request.mapItem {
                        selectedPOI = mapItem
                        showPOISheet = true
                    }
                }
            }
        }
        .sheet(isPresented: $showPOISheet, onDismiss: {
            selectedPOI = nil
            mapSelection = nil
            pendingFeature = nil
        }) {
            if let mapItem = selectedPOI {
                POIDetailSheet(mapItem: mapItem)
            }
        }
    }

    // MARK: - 3D Perspective Correction

    //###########################################################################
    // MARK: - Perspective Correction
    // Function: calculatePerspectiveCorrectedCenter
    // Overview: Correct map center coordinate based on camera pitch
    // Processing: Check pitch angle → Calculate offset factor → Apply latitude correction → Return adjusted coordinate
    //###########################################################################

    private func calculatePerspectiveCorrectedCenter(camera: MapCamera, region: MKCoordinateRegion) -> CLLocationCoordinate2D {
        let pitch = camera.pitch
        let _ = camera.distance

        // If pitch is 0 (top-down view), no correction needed
        guard pitch > 0 else {
            return camera.centerCoordinate
        }

        // Calculate the offset caused by pitch
        // The visible center appears shifted towards the viewer due to perspective
        let pitchRadians = pitch * .pi / 180.0
        let offsetFactor = tan(pitchRadians) * 0.3 // Empirical factor for perspective correction

        // Calculate latitude offset (negative because we shift towards viewer)
        let latitudeOffset = region.span.latitudeDelta * offsetFactor

        // Apply the correction
        let correctedLatitude = camera.centerCoordinate.latitude - latitudeOffset
        let correctedCoordinate = CLLocationCoordinate2D(
            latitude: correctedLatitude,
            longitude: camera.centerCoordinate.longitude
        )

        return correctedCoordinate
    }
}

// MARK: - POI Detail Sheet
struct POIDetailSheet: View {
    let mapItem: MKMapItem

    private var address: String? {
        let placemark = mapItem.placemark
        let components = [
            placemark.thoroughfare,
            placemark.subThoroughfare,
            placemark.locality,
            placemark.administrativeArea
        ].compactMap { $0 }
        return components.isEmpty ? nil : components.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Name
            Text(mapItem.name ?? "Unknown Place")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.white)

            // Address
            if let address {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 20)
                    Text(address)
                        .foregroundColor(.white.opacity(0.8))
                }
                .font(.subheadline)
            }

            // Phone
            if let phone = mapItem.phoneNumber {
                HStack(spacing: 10) {
                    Image(systemName: "phone.fill")
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 20)
                    Text(phone)
                        .foregroundColor(.white.opacity(0.8))
                }
                .font(.subheadline)
            }

            // URL
            if let url = mapItem.url {
                HStack(spacing: 10) {
                    Image(systemName: "globe")
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 20)
                    Link(url.host ?? url.absoluteString, destination: url)
                        .foregroundColor(Color(red: 0.0, green: 0.55, blue: 0.75))
                }
                .font(.subheadline)
            }

            // Open in Apple Maps
            Button(action: {
                mapItem.openInMaps()
            }) {
                HStack {
                    Image(systemName: "map.fill")
                    Text("Open in Maps")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color(red: 0.0, green: 0.55, blue: 0.75))
                .cornerRadius(10)
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0x12 / 255.0, green: 0x12 / 255.0, blue: 0x12 / 255.0))
        .presentationDetents([.height(280), .medium])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Preview

#Preview {
    struct PreviewContainer: View {
        @State private var showingCreatePost = false
        @State private var shouldMoveToCurrentLocation = false
        @State private var tappedLocation: CLLocationCoordinate2D?
        @State private var vTipPoint: CGPoint = CGPoint.zero

        var body: some View {
            MapContentView(
                mapManager: MapManager(),
                locationManager: MapLocationService(),
                postManager: PostManager.shared,
                authManager: AuthManager.shared,
                showingCreatePost: $showingCreatePost,
                shouldMoveToCurrentLocation: $shouldMoveToCurrentLocation,
                tappedLocation: $tappedLocation,
                vTipPoint: $vTipPoint
            )
        }
    }

    return PreviewContainer()
}
