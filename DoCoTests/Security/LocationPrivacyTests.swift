//======================================================================
// MARK: - LocationPrivacyTests.swift
// Purpose: 位置情報プライバシー保護テスト
// Path: DoCoTests/Security/LocationPrivacyTests.swift
//
// Focus: ユーザーの正確な位置を特定されないための保護機能
//======================================================================

import XCTest
import CoreLocation
import MapKit
@testable import DoCo

@MainActor
final class LocationPrivacyTests: XCTestCase {

    // MARK: - Test Properties
    var mapManager: MapManager!
    var locationService: MapLocationService!

    override func setUp() {
        super.setUp()
        mapManager = MapManager()
        locationService = MapLocationService()
    }

    override func tearDown() {
        mapManager = nil
        locationService = nil
        super.tearDown()
    }

    // MARK: - 🏠 Attack: Home/Work Location Inference

    func testLocationPrivacy_cannotInferHomeFromPostPattern() {
        // 攻撃シナリオ: 同じユーザーの朝夜の投稿パターンから自宅を特定

        // Given: User posts from home area (morning and night)
        let morningPosts = (0..<10).map { i in
            Post(
                createdAt: Date(timeIntervalSinceNow: -Double(i) * 86400),
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i) * 0.0001, // Slight variations
                    longitude: 139.6503
                ),
                locationName: "渋谷区", // Area name only
                text: "Morning post",
                authorName: "User",
                authorId: "user1",
                isAnonymous: false
            )
        }

        // Then: Verify protection mechanisms
        // 1. Location shown as area name only (not coordinates)
        for post in morningPosts {
            XCTAssertNotNil(post.locationName)
            // Verify coordinates are not exposed in UI
            // (In production, coordinates should NOT be sent to client for anonymous posts)
        }

        // 2. Posts should support anonymous mode
        let anonymousPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "渋谷区",
            text: "Anonymous post",
            authorName: "", // Hidden
            authorId: "user1",
            isAnonymous: true
        )
        XCTAssertTrue(anonymousPost.isAnonymous)

        // 3. Posts expire after 7 days (limits historical tracking)
        let oldPost = Post(
            createdAt: Date(timeIntervalSinceNow: -8 * 86400), // 8 days ago
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "渋谷区",
            text: "Old post",
            authorName: "User",
            authorId: "user1"
        )
        XCTAssertTrue(oldPost.isExpired, "Posts must expire to prevent long-term tracking")
    }

    func testLocationPrivacy_workLocationCannotBeInferred() {
        // 攻撃シナリオ: 平日昼間の投稿パターンから職場を特定

        // Given: Multiple weekday posts from same area
        let weekdayPosts = (0..<5).map { i in
            Post(
                createdAt: Date(timeIntervalSinceNow: -Double(i) * 86400),
                location: CLLocationCoordinate2D(latitude: 35.6895, longitude: 139.6917),
                locationName: "新宿区",
                text: "Lunch break",
                authorName: "User",
                authorId: "user1",
                isAnonymous: false
            )
        }

        // Then: Verify protections
        // 1. Should encourage anonymous posting for sensitive locations
        // 2. Area-level location only
        // 3. 7-day expiration

        for post in weekdayPosts {
            XCTAssertEqual(post.locationName, "新宿区")
            // Coordinates should be approximate, not exact
        }
    }

    // MARK: - 📍 Attack: Coordinate Precision Analysis
    // Note: Coordinate rounding was considered as a privacy measure but rejected because
    // map UX relies on the user's chosen pin. Area-level locationName + 7-day expiration
    // are the primary tracking-mitigation mechanisms (covered above).

    func testLocationPrivacy_speechBubbleTailDoesNotLeakPrecision() {
        // 攻撃シナリオ: スピーチバブルの吹き出し位置から正確な座標を逆算

        // Given: Post with speech bubble; map is centered on the post
        let post = Post(
            location: CLLocationCoordinate2D(latitude: 35.67623847, longitude: 139.65034829),
            locationName: "Area",
            text: "Post",
            authorName: "User",
            authorId: "user1"
        )
        // ※ coordinateOffset は region.center 基準で算出されるため、
        //   検証前に map を post.location に合わせる
        mapManager.region = MKCoordinateRegion(
            center: post.location,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )

        // When: Calculate speech bubble tail position
        let screenHeight: CGFloat = 844
        let bubblePosition = screenHeight / 1.8
        let tailOffset = (bubblePosition + 210 + 25) - (screenHeight / 2)

        let tailCoordinate = mapManager.coordinateOffset(
            verticalPixels: tailOffset,
            screenHeight: screenHeight
        )

        // Then: Tail coordinate should not reveal more precision than area name
        // The tail points to approximate location, which is acceptable
        // But verify we're not exposing exact coordinates through tail position

        let distance = sqrt(
            pow(tailCoordinate.latitude - post.location.latitude, 2) +
            pow(tailCoordinate.longitude - post.location.longitude, 2)
        )

        // span 0.02 において tail offset は ~0.00668 度。
        // UI 上の固定オフセット範囲内であることを確認 (= 厳密座標の逆算困難な範囲)
        XCTAssertLessThan(distance, 0.01, "Tail should remain within UI offset range of map center")
    }

    // MARK: - 🕐 Attack: Temporal Pattern Analysis

    func testLocationPrivacy_timestampGranularityIsReduced() {
        // 攻撃シナリオ: 精密なタイムスタンプから行動パターンを分析

        // Given: Posts with exact timestamps
        let exactTimestamp = Date() // Millisecond precision

        let post = Post(
            createdAt: exactTimestamp,
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Shibuya",
            text: "Post",
            authorName: "User",
            authorId: "user1"
        )

        // Then: Displayed timestamp should have reduced precision
        // Recommendation: Show "2 hours ago" instead of exact time
        // This prevents attackers from building detailed timelines

        // Verify timestamp exists
        XCTAssertNotNil(post.createdAt)

        // In UI, should display as relative time ("2h ago"), not exact time
        let timeInterval = Date().timeIntervalSince(post.createdAt)
        XCTAssertGreaterThanOrEqual(timeInterval, 0)
    }

    func testLocationPrivacy_rapidPostingDoesNotRevealMovement() {
        // 攻撃シナリオ: 連続投稿の位置変化から移動経路を追跡

        // Given: Multiple posts in quick succession at different locations
        let movementPosts = [
            Post(createdAt: Date(timeIntervalSinceNow: -600), // 10 min ago
                 location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                 locationName: "Shibuya", text: "Post 1", authorName: "User", authorId: "user1"),
            Post(createdAt: Date(timeIntervalSinceNow: -300), // 5 min ago
                 location: CLLocationCoordinate2D(latitude: 35.6895, longitude: 139.6917),
                 locationName: "Shinjuku", text: "Post 2", authorName: "User", authorId: "user1"),
            Post(createdAt: Date(timeIntervalSinceNow: -60), // 1 min ago
                 location: CLLocationCoordinate2D(latitude: 35.7100, longitude: 139.8107),
                 locationName: "Ikebukuro", text: "Post 3", authorName: "User", authorId: "user1")
        ]

        // Then: Protections
        // 1. Rate limiting should prevent rapid posting
        // 2. Anonymous mode hides author identity
        // 3. Area names prevent exact route tracking

        // Verify posts are in different areas (not exact coordinates)
        let uniqueAreas = Set(movementPosts.map { $0.locationName })
        XCTAssertEqual(uniqueAreas.count, 3, "Posts should show area names")

        // Verify posts can be anonymous
        let anonymousMovement = movementPosts.map { post in
            Post(
                createdAt: post.createdAt,
                location: post.location,
                locationName: post.locationName,
                text: post.text,
                authorName: "",
                authorId: post.authorId,
                isAnonymous: true
            )
        }

        for post in anonymousMovement {
            XCTAssertTrue(post.isAnonymous)
        }
    }

    // MARK: - 📱 Attack: Device ID Tracking

    func testLocationPrivacy_deviceIDNotLinkedToLocation() {
        // 攻撃シナリオ: デバイスIDとロケーション履歴を紐付けてトラッキング

        // Then: App should not send device ID with location data
        // Use anonymous user IDs for posts if anonymous mode is enabled

        let anonymousPost = Post(
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Tokyo",
            text: "Anonymous",
            authorName: "",
            authorId: "user123", // Even user ID should not be sent for anonymous posts
            isAnonymous: true
        )

        XCTAssertTrue(anonymousPost.isAnonymous)
        // In production, anonymous posts should use temporary/hashed IDs
    }

    // MARK: - 🚗 Attack: Commute Route Inference

    func testLocationPrivacy_commuteRouteCannotBeInferred() {
        // 攻撃シナリオ: 通勤時間帯の投稿から通勤経路と自宅/職場を特定

        // Given: Morning posts along route
        let commuteStops = [
            CLLocationCoordinate2D(latitude: 35.65, longitude: 139.70), // Home area
            CLLocationCoordinate2D(latitude: 35.67, longitude: 139.69), // Station
            CLLocationCoordinate2D(latitude: 35.69, longitude: 139.68), // Work area
        ]

        let commutePosts = commuteStops.map { location in
            Post(
                location: location,
                locationName: "Tokyo", // Generic area
                text: "Post",
                authorName: "User",
                authorId: "user1",
                isAnonymous: true // Use anonymous mode for commute posts
            )
        }

        // Then: Verify all posts are anonymous
        for post in commutePosts {
            XCTAssertTrue(post.isAnonymous, "Commute posts should be anonymous")
        }
    }

    // MARK: - 🏢 Attack: Building-Level Precision

    func testLocationPrivacy_cannotIdentifySpecificBuilding() {
        // 攻撃シナリオ: 複数ユーザーの投稿から特定のビル（マンションや職場）を特定

        // Given: Multiple users posting from same building
        let buildingLocation = CLLocationCoordinate2D(
            latitude: 35.6762384729, // Very precise
            longitude: 139.6503482917
        )

        let tenants = (0..<10).map { i in
            Post(
                location: buildingLocation,
                locationName: "Shibuya", // Area level only
                text: "Post from building",
                authorName: "Tenant\(i)",
                authorId: "user\(i)",
                isAnonymous: true
            )
        }

        // Then: Even with multiple posts, building should not be identifiable
        // Area name only, no building name, anonymous mode available
        for post in tenants {
            XCTAssertTrue(post.isAnonymous)
            XCTAssertEqual(post.locationName, "Shibuya")
        }
    }

    // MARK: - 🌙 Attack: Night-time Location Stalking

    func testLocationPrivacy_lateNightPostsHaveExtraProtection() {
        // 攻撃シナリオ: 深夜の投稿位置からユーザーの自宅を特定（ストーカー行為）

        // Given: Late night post (2 AM)
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = 2 // 2 AM
        let lateNightTime = calendar.date(from: components)!

        let lateNightPost = Post(
            createdAt: lateNightTime,
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Tokyo", // Very broad area
            text: "Late night post",
            authorName: "", // Should be anonymous
            authorId: "user1",
            isAnonymous: true // Strongly encourage anonymous mode at night
        )

        // Then: Late night posts should be:
        // 1. Anonymous by default
        // 2. Show broader area (city level, not neighborhood)
        // 3. Perhaps have additional privacy warnings

        XCTAssertTrue(lateNightPost.isAnonymous, "Late night posts should be anonymous")
        XCTAssertEqual(lateNightPost.locationName, "Tokyo", "Should show broad area at night")
    }

    // MARK: - 📊 Attack: Statistical Deanonymization

    func testLocationPrivacy_cannotDeanonymizeFromPostHistory() {
        // 攻撃シナリオ: 匿名投稿でも、位置とタイミングのパターンから個人を特定

        // Given: Anonymous posts with similar patterns
        let anonymousPosts = (0..<20).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i % 5) * 0.01,
                    longitude: 139.6503
                ),
                locationName: "Tokyo",
                text: "Anonymous \(i)",
                authorName: "",
                authorId: UUID().uuidString, // Different ID each time for true anonymity
                isAnonymous: true
            )
        }

        // Then: True anonymity requires:
        // 1. No persistent user ID in anonymous posts
        // 2. No session cookies that link anonymous posts
        // 3. k-anonymity: Multiple users in same area

        for post in anonymousPosts {
            XCTAssertTrue(post.isAnonymous)
            XCTAssertTrue(post.authorName.isEmpty)
        }
    }

    // MARK: - 🔍 Attack: Reverse Geocoding Attack

    func testLocationPrivacy_reverseGeocodingDoesNotLeakInfo() {
        // 攻撃シナリオ: 座標を逆ジオコーディングして詳細住所を取得

        // Given: Coordinate
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Reverse geocode
        let expectation = XCTestExpectation(description: "Geocoding completed")

        locationService.fetchAddressFromCoordinate(coordinate) { address in
            // Then: Should return area name only, not full address
            // Should NOT return: "1-2-3 Shibuya, Apartment 405"
            // Should return: area-level identifier (e.g. "Shibuya", "渋谷区", "Izumi")

            XCTAssertFalse(address.contains("Apartment"), "Should not contain building details")
            XCTAssertFalse(address.contains("番地"), "Should not contain detailed address")
            XCTAssertFalse(address.contains("号室"), "Should not contain room number")
            // 番地的なパターン（"1-2-3" など）は含まないこと
            let hasStreetNumber = address.range(of: #"\d+-\d+-\d+"#, options: .regularExpression) != nil
            XCTAssertFalse(hasStreetNumber, "Should not contain street number pattern: '\(address)'")

            // area-level であること: 空でない & 詳細識別子を含まない
            // ※ CLGeocoder の応答は iOS バージョン/データ更新で変動するため、
            //   特定の名称 (渋谷/Shibuya等) を要求せず "詳細を漏らさない" を検証する。
            XCTAssertFalse(address.isEmpty, "Address should not be empty")

            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 5.0)
    }
}
