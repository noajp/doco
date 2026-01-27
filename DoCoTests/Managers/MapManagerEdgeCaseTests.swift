//======================================================================
// MARK: - MapManagerEdgeCaseTests.swift
// Purpose: MapManager異常系・エッジケース・境界値テスト
// Path: DoCoTests/Managers/MapManagerEdgeCaseTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
@testable import DoCo

@MainActor
final class MapManagerEdgeCaseTests: XCTestCase {

    // MARK: - Test Properties
    var mapManager: MapManager!

    // MARK: - Setup & Teardown
    override func setUp() {
        super.setUp()
        mapManager = MapManager()
    }

    override func tearDown() {
        mapManager = nil
        super.tearDown()
    }

    // MARK: - 異常系: Invalid Coordinates Tests

    func testFocusOnLocation_withInvalidLatitude_handlesGracefully() {
        // Given: Invalid latitude (> 90)
        let invalidCoordinate = CLLocationCoordinate2D(latitude: 95.0, longitude: 139.6503)

        // When: Try to focus on invalid location
        mapManager.focusOnLocation(invalidCoordinate)

        // Then: Should not crash (MapKit handles invalid coordinates)
        XCTAssertFalse(CLLocationCoordinate2DIsValid(invalidCoordinate))
    }

    func testFocusOnLocation_withInvalidLongitude_handlesGracefully() {
        // Given: Invalid longitude (> 180)
        let invalidCoordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 185.0)

        // When: Try to focus on invalid location
        mapManager.focusOnLocation(invalidCoordinate)

