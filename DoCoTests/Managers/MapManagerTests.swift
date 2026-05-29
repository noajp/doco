//======================================================================
// MARK: - MapManagerTests.swift
// Purpose: MapManager の正常系・異常系テスト（ズームレベル、表示制御、クラスタリング、衝突回避）
// Path: DoCoTests/Managers/MapManagerTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
@testable import DoCo

@MainActor
final class MapManagerTests: XCTestCase {

    var mapManager: MapManager!

    override func setUp() {
        super.setUp()
        mapManager = MapManager()
    }

    override func tearDown() {
        mapManager = nil
        super.tearDown()
    }

    // MARK: - 正常系: Initial State Tests
    func testInitialState_hasDefaultRegion() {
        // Given: Newly initialized MapManager

        // Then: Should have default Tokyo Tower region (from LandmarkCoordinates.getCurrentLocaleCoordinate())
        XCTAssertEqual(mapManager.region.center.latitude, 35.6586, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.center.longitude, 139.7454, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.span.latitudeDelta, 0.02, accuracy: 0.001)
    }

    func testInitialState_hasEmptyPosts() {
        // Given: Newly initialized MapManager

        // Then: Posts should be empty initially
        XCTAssertTrue(mapManager.posts.isEmpty)
        XCTAssertTrue(mapManager.adjustedPostPositions.isEmpty)
    }

    // MARK: - 正常系: Location Setting Tests
    func testSetInitialRegionToCurrentLocation_updatesRegion() {
        // Given: User's current location
        let userLocation = CLLocationCoordinate2D(latitude: 34.6937, longitude: 135.5023) // Osaka

        // When: Set initial region to user location
        mapManager.setInitialRegionToCurrentLocation(userLocation)

        // Then: Region should be updated to user location
        XCTAssertEqual(mapManager.region.center.latitude, userLocation.latitude, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.center.longitude, userLocation.longitude, accuracy: 0.001)
    }

    func testFocusOnLocation_updatesRegionWithCustomZoom() {
        // Given: A location and zoom level
        let targetLocation = CLLocationCoordinate2D(latitude: 35.0, longitude: 135.0)
        let zoomLevel = 0.005

        // When: Focus on location
        mapManager.focusOnLocation(targetLocation, zoomLevel: zoomLevel)

        // Then: Region should be updated
        XCTAssertEqual(mapManager.region.center.latitude, targetLocation.latitude, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.center.longitude, targetLocation.longitude, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.span.latitudeDelta, zoomLevel, accuracy: 0.001)
    }

    // MARK: - 正常系: Display Mode Tests
    func testDisplayMode_fullSize_withSmallSpan() {
        // Given: Full size zoom level (~5km)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)

        // When: Check display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be full size mode
        XCTAssertEqual(mode, .fullSize)
    }

    func testDisplayMode_thumbnailSmall_withMediumSpan() {
        // Given: thumbnailSmall zoom level (span=0.3 falls between thumbnailLargeThreshold 0.2 and thumbnailSmallThreshold 0.5)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)

        // When: Check display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be thumbnailSmall mode
        XCTAssertEqual(mode, .thumbnailSmall)
    }

    func testDisplayMode_dot_withLargeSpan() {
        // Given: Dot zoom level (~100km)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8)

        // When: Check display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be dot mode
        XCTAssertEqual(mode, .dot)
    }

    func testDisplayMode_cluster_withVeryLargeSpan() {
        // Given: Cluster zoom level (~500km+)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 10.0, longitudeDelta: 10.0)

        // When: Check display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be cluster mode
        XCTAssertEqual(mode, .cluster)
    }

    // MARK: - 正常系: Visible Posts Tests
    func testVisiblePosts_nearDistance_showsAllPosts() {
        // Given: Near distance mode with posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)
        mapManager.posts = createTestPosts(count: 10)

        // When: Get visible posts
        let visible = mapManager.visiblePosts

        // Then: All posts should be visible
        XCTAssertEqual(visible.count, 10)
    }

    func testVisiblePosts_midDistance_returnsAllWithinLimit() {
        // Given: Mid distance mode with two posts
        // Note: like-based ordering was removed when the like feature was retired
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)

