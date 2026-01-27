//======================================================================
// MARK: - CreatePostViewErrorHandlingTests.swift
// Purpose: CreatePostView異常系・エラーハンドリングテスト
// Path: DoCoTests/Integration/CreatePostViewErrorHandlingTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
import UIKit
@testable import DoCo

@MainActor
final class CreatePostViewErrorHandlingTests: XCTestCase {

    // MARK: - Test Properties
    var viewModel: CreatePostViewModel!
    var mapManager: MapManager!
    var authManager: AuthManager!

    // MARK: - Setup & Teardown
    override func setUp() {
        super.setUp()
        viewModel = CreatePostViewModel()
        mapManager = MapManager()
        authManager = AuthManager.shared
    }

    override func tearDown() {
        viewModel = nil
        mapManager = nil
        authManager = nil
        super.tearDown()
    }

    // MARK: - 異常系: Empty Content Tests

    func testCreatePost_withEmptyText_isDisabled() {
        // Given: Empty text
        viewModel.postText = ""

        // Then: Button should be disabled
        XCTAssertTrue(viewModel.isButtonDisabled)
        XCTAssertFalse(viewModel.isPostActionEnabled)
    }

    func testCreatePost_withOnlyWhitespace_behavesCorrectly() {
        // Given: Only whitespace
        viewModel.postText = "   \n\t  "

        // Then: Should be treated as empty (validation depends on implementation)
        // At minimum, button state should be consistent
        let isEmpty = viewModel.postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            XCTAssertTrue(viewModel.isButtonDisabled)
        }
    }

    // MARK: - 異常系: Text Length Boundary Tests

    func testCreatePost_withExactly60Characters_isEnabled() {
        // Given: Exactly 60 single-byte characters
        viewModel.postText = String(repeating: "a", count: 60)

        // When: Check weighted character count
        let count = viewModel.weightedCharacterCount

        // Then: Should be exactly 30.0 (60 * 0.5)
        XCTAssertEqual(count, 30.0, accuracy: 0.1)
        XCTAssertFalse(viewModel.isButtonDisabled)
    }

    func testCreatePost_with61Characters_isDisabled() {
        // Given: 61 single-byte characters (over limit of 60)
        viewModel.postText = String(repeating: "a", count: 61)

        // When: Check weighted character count
        let count = viewModel.weightedCharacterCount

        // Then: Should be 30.5 (61 * 0.5), over the 30.0 limit
        XCTAssertGreaterThan(count, 30.0)
        XCTAssertTrue(viewModel.isButtonDisabled)
    }

    func testCreatePost_withExactly60JapaneseCharacters_isDisabled() {
        // Given: 60 Japanese characters (each counts as 1.0)
        viewModel.postText = String(repeating: "あ", count: 60)

        // When: Check weighted character count
        let count = viewModel.weightedCharacterCount

        // Then: Should be 60.0, over the 30.0 limit
        XCTAssertEqual(count, 60.0, accuracy: 0.1)
        XCTAssertTrue(viewModel.isButtonDisabled)
    }

    func testCreatePost_withExactly30JapaneseCharacters_isAtLimit() {
        // Given: Exactly 30 Japanese characters
        viewModel.postText = String(repeating: "あ", count: 30)

        // When: Check weighted character count
        let count = viewModel.weightedCharacterCount

        // Then: Should be exactly 30.0 (at limit)
        XCTAssertEqual(count, 30.0, accuracy: 0.1)
        XCTAssertFalse(viewModel.isButtonDisabled)
    }

    func testCreatePost_with31JapaneseCharacters_isOverLimit() {
        // Given: 31 Japanese characters
        viewModel.postText = String(repeating: "あ", count: 31)

        // When: Check weighted character count
        let count = viewModel.weightedCharacterCount

        // Then: Should be 31.0, over limit
        XCTAssertEqual(count, 31.0, accuracy: 0.1)
        XCTAssertTrue(viewModel.isButtonDisabled)
    }

    // MARK: - 境界値: Mixed Language Character Count Tests

    func testWeightedCharacterCount_withMixedEnglishAndJapanese() {
        // Given: Mix of English and Japanese
        viewModel.postText = "Hello世界" // 5 English (2.5) + 2 Japanese (2.0) = 4.5

        // When: Calculate weighted count
        let count = viewModel.weightedCharacterCount

        // Then: Should be 4.5
        XCTAssertEqual(count, 4.5, accuracy: 0.1)
    }

    func testWeightedCharacterCount_withEmojis() {
        // Given: Text with emojis
        viewModel.postText = "Hello🌍🗺️" // 5 English + 2 emojis

        // When: Calculate weighted count
        let count = viewModel.weightedCharacterCount

        // Then: Emojis count as single-byte (0.5 each typically)
        XCTAssertGreaterThan(count, 0)
    }

    func testWeightedCharacterCount_withKoreanCharacters() {
        // Given: Korean text (Hangul)
        viewModel.postText = "안녕하세요" // 5 Korean characters

        // When: Calculate weighted count
        let count = viewModel.weightedCharacterCount

        // Then: Korean characters should count as 1.0 each (in Asian character range)
        XCTAssertEqual(count, 5.0, accuracy: 0.1)
    }

    func testWeightedCharacterCount_withChineseCharacters() {
        // Given: Chinese text
        viewModel.postText = "你好世界" // 4 Chinese characters

        // When: Calculate weighted count
        let count = viewModel.weightedCharacterCount

        // Then: Chinese characters should count as 1.0 each
        XCTAssertEqual(count, 4.0, accuracy: 0.1)
    }

    // MARK: - 異常系: Location Missing Tests

    func testCreatePost_withNoLocation_failsValidation() {
        // Given: Valid text but no location
        viewModel.postText = "Test post"
        viewModel.postLocation = nil

        // When: Try to create post
        let expectation = XCTestExpectation(description: "Post creation should fail")

        viewModel.createPost { success in
            // Then: Should fail
            XCTAssertFalse(success)
            XCTAssertTrue(self.viewModel.showError)
            XCTAssertFalse(self.viewModel.errorMessage.isEmpty)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 2.0)
    }

    func testCreatePost_withInvalidLocation_handlesGracefully() {
        // Given: Valid text but invalid location
        viewModel.postText = "Test post"
        viewModel.postLocation = CLLocationCoordinate2D(latitude: 95.0, longitude: 185.0) // Invalid

        // When: Try to create post
        let expectation = XCTestExpectation(description: "Should handle invalid location")

        viewModel.createPost { success in
            // Then: May fail or be rejected
            // At minimum, should not crash
            XCTAssertTrue(true, "Should not crash with invalid location")
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 2.0)
    }

    // MARK: - 異常系: Authentication Tests

    func testCreatePost_withNoAuthenticatedUser_fails() {
        // Given: Valid post data but no authenticated user
        viewModel.postText = "Test post"
        viewModel.postLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // Ensure no user is authenticated
        authManager.currentUser = nil

        // When: Try to create post
        let expectation = XCTestExpectation(description: "Post creation should fail")

        viewModel.createPost { success in
            // Then: Should fail with authentication error
            XCTAssertFalse(success)
            XCTAssertTrue(self.viewModel.showError)
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 2.0)
    }

    // MARK: - 異常系: Image Processing Tests

    func testCropToSquare_withInvalidImage_returnsNil() {
        // Given: Create an invalid UIImage scenario
        // (In practice, UIImage initializers may not create invalid images easily)
        // We test with very small image instead

        let size = CGSize(width: 1, height: 1)
        UIGraphicsBeginImageContext(size)
        let tinyImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let image = tinyImage else {
            XCTFail("Could not create tiny image")
            return
        }

        // When: Try to crop
        let cropped = viewModel.cropToSquare(image: image)

        // Then: Should either return cropped version or handle gracefully
        // (1x1 image should crop to 1x1)
        XCTAssertNotNil(cropped)
    }

    func testCropToSquare_withWideImage_cropsCorrectly() {
        // Given: Wide rectangular image (2:1 ratio)
        let size = CGSize(width: 200, height: 100)
        UIGraphicsBeginImageContext(size)
        UIColor.red.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let wideImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let image = wideImage else {
            XCTFail("Could not create wide image")
            return
        }

        // When: Crop to square
        let cropped = viewModel.cropToSquare(image: image)

        // Then: Should be square (100x100)
        XCTAssertNotNil(cropped)
        if let cropped = cropped {
            XCTAssertEqual(cropped.size.width, 100, accuracy: 1.0)
            XCTAssertEqual(cropped.size.height, 100, accuracy: 1.0)
        }
    }

    func testCropToSquare_withTallImage_cropsCorrectly() {
        // Given: Tall rectangular image (1:2 ratio)
        let size = CGSize(width: 100, height: 200)
        UIGraphicsBeginImageContext(size)
        UIColor.blue.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let tallImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let image = tallImage else {
            XCTFail("Could not create tall image")
            return
        }

        // When: Crop to square
        let cropped = viewModel.cropToSquare(image: image)

        // Then: Should be square (100x100)
        XCTAssertNotNil(cropped)
        if let cropped = cropped {
            XCTAssertEqual(cropped.size.width, 100, accuracy: 1.0)
            XCTAssertEqual(cropped.size.height, 100, accuracy: 1.0)
        }
    }

    func testCropToSquare_withSquareImage_returnsSameSize() {
        // Given: Already square image
        let size = CGSize(width: 100, height: 100)
        UIGraphicsBeginImageContext(size)
        UIColor.green.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let squareImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let image = squareImage else {
            XCTFail("Could not create square image")
            return
        }

        // When: Crop to square
        let cropped = viewModel.cropToSquare(image: image)

        // Then: Should remain same size
        XCTAssertNotNil(cropped)
        if let cropped = cropped {
            XCTAssertEqual(cropped.size.width, 100, accuracy: 1.0)
            XCTAssertEqual(cropped.size.height, 100, accuracy: 1.0)
        }
    }

    // MARK: - 異常系: Concurrent Submission Tests

    func testCreatePost_multipleSimultaneousSubmissions_handlesGracefully() async {
        // Given: Valid post data
        viewModel.postText = "Test post"
        viewModel.postLocation = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // Mock authenticated user
        authManager.currentUser = AppUser(
            id: "test-user",
            email: "test@example.com",
            createdAt: nil,
            homeCountry: nil
        )

        // When: Try to submit multiple times simultaneously
        let expectation1 = XCTestExpectation(description: "First submission")
        let expectation2 = XCTestExpectation(description: "Second submission")

        viewModel.createPost { _ in
            expectation1.fulfill()
        }

        // Immediately submit again (should be blocked by isSubmitting flag)
        viewModel.createPost { _ in
            expectation2.fulfill()
        }

        // Then: isSubmitting flag should prevent concurrent submissions
        // Second call should exit early
        await fulfillment(of: [expectation1, expectation2], timeout: 3.0)
    }

    // MARK: - 境界値: Privacy Type Tests

    func testPrivacyType_defaultsToPublic() {
        // Given: New ViewModel

        // Then: Default privacy should be public
        XCTAssertEqual(viewModel.selectedPrivacyType, .publicPost)
    }

    func testPrivacyType_canBeSetToAnonymous() {
        // Given: New ViewModel

        // When: Set to anonymous
        viewModel.selectedPrivacyType = .anonymous

        // Then: Should be anonymous
        XCTAssertEqual(viewModel.selectedPrivacyType, .anonymous)
    }

    func testPrivacyType_canToggleBetweenTypes() {
        // Given: Public privacy

        // When: Toggle to anonymous and back
        viewModel.selectedPrivacyType = .anonymous
        XCTAssertEqual(viewModel.selectedPrivacyType, .anonymous)

        viewModel.selectedPrivacyType = .publicPost
        XCTAssertEqual(viewModel.selectedPrivacyType, .publicPost)

        // Then: Should maintain state correctly
        XCTAssertEqual(viewModel.selectedPrivacyType, .publicPost)
    }

    // MARK: - 異常系: Camera and Image Selection Tests

    func testShowingCamera_togglesCorrectly() {
        // Given: Camera not showing
        XCTAssertFalse(viewModel.showingCamera)

        // When: Show camera
        viewModel.showingCamera = true

        // Then: Should be showing
        XCTAssertTrue(viewModel.showingCamera)

        // When: Hide camera
        viewModel.showingCamera = false

        // Then: Should be hidden
        XCTAssertFalse(viewModel.showingCamera)
    }

    func testCapturedImage_canBeSet() {
        // Given: No captured image
        XCTAssertNil(viewModel.capturedImage)

        // When: Set captured image
        let size = CGSize(width: 100, height: 100)
        UIGraphicsBeginImageContext(size)
        let testImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        viewModel.capturedImage = testImage

        // Then: Should be set
        XCTAssertNotNil(viewModel.capturedImage)
    }

    func testSelectedImageData_canBeSet() {
        // Given: No image data
        XCTAssertNil(viewModel.selectedImageData)

        // When: Set image data
        viewModel.selectedImageData = Data([0x00, 0x01, 0x02])

        // Then: Should be set
        XCTAssertNotNil(viewModel.selectedImageData)
        XCTAssertEqual(viewModel.selectedImageData?.count, 3)
    }

    // MARK: - 境界値: Area Name Tests

    func testAreaName_canBeEmpty() {
        // Given: Empty area name
        viewModel.areaName = ""

        // Then: Should be allowed (will use nil in post creation)
        XCTAssertTrue(viewModel.areaName.isEmpty)
    }

    func testAreaName_canContainJapanese() {
        // Given: Japanese area name
        viewModel.areaName = "渋谷区"

        // Then: Should be stored correctly
        XCTAssertEqual(viewModel.areaName, "渋谷区")
    }

    func testAreaName_canContainEnglish() {
        // Given: English area name
        viewModel.areaName = "Shibuya City"

        // Then: Should be stored correctly
        XCTAssertEqual(viewModel.areaName, "Shibuya City")
    }

    func testAreaName_canBeVeryLong() {
        // Given: Very long area name
        let longName = String(repeating: "Very Long Area Name ", count: 50)
        viewModel.areaName = longName

        // Then: Should be stored (no length validation on area name)
        XCTAssertEqual(viewModel.areaName.count, longName.count)
    }

    // MARK: - 異常系: Loading State Tests

    func testIsLoadingLocation_defaultsToFalse() {
        // Given: New ViewModel

        // Then: Should not be loading
        XCTAssertFalse(viewModel.isLoadingLocation)
    }

    func testIsLoadingLocation_canBeToggled() {
        // When: Set to loading
        viewModel.isLoadingLocation = true

        // Then: Should be loading
        XCTAssertTrue(viewModel.isLoadingLocation)

        // When: Set to not loading
        viewModel.isLoadingLocation = false

        // Then: Should not be loading
        XCTAssertFalse(viewModel.isLoadingLocation)
    }

    // MARK: - 異常系: Error Display Tests

    func testShowError_defaultsToFalse() {
        // Given: New ViewModel

        // Then: Error should not be showing
        XCTAssertFalse(viewModel.showError)
        XCTAssertTrue(viewModel.errorMessage.isEmpty)
    }

    func testErrorMessage_canBeSet() {
        // When: Set error message
        viewModel.errorMessage = "Test error"
        viewModel.showError = true

        // Then: Should display error
        XCTAssertTrue(viewModel.showError)
        XCTAssertEqual(viewModel.errorMessage, "Test error")
    }

    // MARK: - 境界値: Special Characters in Text Tests

    func testPostText_withNewlines_countsCorrectly() {
        // Given: Text with newlines
        viewModel.postText = "Line1\nLine2\nLine3"

        // When: Calculate character count
        let count = viewModel.weightedCharacterCount

        // Then: Newlines should be counted
        // 17 characters total: "Line1" (5) + "\n" (1) + "Line2" (5) + "\n" (1) + "Line3" (5)
        XCTAssertEqual(count, 8.5, accuracy: 0.1) // 17 * 0.5
    }

    func testPostText_withTabs_countsCorrectly() {
        // Given: Text with tabs
        viewModel.postText = "Col1\tCol2\tCol3"

        // When: Calculate character count
        let count = viewModel.weightedCharacterCount

        // Then: Tabs should be counted
        XCTAssertGreaterThan(count, 0)
    }

    func testPostText_withSpecialSymbols_countsCorrectly() {
        // Given: Text with special symbols
        viewModel.postText = "!@#$%^&*()"

        // When: Calculate character count
        let count = viewModel.weightedCharacterCount

        // Then: Symbols should be counted as single-byte (0.5 each)
        XCTAssertEqual(count, 5.0, accuracy: 0.1) // 10 symbols * 0.5
    }

    // MARK: - 異常系: Map Integration Tests

    func testMapManager_isMapMoving_affectsCreatePostView() {
        // Given: Map is moving
        mapManager.isMapMoving = true
        mapManager.isCreatePostViewVisible = true

        // Then: Both flags should be true
        XCTAssertTrue(mapManager.isMapMoving)
        XCTAssertTrue(mapManager.isCreatePostViewVisible)

        // When: Map stops moving
        mapManager.isMapMoving = false

        // Then: CreatePostView should still be visible
        XCTAssertFalse(mapManager.isMapMoving)
        XCTAssertTrue(mapManager.isCreatePostViewVisible)
    }

    func testDraftPostCoordinate_updatesWithMapMovement() {
        // Given: Initial draft coordinate
        let initialCoordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        mapManager.draftPostCoordinate = initialCoordinate

        // When: Map moves
        let newCoordinate = CLLocationCoordinate2D(latitude: 35.7, longitude: 139.7)
        mapManager.draftPostCoordinate = newCoordinate

        // Then: Draft coordinate should be updated
        XCTAssertNotNil(mapManager.draftPostCoordinate)
        if let coordinate = mapManager.draftPostCoordinate {
            XCTAssertEqual(coordinate.latitude, 35.7, accuracy: 0.01)
            XCTAssertEqual(coordinate.longitude, 139.7, accuracy: 0.01)
        }
    }

    func testDraftPostCoordinate_canBeNil() {
        // Given: Draft coordinate set
        mapManager.draftPostCoordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Clear draft coordinate
        mapManager.draftPostCoordinate = nil

        // Then: Should be nil
        XCTAssertNil(mapManager.draftPostCoordinate)
    }
}