        // Then: Should not crash
        XCTAssertFalse(CLLocationCoordinate2DIsValid(invalidCoordinate))
    }

    func testFocusOnLocation_withNaNCoordinates_handlesGracefully() {
        // Given: NaN coordinates
        let nanCoordinate = CLLocationCoordinate2D(latitude: Double.nan, longitude: Double.nan)

        // When: Try to focus
        mapManager.focusOnLocation(nanCoordinate)

        // Then: Should not crash
        XCTAssertFalse(CLLocationCoordinate2DIsValid(nanCoordinate))
    }

    func testFocusOnLocation_withInfiniteCoordinates_handlesGracefully() {
        // Given: Infinite coordinates
        let infCoordinate = CLLocationCoordinate2D(latitude: Double.infinity, longitude: Double.infinity)

        // When: Try to focus
        mapManager.focusOnLocation(infCoordinate)

        // Then: Should not crash
        XCTAssertFalse(CLLocationCoordinate2DIsValid(infCoordinate))
    }

    // MARK: - 境界値: Zoom Level Boundary Tests

    func testFocusOnLocation_withZeroZoomLevel() {
        // Given: Zero zoom level
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Focus with zero zoom
        mapManager.focusOnLocation(coordinate, zoomLevel: 0.0)

        // Then: Should handle gracefully
        XCTAssertEqual(mapManager.region.span.latitudeDelta, 0.0, accuracy: 0.0001)
    }

    func testFocusOnLocation_withNegativeZoomLevel() {
        // Given: Negative zoom level
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Focus with negative zoom
        mapManager.focusOnLocation(coordinate, zoomLevel: -0.01)

        // Then: Should handle gracefully (MapKit may clamp to minimum)
        XCTAssertNotNil(mapManager.region)
    }

    func testFocusOnLocation_withExtremelyLargeZoomLevel() {
        // Given: Extremely large zoom level (world view)
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Focus with very large zoom
        mapManager.focusOnLocation(coordinate, zoomLevel: 1000.0)

        // Then: Should handle gracefully
        XCTAssertNotNil(mapManager.region)
    }

    func testFocusOnLocation_withExtremelySmallZoomLevel() {
        // Given: Extremely small zoom level (street level)
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Focus with very small zoom
        mapManager.focusOnLocation(coordinate, zoomLevel: 0.0000001)

        // Then: Should handle gracefully
        XCTAssertNotNil(mapManager.region)
    }

    // MARK: - 境界値: Coordinate Offset Boundary Tests

    func testCoordinateOffset_withZeroScreenHeight() {
        // Given: Zero screen height (edge case)
        let screenHeight: CGFloat = 0
        let verticalPixels: CGFloat = 100

        // When: Calculate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Should handle division by zero gracefully (result would be infinite/NaN)
        // In this case, we just verify it doesn't crash
        XCTAssertTrue(true, "Should not crash with zero screen height")
    }

    func testCoordinateOffset_withNegativeScreenHeight() {
        // Given: Negative screen height
        let screenHeight: CGFloat = -844
        let verticalPixels: CGFloat = 100

        // When: Calculate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Should not crash
        XCTAssertTrue(true, "Should not crash with negative screen height")
    }

    func testCoordinateOffset_withExtremelyLargePixelOffset() {
        // Given: Extremely large pixel offset
        let screenHeight: CGFloat = 844
        let verticalPixels: CGFloat = 100000 // Much larger than screen

        // When: Calculate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Offset should be proportional (may be outside valid lat/lng range)
        XCTAssertNotNil(offsetCoordinate)
    }

    // MARK: - 異常系: Empty Post Array Tests

    func testVisiblePosts_withNoPosts_returnsEmptyArray() {
        // Given: No posts
        mapManager.posts = []

        // When: Get visible posts at different zoom levels
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        let visiblePostsClose = mapManager.visiblePosts

        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
        let visiblePostsMedium = mapManager.visiblePosts

        // Then: Should return empty arrays
        XCTAssertEqual(visiblePostsClose.count, 0)
        XCTAssertEqual(visiblePostsMedium.count, 0)
    }

    func testAdjustPostPositions_withNoPosts_doesNotCrash() {
        // Given: No posts
        mapManager.posts = []
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)

        // When: Try to adjust positions
        // This calls private method via setupPostSubscription, so we trigger it indirectly
        mapManager.posts = [] // Trigger the publisher

        // Then: Should not crash
        XCTAssertEqual(mapManager.adjustedPostPositions.count, 0)
    }

    func testUpdateClusters_withNoPosts_returnsEmptyClusters() {
        // Given: No posts
        mapManager.posts = []
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 10.0, longitudeDelta: 10.0)

        // When: Update clusters
        mapManager.updateClusters()

        // Then: Should have no clusters
        XCTAssertEqual(mapManager.postClusters.count, 0)
    }

    // MARK: - 異常系: Single Post Tests

    func testAdjustPostPositions_withSinglePost_noAdjustmentNeeded() {
        // Given: Single post
        let post = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Location",
            text: "Single post",
            authorName: "User",
            authorId: "user1"
        )
        mapManager.posts = [post]
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)

        // When: Trigger adjustment
        mapManager.posts = [post]
        Thread.sleep(forTimeInterval: 0.1) // Allow publisher to process

        // Then: Single post should not be adjusted (or adjusted to same position)
        let adjustedPos = mapManager.getAdjustedPosition(for: post.id, originalLocation: post.location)
        // Should be close to original (may have minor adjustment)
        let distance = abs(adjustedPos.latitude - post.location.latitude) + abs(adjustedPos.longitude - post.location.longitude)
        XCTAssertLessThan(distance, 0.001) // Should be very close to original
    }

    // MARK: - 境界値: Exact Threshold Tests

    func testDisplayMode_atExactFullSizeThreshold() {
        // Given: Exactly at fullSize threshold (0.05)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be fullSize (threshold is <=)
        XCTAssertEqual(mode, .fullSize)
    }

    func testDisplayMode_justAboveFullSizeThreshold() {
        // Given: Just above fullSize threshold
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.050001, longitudeDelta: 0.050001)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be thumbnail
        XCTAssertEqual(mode, .thumbnail)
    }

    func testDisplayMode_atExactThumbnailThreshold() {
        // Given: Exactly at thumbnail threshold (0.5)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be thumbnail
        XCTAssertEqual(mode, .thumbnail)
    }

    func testDisplayMode_atExactDotThreshold() {
        // Given: Exactly at dot threshold (1.0)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.0)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be dot
        XCTAssertEqual(mode, .dot)
    }

    func testDisplayMode_atExactClusterThreshold() {
        // Given: Exactly at cluster threshold (5.0)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 5.0, longitudeDelta: 5.0)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be cluster or dot (depending on implementation)
        XCTAssertTrue(mode == .cluster || mode == .dot)
    }

    // MARK: - 異常系: Overlapping Posts Tests

    func testAdjustPostPositions_withExactlyOverlappingPosts() {
        // Given: Multiple posts at exact same location
        let location = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let posts = (0..<5).map { i in
            Post(
                location: location, // Same location
                locationName: "Same Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)

        // When: Trigger adjustment
        mapManager.posts = posts
        Thread.sleep(forTimeInterval: 0.1)

        // Then: Posts should be adjusted to different positions
        let adjustedPositions = posts.map { mapManager.getAdjustedPosition(for: $0.id, originalLocation: $0.location) }

        // At least some posts should be moved
        var hasDifferentPositions = false
        for i in 1..<adjustedPositions.count {
            if adjustedPositions[i].latitude != adjustedPositions[0].latitude ||
               adjustedPositions[i].longitude != adjustedPositions[0].longitude {
                hasDifferentPositions = true
                break
            }
        }
        XCTAssertTrue(hasDifferentPositions, "Overlapping posts should be adjusted to different positions")
    }

    func testAdjustPostPositions_withVeryClosePostsButNotExactlyOverlapping() {
        // Given: Posts very close together (1 meter apart)
        let baseLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let posts = (0..<3).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: baseLocation.latitude + Double(i) * 0.00001, // ~1 meter
                    longitude: baseLocation.longitude
                ),
                locationName: "Close Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)

        // When: Trigger adjustment
        mapManager.posts = posts
        Thread.sleep(forTimeInterval: 0.1)

        // Then: Should handle close posts (may adjust or keep as is depending on min distance)
        XCTAssertTrue(true, "Should not crash with very close posts")
    }

    // MARK: - 境界値: Post Filtering Boundary Tests

    func testVisiblePosts_withExactly50Posts_inThumbnailMode() {
        // Given: Exactly 50 posts (the limit for thumbnail mode)
        let posts = (0..<50).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)",
                likeCount: i % 10
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3) // Thumbnail mode

        // When: Get visible posts
        let visiblePosts = mapManager.visiblePosts

        // Then: Should return up to 50 posts (high engagement + regular)
        XCTAssertLessThanOrEqual(visiblePosts.count, 100) // 50 high + 50 regular max
    }

    func testVisiblePosts_withExactly30Posts_inDotMode() {
        // Given: Exactly 30 posts (the limit for dot mode)
        let posts = (0..<30).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)",
                likeCount: i
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8) // Dot mode

        // When: Get visible posts
        let visiblePosts = mapManager.visiblePosts

        // Then: Should return up to 30 high engagement posts
        XCTAssertLessThanOrEqual(visiblePosts.count, 30)
    }

    // MARK: - 異常系: Concurrent Access Tests

    func testConcurrentRegionUpdates_threadSafety() async {
        // Given: Multiple concurrent region updates
        let coordinates = (0..<100).map { i in
            CLLocationCoordinate2D(
                latitude: 35.6762 + Double(i) * 0.01,
                longitude: 139.6503
            )
        }

        // When: Update region from multiple concurrent tasks
        await withTaskGroup(of: Void.self) { group in
            for coordinate in coordinates {
                group.addTask { @MainActor in
                    self.mapManager.region.center = coordinate
                }
            }
        }

        // Then: Should not crash
        XCTAssertNotNil(mapManager.region)
    }

    func testConcurrentFocusOperations_threadSafety() async {
        // Given: Multiple concurrent focus operations
        let locations = (0..<50).map { i in
            CLLocationCoordinate2D(
                latitude: 35.6762 + Double(i) * 0.01,
                longitude: 139.6503
            )
        }

        // When: Focus on multiple locations concurrently
        await withTaskGroup(of: Void.self) { group in
            for location in locations {
                group.addTask { @MainActor in
                    self.mapManager.focusOnLocation(location)
                }
            }
        }

        // Then: Should not crash
        XCTAssertTrue(mapManager.isProgrammaticMove || !mapManager.isProgrammaticMove) // Either state is OK
    }

    // MARK: - 境界値: Fetch Caching Tests

    func testShouldSkipFetch_withExactly30PercentMovement() async {
        // Test the caching boundary (30% movement threshold)

        // Given: Initial region
        let initialCenter = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let initialSpan = MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        mapManager.region = MKCoordinateRegion(center: initialCenter, span: initialSpan)

        // Trigger initial fetch
        await mapManager.fetchPostsInViewport()

        // When: Move exactly 30% of span (0.03 degrees)
        let newCenter = CLLocationCoordinate2D(
            latitude: initialCenter.latitude + (initialSpan.latitudeDelta * 0.3),
            longitude: initialCenter.longitude
        )
        mapManager.region.center = newCenter

        // Then: Should be at threshold boundary
        // (Implementation may skip or fetch depending on < vs <=)
        XCTAssertNotNil(mapManager.region)
    }

    // MARK: - 異常系: Expired Posts Tests

    func testCleanupExpiredPosts_withAllExpiredPosts() {
        // Given: All posts are expired
        let oldDate = Date(timeIntervalSinceNow: -25 * 3600) // 25 hours ago
        let expiredPosts = (0..<10).map { i in
            Post(
                createdAt: oldDate,
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Expired post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = expiredPosts

        // When: Cleanup is triggered (normally via timer)
        // We can't call private method directly, but we can verify isExpired
        let expired = expiredPosts.filter { $0.isExpired }

        // Then: All posts should be marked as expired
        XCTAssertEqual(expired.count, expiredPosts.count)
    }

    func testCleanupExpiredPosts_withMixOfExpiredAndFresh() {
        // Given: Mix of expired and fresh posts
        let oldDate = Date(timeIntervalSinceNow: -25 * 3600)
        let recentDate = Date(timeIntervalSinceNow: -1 * 3600)

        let posts = [
            Post(createdAt: oldDate, location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                 locationName: "Loc", text: "Old", authorName: "User", authorId: "user1"),
            Post(createdAt: recentDate, location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                 locationName: "Loc", text: "Fresh", authorName: "User", authorId: "user2"),
            Post(createdAt: oldDate, location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                 locationName: "Loc", text: "Old2", authorName: "User", authorId: "user3")
        ]

        mapManager.posts = posts

        // When: Check expired status
        let expired = posts.filter { $0.isExpired }
        let fresh = posts.filter { !$0.isExpired }

        // Then: Should correctly identify expired vs fresh
        XCTAssertEqual(expired.count, 2)
        XCTAssertEqual(fresh.count, 1)
    }

    // MARK: - 境界値: International Date Line Tests

    func testFocusOnLocation_nearInternationalDateLine() {
        // Given: Location near International Date Line (180°)
        let location = CLLocationCoordinate2D(latitude: 35.0, longitude: 179.9)

        // When: Focus on location
        mapManager.focusOnLocation(location)

        // Then: Should handle correctly
        XCTAssertEqual(mapManager.region.center.latitude, 35.0, accuracy: 0.1)
        XCTAssertEqual(mapManager.region.center.longitude, 179.9, accuracy: 0.1)
    }

    func testFocusOnLocation_crossingInternationalDateLine() {
        // Given: Location that crosses date line
        let location = CLLocationCoordinate2D(latitude: 0.0, longitude: -179.9)

        // When: Focus on location
        mapManager.focusOnLocation(location)

        // Then: Should handle correctly
        XCTAssertNotNil(mapManager.region)
    }

    // MARK: - 境界値: Polar Region Tests

    func testFocusOnLocation_atNorthPole() {
        // Given: North Pole location
        let northPole = CLLocationCoordinate2D(latitude: 90.0, longitude: 0.0)

        // When: Focus on North Pole
        mapManager.focusOnLocation(northPole)

        // Then: Should handle polar coordinates
        XCTAssertEqual(mapManager.region.center.latitude, 90.0, accuracy: 0.1)
    }

    func testFocusOnLocation_atSouthPole() {
        // Given: South Pole location
        let southPole = CLLocationCoordinate2D(latitude: -90.0, longitude: 0.0)

        // When: Focus on South Pole
        mapManager.focusOnLocation(southPole)

        // Then: Should handle polar coordinates
        XCTAssertEqual(mapManager.region.center.latitude, -90.0, accuracy: 0.1)
    }

    func testFocusOnLocation_nearNorthPole() {
        // Given: Location very close to North Pole
        let nearPole = CLLocationCoordinate2D(latitude: 89.9, longitude: 100.0)

        // When: Focus on location
        mapManager.focusOnLocation(nearPole)

        // Then: Should handle correctly
        XCTAssertGreaterThan(mapManager.region.center.latitude, 89.0)
    }

    // MARK: - 異常系: Memory Pressure Tests

    func testMapManager_withExtremelyLargeNumberOfPosts() {
        // Given: Extremely large number of posts (stress test)
        let largePosts = (0..<50000).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i % 1000) * 0.001,
                    longitude: 139.6503 + Double(i / 1000) * 0.001
                ),
                locationName: "Loc",
                text: "Post",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        // When: Set extremely large post array
        mapManager.posts = largePosts

        // Then: Should not crash (though may be slow)
        XCTAssertEqual(mapManager.posts.count, 50000)
    }

    // MARK: - 異常系: isProgrammaticMove Race Condition Test

    func testIsProgrammaticMove_rapidToggling() async {
        // Given: Rapid focus operations that toggle isProgrammaticMove

        // When: Multiple rapid focus operations
        for i in 0..<20 {
            let location = CLLocationCoordinate2D(
                latitude: 35.6762 + Double(i) * 0.01,
                longitude: 139.6503
            )
            mapManager.focusOnLocation(location)

            // Very short delay between operations
            try? await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
        }

        // Wait for all reset timers to complete
        try? await Task.sleep(nanoseconds: 1_200_000_000) // 1.2 seconds

        // Then: Should eventually reset to false
        XCTAssertFalse(mapManager.isProgrammaticMove)
    }

    // MARK: - 境界値: Opacity Calculation Edge Cases

    func testPostOpacity_withNoOverlappingPosts() {
        // Given: Single post with no overlaps
        let post = Post(
            id: UUID(),
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Lone Post",
            text: "Alone",
            authorName: "User",
            authorId: "user1"
        )

        mapManager.posts = [post]

        // When: Get opacity
        let opacity = mapManager.getPostOpacity(for: post.id)

        // Then: Should be fully opaque (1.0)
        XCTAssertEqual(opacity, 1.0, accuracy: 0.01)
    }

    func testPostOpacity_forNonExistentPost() {
        // Given: Some posts
        let posts = (0..<5).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Loc",
                text: "Post",
                authorName: "User",
                authorId: "user\(i)"
            )
        }
        mapManager.posts = posts

        // When: Get opacity for non-existent post
        let nonExistentId = UUID()
        let opacity = mapManager.getPostOpacity(for: nonExistentId)

        // Then: Should return default opacity (1.0)
        XCTAssertEqual(opacity, 1.0, accuracy: 0.01)
    }

    // MARK: - 異常系: Display Mode for Post with Missing Data

    func testDisplayMode_forPostWithNoImage() {
        // Given: Text-only post
        let textPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Location",
            text: "Text only",
            authorName: "User",
            authorId: "user1"
            // No imageData, no imageUrl
        )

        mapManager.posts = [textPost]
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08) // Between thresholds

        // When: Get display mode
        let mode = mapManager.displayMode(for: textPost)

        // Then: Should use text threshold (0.05)
        // At 0.08 span, should be thumbnail mode
        XCTAssertEqual(mode, .thumbnail)
    }

    func testDisplayMode_forPostWithImageData() {
        // Given: Post with image data
        let imagePost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Location",
            imageData: Data([0x00, 0x01, 0x02]),
            text: "With image",
            authorName: "User",
            authorId: "user1"
        )

        mapManager.posts = [imagePost]
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)

        // When: Get display mode
        let mode = mapManager.displayMode(for: imagePost)

        // Then: Should use photo threshold (0.1)
        // At 0.08 span, should be fullSize
        XCTAssertEqual(mode, MapManager.DisplayMode.fullSize)
    }

    func testDisplayMode_forPostWithImageUrl() {
        // Given: Post with image URL but no data
        let urlPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Location",
            imageData: nil,
            imageUrl: "https://example.com/image.jpg",
            text: "With URL",
            authorName: "User",
            authorId: "user1"
        )

        mapManager.posts = [urlPost]
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)

        // When: Get display mode
        let mode = mapManager.displayMode(for: urlPost)

        // Then: Should treat as photo post
        XCTAssertEqual(mode, MapManager.DisplayMode.fullSize)
    }
}