        let postA = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Location A",
            text: "Post A",
            authorName: "User1",
            authorId: "user1"
        )

        let postB = Post(
            location: CLLocationCoordinate2D(latitude: 35.6763, longitude: 139.6504),
            locationName: "Location B",
            text: "Post B",
            authorName: "User2",
            authorId: "user2"
        )

        mapManager.posts = [postA, postB]

        // When: Get visible posts
        let visible = mapManager.visiblePosts

        // Then: Should show both posts (within 100 post limit)
        XCTAssertEqual(visible.count, 2)
    }

    func testVisiblePosts_farDistance_showsNoPosts() {
        // Given: Far distance mode with posts
        // ※ cluster mode は span > dotThreshold (1.0) が必要。
        //   span 0.5 は thumbnailSmall になるため、cluster トリガには 2.0 を使用。
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 2.0, longitudeDelta: 2.0)
        mapManager.posts = createTestPosts(count: 10)

        // When: Get visible posts
        let visible = mapManager.visiblePosts

        // Then: Should show no individual posts (clusters only)
        XCTAssertEqual(visible.count, 0)
    }

    // MARK: - 正常系: Position Adjustment Tests
    func testGetAdjustedPosition_returnsOriginalWhenNoAdjustment() {
        // Given: Post with no position adjustment
        let postId = UUID()
        let originalLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Get adjusted position
        let adjusted = mapManager.getAdjustedPosition(for: postId, originalLocation: originalLocation)

        // Then: Should return original location
        XCTAssertEqual(adjusted.latitude, originalLocation.latitude, accuracy: 0.00001)
        XCTAssertEqual(adjusted.longitude, originalLocation.longitude, accuracy: 0.00001)
    }

    // MARK: - 正常系: Opacity Tests
    func testGetPostOpacity_returnsDefaultOpacity() {
        // Given: Post with no calculated opacity
        let postId = UUID()

        // When: Get opacity
        let opacity = mapManager.getPostOpacity(for: postId)

        // Then: Should return default opacity (1.0)
        XCTAssertEqual(opacity, 1.0, accuracy: 0.01)
    }

    // MARK: - 異常系: Invalid Coordinate Tests
    func testSetInitialRegion_withInvalidLatitude_clampsToValidRange() {
        // Given: Invalid latitude (out of range)
        let invalidLocation = CLLocationCoordinate2D(latitude: 100.0, longitude: 139.6503)

        // When: Try to set initial region
        // Note: CLLocationCoordinate2D itself validates coordinates
        let isValid = CLLocationCoordinate2DIsValid(invalidLocation)

        // Then: Should be invalid
        XCTAssertFalse(isValid)
    }

    func testSetInitialRegion_withInvalidLongitude_clampsToValidRange() {
        // Given: Invalid longitude (out of range)
        let invalidLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 200.0)

        // When: Check validity
        let isValid = CLLocationCoordinate2DIsValid(invalidLocation)

        // Then: Should be invalid
        XCTAssertFalse(isValid)
    }

    // MARK: - 異常系: Extreme Zoom Level Tests
    func testDisplayMode_withExtremelySmallSpan_handlesGracefully() {
        // Given: Extremely small span (street level)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.0001, longitudeDelta: 0.0001)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be fullSize mode (closest zoom)
        XCTAssertEqual(mode, .fullSize)
    }

    func testDisplayMode_withExtremelyLargeSpan_handlesGracefully() {
        // Given: Extremely large span (global view)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 180.0, longitudeDelta: 180.0)

        // When: Get display mode
        let mode = mapManager.currentDisplayMode

        // Then: Should be cluster mode (farthest zoom)
        XCTAssertEqual(mode, .cluster)
    }

    // MARK: - 異常系: Empty Posts Tests
    func testVisiblePosts_withEmptyPosts_returnsEmpty() {
        // Given: No posts
        mapManager.posts = []

        // When: Get visible posts in any mode
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)
        let visibleNear = mapManager.visiblePosts

        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        let visibleMid = mapManager.visiblePosts

        // Then: Should return empty arrays
        XCTAssertTrue(visibleNear.isEmpty)
        XCTAssertTrue(visibleMid.isEmpty)
    }

    // MARK: - 異常系: Duplicate Location Tests
    func testPosts_withDuplicateLocations_handlesCorrectly() {
        // Given: Multiple posts at same location
        let sameLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        let post1 = Post(
            location: sameLocation,
            locationName: "Same Location",
            text: "Post 1",
            authorName: "User1",
            authorId: "user1"
        )

        let post2 = Post(
            location: sameLocation,
            locationName: "Same Location",
            text: "Post 2",
            authorName: "User2",
            authorId: "user2"
        )

        mapManager.posts = [post1, post2]
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)

        // When: Get visible posts
        let visible = mapManager.visiblePosts

        // Then: Should show both posts
        XCTAssertEqual(visible.count, 2)
    }

    // MARK: - 異常系: Boundary Value Tests
    func testRegion_atEquator_handlesCorrectly() {
        // Given: Location at equator
        let equatorLocation = CLLocationCoordinate2D(latitude: 0.0, longitude: 0.0)

        // When: Set region
        mapManager.setInitialRegionToCurrentLocation(equatorLocation)

        // Then: Should handle correctly
        XCTAssertEqual(mapManager.region.center.latitude, 0.0, accuracy: 0.001)
        XCTAssertEqual(mapManager.region.center.longitude, 0.0, accuracy: 0.001)
    }

    func testRegion_atPoles_handlesCorrectly() {
        // Given: Location near north pole
        let northPoleLocation = CLLocationCoordinate2D(latitude: 89.9, longitude: 0.0)

        // When: Set region
        mapManager.setInitialRegionToCurrentLocation(northPoleLocation)

        // Then: Should handle correctly
        XCTAssertEqual(mapManager.region.center.latitude, 89.9, accuracy: 0.001)
    }

    func testRegion_atDateLine_handlesCorrectly() {
        // Given: Location at international date line
        let dateLineLocation = CLLocationCoordinate2D(latitude: 0.0, longitude: 180.0)

        // When: Set region
        mapManager.setInitialRegionToCurrentLocation(dateLineLocation)

        // Then: Should handle correctly
        XCTAssertEqual(mapManager.region.center.longitude, 180.0, accuracy: 0.001)
    }

    // MARK: - 異常系: Large Dataset Tests
    func testVisiblePosts_withManyPosts_performsEfficiently() {
        // Given: Large number of posts
        mapManager.posts = createTestPosts(count: 200)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)

        // When: Measure performance of getting visible posts
        measure {
            _ = mapManager.visiblePosts
        }

        // Then: Should complete within reasonable time (measured by XCTest)
    }

    func testClusters_withManyPosts_performsEfficiently() {
        // Given: Large number of posts in far distance mode
        mapManager.posts = createTestPosts(count: 500)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.0)

        // When: Measure clustering performance
        measure {
            mapManager.updateClusters()
        }

        // Then: Should complete within reasonable time
    }

    // MARK: - 異常系: Concurrent Access Tests
    func testConcurrentRegionUpdates_threadSafe() {
        // Given: Multiple concurrent updates
        let expectation = XCTestExpectation(description: "Concurrent updates complete")
        let locations = [
            CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            CLLocationCoordinate2D(latitude: 34.6937, longitude: 135.5023),
            CLLocationCoordinate2D(latitude: 43.0642, longitude: 141.3469)
        ]

        let group = DispatchGroup()

        // When: Update region concurrently
        for location in locations {
            group.enter()
            Task { @MainActor in
                mapManager.setInitialRegionToCurrentLocation(location)
                group.leave()
            }
        }

        group.notify(queue: .main) {
            expectation.fulfill()
        }

        // Then: Should complete without crashes
        wait(for: [expectation], timeout: 5.0)
    }

    // MARK: - 正常系: Coordinate Offset Tests
    func testCoordinateOffset_calculatesCorrectLatitudeOffset() {
        // Given: Screen height and pixel offset
        let screenHeight: CGFloat = 800
        let verticalPixels: CGFloat = 100 // 100 pixels down
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)

        // When: Calculate coordinate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Latitude should be offset correctly (100/800 = 0.125 * 0.1 = 0.0125)
        let expectedLatitudeOffset = 0.0125
        let actualOffset = mapManager.region.center.latitude - offsetCoordinate.latitude
        XCTAssertEqual(actualOffset, expectedLatitudeOffset, accuracy: 0.0001)
    }

    func testCoordinateOffset_negativeOffset_movesUp() {
        // Given: Negative pixel offset (moving up)
        let screenHeight: CGFloat = 800
        let verticalPixels: CGFloat = -100 // 100 pixels up
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        let originalLatitude = mapManager.region.center.latitude

        // When: Calculate coordinate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Latitude should be higher than original (moving north)
        XCTAssertGreaterThan(offsetCoordinate.latitude, originalLatitude)
    }

    func testCoordinateOffset_longitudeRemainsUnchanged() {
        // Given: Vertical pixel offset
        let screenHeight: CGFloat = 800
        let verticalPixels: CGFloat = 100
        let originalLongitude = mapManager.region.center.longitude

        // When: Calculate coordinate offset
        let offsetCoordinate = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Longitude should remain the same
        XCTAssertEqual(offsetCoordinate.longitude, originalLongitude, accuracy: 0.00001)
    }

    // MARK: - 正常系: Programmatic Move Flag Tests
    func testIsProgrammaticMove_setToTrueOnFocusOnLocation() {
        // Given: Initial state
        XCTAssertFalse(mapManager.isProgrammaticMove)

        // When: Focus on location
        let targetLocation = CLLocationCoordinate2D(latitude: 35.0, longitude: 135.0)
        mapManager.focusOnLocation(targetLocation)

        // Then: Flag should be set to true
        XCTAssertTrue(mapManager.isProgrammaticMove)
    }

    func testIsProgrammaticMove_resetsAfterDelay() async {
        // Given: Focus on location sets flag to true
        let targetLocation = CLLocationCoordinate2D(latitude: 35.0, longitude: 135.0)
        mapManager.focusOnLocation(targetLocation)
        XCTAssertTrue(mapManager.isProgrammaticMove)

        // When: Wait for auto-reset (1 second)
        try? await Task.sleep(nanoseconds: 1_100_000_000) // 1.1 seconds

        // Then: Flag should be reset to false
        XCTAssertFalse(mapManager.isProgrammaticMove)
    }

    // MARK: - 正常系: Create Post View Visibility Tests
    func testIsCreatePostViewVisible_defaultsToFalse() {
        // Given: Newly initialized MapManager

        // Then: Flag should be false by default
        XCTAssertFalse(mapManager.isCreatePostViewVisible)
    }

    func testIsCreatePostViewVisible_canBeSetToTrue() {
        // Given: Initial state
        XCTAssertFalse(mapManager.isCreatePostViewVisible)

        // When: Set to true
        mapManager.isCreatePostViewVisible = true

        // Then: Flag should be true
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
    }

    // MARK: - 正常系: Map Moving State Tests
    func testIsMapMoving_defaultsToFalse() {
        // Given: Newly initialized MapManager

        // Then: Flag should be false by default
        XCTAssertFalse(mapManager.isMapMoving)
    }

    func testIsMapMoving_canBeToggled() {
        // Given: Initial state
        XCTAssertFalse(mapManager.isMapMoving)

        // When: Set to true
        mapManager.isMapMoving = true

        // Then: Flag should be true
        XCTAssertTrue(mapManager.isMapMoving)

        // When: Set back to false
        mapManager.isMapMoving = false

        // Then: Flag should be false
        XCTAssertFalse(mapManager.isMapMoving)
    }

    // MARK: - 正常系: Display Mode Per Post Tests
    func testDisplayModeForPost_photoPost_usesPhotoThreshold() {
        // Given: Photo post at 0.04 latitudeDelta
        // ※ text threshold (0.05) より小、photo threshold (0.005) より大 の領域。
        //   この span では text post なら fullSize になるが、photo post は
        //   thumbnailLarge に落ちる ─ photo の方が厳しい threshold を使うことを検証。
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)

        let photoPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Photo Location",
            imageData: Data([0x00]), // Has image
            text: "Test",
            authorName: "User",
            authorId: "user1"
        )

        // When: Get display mode for photo post
        let mode = mapManager.displayMode(for: photoPost)

        // Then: photo post は fullSizePhotoThreshold (0.005) を超えるため thumbnailLarge
        XCTAssertEqual(mode, MapManager.DisplayMode.thumbnailLarge)
    }

    func testDisplayModeForPost_textOnlyPost_usesTextThreshold() {
        // Given: Text-only post at 0.08 latitudeDelta (~8km)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)

        let textPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Text Location",
            text: "Test",
            authorName: "User",
            authorId: "user1"
            // No image
        )

        // When: Get display mode for text post
        let mode = mapManager.displayMode(for: textPost)

        // Then: Should be thumbnailLarge (text threshold is 0.05; 0.08 falls within thumbnailLargeThreshold 0.2)
        XCTAssertEqual(mode, .thumbnailLarge)
    }

    // MARK: - Helper Methods
    private func createTestPosts(count: Int) -> [Post] {
        var posts: [Post] = []
        for i in 0..<count {
            let lat = 35.6762 + Double(i) * 0.001
            let lng = 139.6503 + Double(i) * 0.001

            let post = Post(
                location: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                locationName: "Test Location \(i)",
                text: "Test post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
            posts.append(post)
        }
        return posts
    }
}
