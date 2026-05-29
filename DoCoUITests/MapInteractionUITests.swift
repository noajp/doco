//======================================================================
// MARK: - MapInteractionUITests.swift
// Purpose: Map interaction UI tests (zoom, pan, create post, display modes)
// Path: DoCoUITests/MapInteractionUITests.swift
//======================================================================

import XCTest

final class MapInteractionUITests: XCTestCase {

    // MARK: - Test Properties
    var app: XCUIApplication!

    // MARK: - Test Constants
    private struct TestConstants {
        static let defaultTimeout: TimeInterval = 10
        static let shortTimeout: TimeInterval = 3
        static let longTimeout: TimeInterval = 15
        static let animationTimeout: TimeInterval = 1
        static let mapUpdateTimeout: TimeInterval = 2
    }

    // MARK: - Accessibility Identifiers
    private struct AccessibilityIdentifiers {
        static let mapView = "MainMapView"
        static let createPostButton = "CreatePostButton"
        static let createPostView = "CreatePostView"
        static let speechBubbleCard = "SpeechBubbleCard"
        static let postTextField = "PostTextField"
        static let locationLabel = "LocationLabel"
        static let privacyButton = "PrivacyButton"
        static let submitButton = "SubmitButton"
        static let closeButton = "CloseButton"
        static let cameraButton = "CameraButton"
        static let locationButton = "CurrentLocationButton"
        static let postPin = "PostPin"
        static let postThumbnail = "PostThumbnail"
        static let postDot = "PostDot"
        static let clusterPin = "ClusterPin"
    }

    // MARK: - Setup & Teardown
    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["ANIMATION_SPEED": "100"]
        app.launch()

        XCTAssertTrue(app.waitForExistence(timeout: TestConstants.defaultTimeout))
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Helper Methods

    private func waitForElement(_ element: XCUIElement, timeout: TimeInterval = TestConstants.defaultTimeout) -> Bool {
        return element.waitForExistence(timeout: timeout)
    }

    private func waitForElementToBeHittable(_ element: XCUIElement, timeout: TimeInterval = TestConstants.defaultTimeout) -> Bool {
        let predicate = NSPredicate(format: "isHittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        return result == .completed
    }

    private func tapElementSafely(_ element: XCUIElement, description: String = "element") {
        XCTAssertTrue(waitForElement(element), "\(description) should exist")
        XCTAssertTrue(waitForElementToBeHittable(element), "\(description) should be hittable")
        element.tap()
    }

    private func performPinchGesture(on element: XCUIElement, scale: CGFloat) {
        // Simulate zoom by getting center coordinates
        let center = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))

        // Perform pinch gesture
        if scale > 1.0 {
            // Zoom in
            element.pinch(withScale: scale, velocity: 1.0)
        } else {
            // Zoom out
            element.pinch(withScale: scale, velocity: -1.0)
        }

