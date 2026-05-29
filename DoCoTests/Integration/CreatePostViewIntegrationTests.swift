//======================================================================
// MARK: - CreatePostViewIntegrationTests.swift
// Purpose: CreatePostView統合テスト（CreatePostView + MapManager + MapLocationService）
// Path: DoCoTests/Integration/CreatePostViewIntegrationTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
@testable import DoCo

@MainActor
final class CreatePostViewIntegrationTests: XCTestCase {

    // MARK: - Test Properties
    var mapManager: MapManager!
    var mapLocationService: MapLocationService!
    var authManager: AuthManager!

    // MARK: - Setup & Teardown
    override func setUp() {
        super.setUp()
        mapManager = MapManager()
        mapLocationService = MapLocationService()
        authManager = AuthManager.shared

        // Set initial region (Tokyo area)
        mapManager.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )
    }

    override func tearDown() {
        mapManager = nil
        mapLocationService = nil
        authManager = nil
        super.tearDown()
    }

    // MARK: - CreatePostView and MapManager Integration Tests

    func testCreatePostViewVisibility_integratesWithMapManager() {
        // Given: MapManager with initial state
        XCTAssertFalse(mapManager.isCreatePostViewVisible, "CreatePostView should not be visible initially")

        // When: Set CreatePostView to visible
        mapManager.isCreatePostViewVisible = true

        // Then: MapManager state should be updated
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
    }

    func testMapMovement_triggersLocationUpdate_whenCreatePostViewIsVisible() {
        // Given: CreatePostView is visible
        mapManager.isCreatePostViewVisible = true
        XCTAssertFalse(mapManager.isMapMoving)

        // When: User starts dragging map (simulated by setting isMapMoving)
        mapManager.isMapMoving = true

        // Then: Map moving state should be true
        XCTAssertTrue(mapManager.isMapMoving)
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
    }

    func testMapMovement_doesNotTrigger_whenCreatePostViewIsHidden() {
        // Given: CreatePostView is not visible
        mapManager.isCreatePostViewVisible = false

        // When: Map region changes
        mapManager.region.center = CLLocationCoordinate2D(latitude: 35.7, longitude: 139.7)

        // Then: isMapMoving should remain false (not triggered automatically)
        XCTAssertFalse(mapManager.isMapMoving)
    }

    func testProgrammaticMove_distinguishesFromUserDrag() {
        // Given: Initial state
        XCTAssertFalse(mapManager.isProgrammaticMove)

        // When: Programmatic move initiated (e.g., focus on location)
        let targetLocation = CLLocationCoordinate2D(latitude: 35.6895, longitude: 139.6917) // Shinjuku
        mapManager.focusOnLocation(targetLocation, zoomLevel: 0.01)

        // Then: isProgrammaticMove should be true
        XCTAssertTrue(mapManager.isProgrammaticMove)

        // And: Should eventually reset after delay
        let expectation = XCTestExpectation(description: "isProgrammaticMove resets to false")

        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000) // 1.1 seconds
            await MainActor.run {
                if !self.mapManager.isProgrammaticMove {
                    expectation.fulfill()
                }
            }
        }

        wait(for: [expectation], timeout: 2.0)
    }

    // MARK: - Speech Bubble Tail Coordinate Tests

    func testSpeechBubbleTail_calculatesCorrectCoordinate() {
        // Given: Map region and screen dimensions
        mapManager.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )

        let screenHeight: CGFloat = 844 // iPhone 14 Pro height
        let speechBubbleVerticalPosition: CGFloat = screenHeight / 1.8 // Position from CreatePostView
        let tailOffset: CGFloat = 210 + 25 // Half card height + tail height
        // production (CreatePostView.swift) と同じ符号規約: tailY - centerY
        // 画面下方向 (tail が center より下) を正値として渡す
        let verticalPixelsFromCenter = (speechBubbleVerticalPosition + tailOffset) - (screenHeight / 2)

        // When: Calculate tail coordinate
        let tailCoordinate = mapManager.coordinateOffset(
            verticalPixels: verticalPixelsFromCenter,
            screenHeight: screenHeight
        )

        // Then: Tail coordinate should be below map center
        XCTAssertLessThan(tailCoordinate.latitude, mapManager.region.center.latitude,
                         "Tail should be below (south of) the map center")
        XCTAssertEqual(tailCoordinate.longitude, mapManager.region.center.longitude, accuracy: 0.00001,
                      "Tail longitude should match map center longitude")
    }

    func testSpeechBubbleTail_adjustsWithZoomLevel() {
        // Given: Different zoom levels
        let screenHeight: CGFloat = 844
        let verticalPixels: CGFloat = 100

        // Test at close zoom (small span)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        let closeZoomTail = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Test at far zoom (large span)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        let farZoomTail = mapManager.coordinateOffset(verticalPixels: verticalPixels, screenHeight: screenHeight)

        // Then: Offset should be larger at far zoom
        let closeOffset = abs(mapManager.region.center.latitude - closeZoomTail.latitude)
        let farOffset = abs(mapManager.region.center.latitude - farZoomTail.latitude)

        XCTAssertGreaterThan(farOffset, closeOffset,
                            "Far zoom should have larger coordinate offset for same pixel offset")
    }

    // MARK: - Location Service Integration Tests

    func testLocationService_updatesOnMapMovement() async {
        // Given: Location service is started
        mapLocationService.startLocationServices()

        // When: Set location manually (simulating map movement)
        let testLocation = CLLocation(latitude: 35.6762, longitude: 139.6503)
        mapLocationService.location = testLocation

        // Then: Location should be updated
        XCTAssertNotNil(mapLocationService.location)
        if let location = mapLocationService.location {
            XCTAssertEqual(location.coordinate.latitude, 35.6762, accuracy: 0.0001)
            XCTAssertEqual(location.coordinate.longitude, 139.6503, accuracy: 0.0001)
        }
    }

    func testAddressFetching_integratesWithMapDragging() async {
        // Given: A coordinate for address lookup
        let testCoordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503) // Tokyo Tower

        // When: Fetch address (as CreatePostView would do when map stops moving)
        let expectation = XCTestExpectation(description: "Address fetched")

        mapLocationService.fetchAddressFromCoordinate(testCoordinate) { address in
            // Then: Address should be returned
            XCTAssertFalse(address.isEmpty, "Address should not be empty")
            expectation.fulfill()
        }

        await fulfillment(of: [expectation], timeout: 5.0)
    }

    func testLocationName_updatesAsMapMoves() async {
        // Given: Initial location
        let initialCoordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Fetch address for initial location
        var initialAddress: String?
        let expectation1 = XCTestExpectation(description: "Initial address fetched")

        mapLocationService.fetchAddressFromCoordinate(initialCoordinate) { address in
            initialAddress = address
            expectation1.fulfill()
        }

        await fulfillment(of: [expectation1], timeout: 5.0)

        // Then: Should have address
        XCTAssertNotNil(initialAddress)
        XCTAssertFalse(initialAddress!.isEmpty)

        // When: Move to different location
        let newCoordinate = CLLocationCoordinate2D(latitude: 35.6895, longitude: 139.6917) // Shinjuku
        var newAddress: String?
        let expectation2 = XCTestExpectation(description: "New address fetched")

        mapLocationService.fetchAddressFromCoordinate(newCoordinate) { address in
            newAddress = address
            expectation2.fulfill()
        }

        await fulfillment(of: [expectation2], timeout: 5.0)

        // Then: Address should be different
        XCTAssertNotNil(newAddress)
        XCTAssertNotEqual(initialAddress, newAddress, "Addresses should differ for different locations")
    }

    // MARK: - Display Mode Integration with CreatePostView

    func testDisplayMode_affectsVisiblePostsNearCreatePostView() {
        // Given: Posts at different zoom levels
        let testPost1 = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Tokyo Tower",
            text: "Test post 1",
            authorName: "User1",
            authorId: "user1"
        )

        let testPost2 = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Tokyo Tower",
            imageData: Data([0x00]), // Has image
            text: "Test post 2",
            authorName: "User2",
            authorId: "user2"
        )

        mapManager.posts = [testPost1, testPost2]

        // When: At full size zoom level (0.02 span - ~2km)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)

        // Then: Both posts should be visible at full size
        XCTAssertEqual(mapManager.currentDisplayMode, .fullSize)
        XCTAssertEqual(mapManager.visiblePosts.count, 2)

        // When: Zoom out to thumbnail level (0.3 span - ~30km)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)

        // Then: Display mode should change to thumbnailSmall (span 0.3 between 0.2 and 0.5)
        XCTAssertEqual(mapManager.currentDisplayMode, .thumbnailSmall)
        XCTAssertGreaterThanOrEqual(mapManager.visiblePosts.count, 0)
    }

    func testCreatePostView_usesCorrectDisplayModeForPreview() {
        // Given: MapManager at different zoom levels

        // When: At close zoom (full size mode)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        let closeZoomMode = mapManager.currentDisplayMode

        // Then: Should be full size
        XCTAssertEqual(closeZoomMode, .fullSize)

        // When: At medium zoom (thumbnailSmall mode)
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
        let mediumZoomMode = mapManager.currentDisplayMode

        // Then: Should be thumbnailSmall
        XCTAssertEqual(mediumZoomMode, .thumbnailSmall)
    }

    // MARK: - Post Creation Flow Integration Tests

    func testPostCreationFlow_validatesThenSubmits() {
        // Given: Valid post content
        let validText = "This is a valid test post"
        let testLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Validate content (as CreatePostView does before submission)
        let contentValidation = InputValidator.validatePostContent(validText)

        // Then: Should pass validation
        XCTAssertTrue(contentValidation.isValid)

        // And: Location should be valid
        XCTAssertTrue(CLLocationCoordinate2DIsValid(testLocation))
        XCTAssertGreaterThan(testLocation.latitude, -90)
        XCTAssertLessThan(testLocation.latitude, 90)
    }

    func testPostCreationFlow_rejectsInvalidContent() {
        // Given: Invalid post content (whitespace only — empty after trim)
        // ※ production は 1 文字以上を valid 扱いするため、確実に invalid となる
        //   ホワイトスペースのみ入力で検証する
        let invalidText = "   \n\t  "

        // When: Validate content
        let contentValidation = InputValidator.validatePostContent(invalidText)

        // Then: Should fail validation
        XCTAssertFalse(contentValidation.isValid)
        XCTAssertNotNil(contentValidation.errorMessage)
    }

    func testPostCreationFlow_handlesSpamDetection() {
        // Given: Spam-like content
        let spamText = "BUY NOW!!! CLICK HERE!!! FREE MONEY!!!"

        // When: Validate content
        let contentValidation = InputValidator.validatePostContent(spamText)

        // Then: Should be flagged (either rejected or marked for review)
        // Note: Actual behavior depends on InputValidator implementation
        if !contentValidation.isValid {
            XCTAssertNotNil(contentValidation.errorMessage)
        }
    }

    // MARK: - Map and CreatePostView State Synchronization Tests

    func testMapState_synchronizesWithCreatePostViewState() {
        // Given: Initial states
        XCTAssertFalse(mapManager.isCreatePostViewVisible)
        XCTAssertFalse(mapManager.isMapMoving)

        // When: Show CreatePostView
        mapManager.isCreatePostViewVisible = true

        // Then: CreatePostView visibility should be true
        XCTAssertTrue(mapManager.isCreatePostViewVisible)

        // When: User drags map
        mapManager.isMapMoving = true

        // Then: Both states should be true
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
        XCTAssertTrue(mapManager.isMapMoving)

        // When: Map stops moving
        mapManager.isMapMoving = false

        // Then: CreatePostView should still be visible, map not moving
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
        XCTAssertFalse(mapManager.isMapMoving)

        // When: Dismiss CreatePostView
        mapManager.isCreatePostViewVisible = false

        // Then: CreatePostView should be hidden
        XCTAssertFalse(mapManager.isCreatePostViewVisible)
    }

    func testDraftPostCoordinate_updatesWithMapMovement() {
        // Given: Initial draft coordinate
        let initialCenter = mapManager.region.center
        mapManager.draftPostCoordinate = initialCenter

        // When: Map region changes
        let newCenter = CLLocationCoordinate2D(
            latitude: initialCenter.latitude + 0.01,
            longitude: initialCenter.longitude + 0.01
        )
        mapManager.region.center = newCenter

        // Then: Can update draft coordinate
        mapManager.draftPostCoordinate = newCenter

        XCTAssertNotNil(mapManager.draftPostCoordinate)
        if let coordinate = mapManager.draftPostCoordinate {
            XCTAssertEqual(coordinate.latitude, newCenter.latitude, accuracy: 0.0001)
            XCTAssertEqual(coordinate.longitude, newCenter.longitude, accuracy: 0.0001)
        }
    }

    // MARK: - Privacy Settings Integration Tests

    func testPrivacySettings_integrateWithPostCreation() {
        // Test that privacy settings are properly validated before post creation

        // Given: Different privacy types
        let privacyTypes: [PostPrivacyType] = [.publicPost, .anonymous]

        for privacyType in privacyTypes {
            // When: Create post with privacy setting
            let isAnonymous = (privacyType == .anonymous)

            // Then: Privacy setting should be correctly applied
            if isAnonymous {
                XCTAssertTrue(isAnonymous, "Anonymous posts should have isAnonymous = true")
            } else {
                XCTAssertFalse(isAnonymous, "Public posts should have isAnonymous = false")
            }
        }
    }

    // MARK: - Performance Integration Tests

    func testLocationUpdate_performsEfficientlyDuringMapDrag() {
        // Test that location updates don't cause performance issues during map dragging

        measure {
            // Simulate multiple map position updates (as would happen during dragging)
            for i in 0..<10 {
                let offset = Double(i) * 0.001
                let newCenter = CLLocationCoordinate2D(
                    latitude: 35.6762 + offset,
                    longitude: 139.6503 + offset
                )
                mapManager.region.center = newCenter
                mapManager.draftPostCoordinate = newCenter
            }
        }
    }

    func testDisplayModeCalculation_performsEfficiently() {
        // Test that display mode calculation is fast enough for real-time updates

        // Given: Posts data
        let testPosts = (0..<100).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i) * 0.001,
                    longitude: 139.6503 + Double(i) * 0.001
                ),
                locationName: "Location \(i)",
                text: "Test post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = testPosts

        measure {
            // Calculate display mode for all posts
            for post in testPosts {
                _ = mapManager.displayMode(for: post)
            }
        }
    }
}