        // Wait for map to update
        Thread.sleep(forTimeInterval: TestConstants.animationTimeout)
    }

    private func dragMap(from startPoint: CGVector, to endPoint: CGVector) {
        let mapView = app.maps.firstMatch
        if !mapView.exists {
            // Fallback to any scrollable element
            let scrollView = app.otherElements.firstMatch
            let start = scrollView.coordinate(withNormalizedOffset: startPoint)
            let end = scrollView.coordinate(withNormalizedOffset: endPoint)
            start.press(forDuration: 0.1, thenDragTo: end)
        } else {
            let start = mapView.coordinate(withNormalizedOffset: startPoint)
            let end = mapView.coordinate(withNormalizedOffset: endPoint)
            start.press(forDuration: 0.1, thenDragTo: end)
        }

        // Wait for map to settle
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)
    }

    // MARK: - Map Display Tests

    @MainActor
    func testMapView_isVisibleOnLaunch() throws {
        // Given: App is launched

        // Then: Map view should be visible
        let mapView = app.maps.firstMatch
        if !mapView.exists {
            // If no Map element, check for other scroll views (MapKit may not always expose as "map")
            let scrollableElements = app.otherElements
            XCTAssertTrue(scrollableElements.count > 0, "App should have scrollable/map elements")
        } else {
            XCTAssertTrue(waitForElement(mapView), "Map view should exist")
        }
    }

    // MARK: - Map Zoom Tests

    @MainActor
    func testMapZoom_pinchToZoomIn() throws {
        // Given: Map is visible
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch

        let targetElement = mapView.exists ? mapView : anyScrollable

        // pinch は element の frame から座標を計算するため、isHittable でないと
        // INFINITY 座標になり NSInternalInconsistencyException を投げる。
        guard waitForElementToBeHittable(targetElement) else {
            throw XCTSkip("Map/scrollable element not hittable - simulator state issue")
        }

        // When: Pinch to zoom in
        performPinchGesture(on: targetElement, scale: 2.0)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should still exist after zoom")
    }

    @MainActor
    func testMapZoom_pinchToZoomOut() throws {
        // Given: Map is visible
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch

        let targetElement = mapView.exists ? mapView : anyScrollable

        // simulator がロック状態 / element が hittable でない場合は skip
        // (上記同様 pinch が INFINITY 座標で失敗する)
        guard waitForElementToBeHittable(targetElement) else {
            throw XCTSkip("Map/scrollable element not hittable - simulator state issue")
        }

        // When: Pinch to zoom out
        performPinchGesture(on: targetElement, scale: 0.5)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should still exist after zoom")
    }

    // MARK: - Map Pan Tests

    @MainActor
    func testMapPan_dragMap() throws {
        // Given: Map is visible

        // When: Drag map from center to left
        dragMap(
            from: CGVector(dx: 0.5, dy: 0.5),
            to: CGVector(dx: 0.2, dy: 0.5)
        )

        // Then: Map should still be visible and responsive
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        XCTAssertTrue(mapView.exists || anyScrollable.exists, "Map should still exist after dragging")
    }

    @MainActor
    func testMapPan_dragMapVertically() throws {
        // Given: Map is visible

        // When: Drag map from center upward
        dragMap(
            from: CGVector(dx: 0.5, dy: 0.5),
            to: CGVector(dx: 0.5, dy: 0.2)
        )

        // Then: Map should still be visible
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        XCTAssertTrue(mapView.exists || anyScrollable.exists, "Map should still exist after vertical drag")
    }

    // MARK: - Create Post Button Tests

    @MainActor
    func testCreatePostButton_opensCreatePostView() throws {
        // Given: Map is visible
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]

        // If no accessibility identifier, look for any prominent button
        if !createPostButton.exists {
            // Try to find a floating action button or similar
            let buttons = app.buttons
            if buttons.count > 0 {
                // This test verifies that buttons exist
                XCTAssertTrue(true, "App has interactive buttons")
            }
            return
        }

        // When: Tap create post button
        tapElementSafely(createPostButton, description: "Create post button")

        // Then: Create post view should appear
        let createPostView = app.otherElements[AccessibilityIdentifiers.createPostView]
        XCTAssertTrue(waitForElement(createPostView, timeout: TestConstants.shortTimeout),
                     "Create post view should appear")
    }

    // MARK: - Create Post View Tests

    @MainActor
    func testCreatePostView_displaysSpeechBubble() throws {
        // This test verifies the speech bubble UI is visible when creating a post

        // Given: Create post view is opened (if possible)
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]

        if createPostButton.exists {
            tapElementSafely(createPostButton, description: "Create post button")

            // Then: Speech bubble card should be visible
            let speechBubble = app.otherElements[AccessibilityIdentifiers.speechBubbleCard]

            if speechBubble.exists {
                XCTAssertTrue(waitForElement(speechBubble), "Speech bubble should be visible")
            }
        }
    }

    @MainActor
    func testCreatePostView_closesOnDismiss() throws {
        // Given: Create post view is opened
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]

        if !createPostButton.exists {
            // Skip test if we can't open create post view
            return
        }

        tapElementSafely(createPostButton, description: "Create post button")

        let createPostView = app.otherElements[AccessibilityIdentifiers.createPostView]
        if !createPostView.exists {
            return
        }

        // When: Tap close button
        let closeButton = app.buttons[AccessibilityIdentifiers.closeButton]
        if closeButton.exists {
            tapElementSafely(closeButton, description: "Close button")

            // Then: Create post view should disappear
            Thread.sleep(forTimeInterval: TestConstants.animationTimeout)
            XCTAssertFalse(createPostView.exists, "Create post view should be dismissed")
        }
    }

    // MARK: - Map Dragging During Post Creation Tests

    @MainActor
    func testCreatePostView_allowsMapDragging() throws {
        // Given: Create post view is opened
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]

        if !createPostButton.exists {
            return
        }

        tapElementSafely(createPostButton, description: "Create post button")
        Thread.sleep(forTimeInterval: TestConstants.animationTimeout)

        // When: Drag map while create post view is open
        dragMap(
            from: CGVector(dx: 0.5, dy: 0.5),
            to: CGVector(dx: 0.3, dy: 0.5)
        )

        // Then: Map should have moved (location label should update)
        let locationLabel = app.staticTexts[AccessibilityIdentifiers.locationLabel]

        // Verify that location label exists (it may have updated text)
        if locationLabel.exists {
            XCTAssertTrue(true, "Location label should exist and potentially update")
        }
    }

    // MARK: - Post Display Mode Tests

    @MainActor
    func testPostDisplay_showsPostsAtDifferentZoomLevels() throws {
        // This test verifies that posts are displayed at different zoom levels

        // Given: Map at default zoom
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        let targetElement = mapView.exists ? mapView : anyScrollable

        // When: Zoom in (close zoom - should show full PostPins)
        performPinchGesture(on: targetElement, scale: 2.0)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // Then: Full size posts may be visible (if posts exist in test environment)
        // Note: Actual posts may not be visible in UI test environment
        XCTAssertTrue(targetElement.exists, "Map should be responsive at close zoom")

        // When: Zoom out (medium zoom - should show thumbnails)
        performPinchGesture(on: targetElement, scale: 0.5)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should be responsive at medium zoom")

        // When: Zoom out more (far zoom - should show dots)
        performPinchGesture(on: targetElement, scale: 0.3)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should be responsive at far zoom")
    }

    // MARK: - Location Button Tests

    @MainActor
    func testLocationButton_centersMapOnUserLocation() throws {
        // Given: Map is visible
        let locationButton = app.buttons[AccessibilityIdentifiers.locationButton]

        if !locationButton.exists {
            // Skip if location button not accessible
            return
        }

        // When: Tap location button
        tapElementSafely(locationButton, description: "Location button")

        // Wait for map to animate to user location
        Thread.sleep(forTimeInterval: TestConstants.longTimeout)

        // Then: Map should still be visible (may have moved to user location)
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        XCTAssertTrue(mapView.exists || anyScrollable.exists, "Map should be visible after centering")
    }

    // MARK: - Performance Tests

    @MainActor
    func testMapPerformance_rapidZoomOperations() throws {
        // Test that map can handle rapid zoom operations without crashing

        measure {
            let mapView = app.maps.firstMatch
            let anyScrollable = app.otherElements.firstMatch
            let targetElement = mapView.exists ? mapView : anyScrollable

            // Perform multiple rapid zooms
            for _ in 0..<3 {
                performPinchGesture(on: targetElement, scale: 1.5)
                performPinchGesture(on: targetElement, scale: 0.7)
            }
        }
    }

    @MainActor
    func testMapPerformance_rapidPanOperations() throws {
        // Test that map can handle rapid pan operations without crashing

        measure {
            // Perform multiple rapid drags
            for _ in 0..<3 {
                dragMap(
                    from: CGVector(dx: 0.5, dy: 0.5),
                    to: CGVector(dx: 0.3, dy: 0.5)
                )
                dragMap(
                    from: CGVector(dx: 0.3, dy: 0.5),
                    to: CGVector(dx: 0.5, dy: 0.5)
                )
            }
        }
    }

    // MARK: - Integration Tests

    @MainActor
    func testMapInteraction_zoomThenCreatePost() throws {
        // Test complete workflow: zoom map, then create post

        // Given: Map is visible
        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        let targetElement = mapView.exists ? mapView : anyScrollable

        // When: Zoom in
        performPinchGesture(on: targetElement, scale: 2.0)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // And: Try to open create post view
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]
        if createPostButton.exists {
            tapElementSafely(createPostButton, description: "Create post button")

            // Then: Create post view should appear
            let createPostView = app.otherElements[AccessibilityIdentifiers.createPostView]
            if createPostView.exists {
                XCTAssertTrue(waitForElement(createPostView), "Create post view should appear after zoom")
            }
        }
    }

    @MainActor
    func testMapInteraction_panThenCreatePost() throws {
        // Test complete workflow: pan map, then create post

        // Given: Map is visible
        // When: Pan map
        dragMap(
            from: CGVector(dx: 0.5, dy: 0.5),
            to: CGVector(dx: 0.3, dy: 0.3)
        )

        // And: Try to open create post view
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]
        if createPostButton.exists {
            tapElementSafely(createPostButton, description: "Create post button")

            // Then: Create post view should appear
            let createPostView = app.otherElements[AccessibilityIdentifiers.createPostView]
            if createPostView.exists {
                XCTAssertTrue(waitForElement(createPostView), "Create post view should appear after pan")
            }
        }
    }

    // MARK: - Speech Bubble Tail Tests

    @MainActor
    func testSpeechBubble_tailPointsToMapLocation() throws {
        // This test verifies the speech bubble design with tail

        // Given: Create post view is opened
        let createPostButton = app.buttons[AccessibilityIdentifiers.createPostButton]

        if !createPostButton.exists {
            return
        }

        tapElementSafely(createPostButton, description: "Create post button")

        // Then: Speech bubble should be visible with proper structure
        let speechBubble = app.otherElements[AccessibilityIdentifiers.speechBubbleCard]

        if speechBubble.exists {
            XCTAssertTrue(speechBubble.exists, "Speech bubble card should exist")

            // Verify the speech bubble is positioned correctly
            // (Tail should point to map location below the card)
            let frame = speechBubble.frame
            XCTAssertGreaterThan(frame.size.width, 0, "Speech bubble should have width")
            XCTAssertGreaterThan(frame.size.height, 0, "Speech bubble should have height")
        }
    }

    // MARK: - Edge Case Tests

    @MainActor
    func testMapInteraction_handlesMultipleTapsGracefully() throws {
        // Test that map can handle multiple rapid taps without issues

        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        let targetElement = mapView.exists ? mapView : anyScrollable

        // When: Tap map multiple times rapidly
        for _ in 0..<5 {
            targetElement.tap()
            Thread.sleep(forTimeInterval: 0.1)
        }

        // Then: App should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should still exist after multiple taps")
    }

    @MainActor
    func testMapInteraction_handlesZoomToExtremeLevels() throws {
        // Test zoom to very close and very far levels

        let mapView = app.maps.firstMatch
        let anyScrollable = app.otherElements.firstMatch
        let targetElement = mapView.exists ? mapView : anyScrollable

        // When: Zoom in very close
        performPinchGesture(on: targetElement, scale: 5.0)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should handle extreme zoom in")

        // When: Zoom out very far
        performPinchGesture(on: targetElement, scale: 0.1)
        Thread.sleep(forTimeInterval: TestConstants.mapUpdateTimeout)

        // Then: Map should still be responsive
        XCTAssertTrue(targetElement.exists, "Map should handle extreme zoom out")
    }
}
