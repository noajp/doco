//======================================================================
// MARK: - PostExpirationTests.swift
// Purpose: Post モデルの 1週間自動削除ロジックを境界条件まで検証
// Path: DoCoTests/Models/PostExpirationTests.swift
//======================================================================

import XCTest
import CoreLocation
@testable import DoCo

// Post は SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor プロジェクト設定により
// Codable/Equatable/Hashable conformance が MainActor-isolated。
// テストクラスも @MainActor にして isolation を一致させる。
@MainActor
final class PostExpirationTests: XCTestCase {

    // MARK: - Helpers

    /// 検証用の Post を作成するファクトリ
    private func makePost(
        createdAt: Date = Date(),
        expiresAt: Date? = nil
    ) -> Post {
        return Post(
            id: UUID(),
            createdAt: createdAt,
            expiresAt: expiresAt,
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Tokyo",
            text: "test",
            authorName: "Test User",
            authorId: UUID().uuidString
        )
    }

    private let oneDay: TimeInterval = 24 * 60 * 60
    private let oneWeek: TimeInterval = 7 * 24 * 60 * 60

    // MARK: - Default Lifetime (expiresAt == nil)

    func testIsExpired_freshPost_returnsFalse() {
        let post = makePost(createdAt: Date())
        XCTAssertFalse(post.isExpired, "Fresh post should not be expired")
    }

    func testIsExpired_oneDayOld_returnsFalse() {
        let post = makePost(createdAt: Date().addingTimeInterval(-oneDay))
        XCTAssertFalse(post.isExpired)
    }

    func testIsExpired_sixDays23Hours_returnsFalse() {
        // 6日23時間 = 期限の1時間前
        let past = Date().addingTimeInterval(-(oneWeek - oneDay / 24))
        let post = makePost(createdAt: past)
        XCTAssertFalse(post.isExpired, "Post 1 hour before expiration should not be expired")
    }

    func testIsExpired_exactlySevenDays_returnsTrue() {
        // ちょうど7日経過後は期限切れ (cutoff < Date())
        // テスト実行のわずかな時間差を考慮して 7日 + 1秒前を作成
        let past = Date().addingTimeInterval(-(oneWeek + 1))
        let post = makePost(createdAt: past)
        XCTAssertTrue(post.isExpired, "Post exactly at 7-day boundary should be expired")
    }

    func testIsExpired_eightDaysOld_returnsTrue() {
        let past = Date().addingTimeInterval(-(8 * oneDay))
        let post = makePost(createdAt: past)
        XCTAssertTrue(post.isExpired)
    }

    func testIsExpired_oneYearOld_returnsTrue() {
        let past = Date().addingTimeInterval(-(365 * oneDay))
        let post = makePost(createdAt: past)
        XCTAssertTrue(post.isExpired)
    }

    // MARK: - Explicit expiresAt Override

    func testIsExpired_explicitFutureExpiresAt_overridesCreatedAt() {
        // createdAt は古い (10日前) が、expiresAt が未来 → 期限切れではない
        let past = Date().addingTimeInterval(-(10 * oneDay))
        let future = Date().addingTimeInterval(oneDay)
        let post = makePost(createdAt: past, expiresAt: future)
        XCTAssertFalse(post.isExpired, "Explicit future expiresAt should override default lifetime")
    }

    func testIsExpired_explicitPastExpiresAt_overridesCreatedAt() {
        // createdAt は新しい (今) が、expiresAt が過去 → 期限切れ
        let pastExpiry = Date().addingTimeInterval(-60)
        let post = makePost(createdAt: Date(), expiresAt: pastExpiry)
        XCTAssertTrue(post.isExpired, "Explicit past expiresAt should override default lifetime")
    }

    func testIsExpired_explicitExpiresAt_zeroLifetime() {
        // createdAt == expiresAt の場合、即座に期限切れ扱い
        let now = Date().addingTimeInterval(-1)
        let post = makePost(createdAt: now, expiresAt: now)
        XCTAssertTrue(post.isExpired)
    }

    // MARK: - timeRemaining

    func testTimeRemaining_freshPost_isAbout7Days() {
        let post = makePost(createdAt: Date())
        // ほぼ7日 (テスト実行時間のオフセットで多少前後する)
        XCTAssertEqual(post.timeRemaining, oneWeek, accuracy: 10)
    }

    func testTimeRemaining_expiredPost_isZero() {
        let past = Date().addingTimeInterval(-(8 * oneDay))
        let post = makePost(createdAt: past)
        XCTAssertEqual(post.timeRemaining, 0, "Expired post must report 0 remaining (not negative)")
    }

    func testTimeRemaining_neverNegative() {
        // どれだけ古くても負の値を返さない
        let veryOld = Date().addingTimeInterval(-(1000 * oneDay))
        let post = makePost(createdAt: veryOld)
        XCTAssertGreaterThanOrEqual(post.timeRemaining, 0)
    }

    func testTimeRemaining_explicitExpiresAt_respected() {
        let future = Date().addingTimeInterval(3600) // 1時間後
        let post = makePost(createdAt: Date().addingTimeInterval(-1000 * oneDay), expiresAt: future)
        XCTAssertEqual(post.timeRemaining, 3600, accuracy: 10)
    }

    // MARK: - timeRemainingText

    func testTimeRemainingText_expired_showsExpired() {
        let past = Date().addingTimeInterval(-(8 * oneDay))
        let post = makePost(createdAt: past)
        XCTAssertEqual(post.timeRemainingText, "期限切れ")
    }

    func testTimeRemainingText_freshPost_formattedAsHoursMinutes() {
        let post = makePost(createdAt: Date())
        let text = post.timeRemainingText
        // 7日 = 168時間 程度の表示になる
        XCTAssertTrue(text.contains("時間"), "Expected 時間 in: \(text)")
        XCTAssertTrue(text.contains("分"), "Expected 分 in: \(text)")
        XCTAssertFalse(text.contains("-"), "Should not contain negative numbers")
    }

    func testTimeRemainingText_oneHourLeft_isOneHour() {
        let expiry = Date().addingTimeInterval(3600 + 60) // 1時間1分後
        let post = makePost(createdAt: Date(), expiresAt: expiry)
        XCTAssertTrue(post.timeRemainingText.hasPrefix("1時間"))
    }

    func testTimeRemainingText_atExactExpiration_isExpired() {
        let post = makePost(createdAt: Date(), expiresAt: Date().addingTimeInterval(-1))
        XCTAssertEqual(post.timeRemainingText, "期限切れ")
    }

    // MARK: - Latitude / Longitude Convenience

    func testLocationAccessors_returnCorrectValues() {
        let post = Post(
            location: CLLocationCoordinate2D(latitude: 12.34, longitude: -56.78),
            text: "x",
            authorName: "n",
            authorId: "id"
        )
        XCTAssertEqual(post.latitude, 12.34)
        XCTAssertEqual(post.longitude, -56.78)
    }

    func testUserId_isAliasOfAuthorId() {
        let post = makePost()
        XCTAssertEqual(post.userId, post.authorId)
    }

    // MARK: - Codable Round-Trip

    func testCodable_encodeDecode_roundTrip() throws {
        let original = Post(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: Date(timeIntervalSince1970: 1_700_604_800), // +7d
            location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
            locationName: "Shibuya",
            imageUrl: "https://example.com/i.jpg",
            text: "Hello",
            authorName: "ignored", // Codable では復元されない
            authorId: UUID().uuidString,
            authorUserId: "user_01",
            isPublic: true,
            isAnonymous: false
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Post.self, from: data)

        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.text, original.text)
        XCTAssertEqual(decoded.authorId, original.authorId)
        XCTAssertEqual(decoded.authorUserId, original.authorUserId)
        XCTAssertEqual(decoded.locationName, original.locationName)
        XCTAssertEqual(decoded.imageUrl, original.imageUrl)
        XCTAssertEqual(decoded.latitude, original.latitude, accuracy: 0.000001)
        XCTAssertEqual(decoded.longitude, original.longitude, accuracy: 0.000001)
        XCTAssertEqual(decoded.isPublic, original.isPublic)
        XCTAssertEqual(decoded.isAnonymous, original.isAnonymous)
    }

    func testCodable_missingOptionalFields_decodesWithDefaults() throws {
        // 最小限のJSON: optional フィールドが欠落していてもデコードできる
        let json = """
        {
            "id": "\(UUID().uuidString)",
            "created_at": "2025-01-01T00:00:00Z",
            "content": "minimal",
            "user_id": "author-id",
            "latitude": 35.0,
            "longitude": 139.0
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let post = try decoder.decode(Post.self, from: json)

        XCTAssertNil(post.expiresAt)
        XCTAssertNil(post.locationName)
        XCTAssertNil(post.imageUrl)
        XCTAssertNil(post.authorUserId)
        XCTAssertTrue(post.isPublic, "isPublic should default to true")
        XCTAssertFalse(post.isAnonymous, "isAnonymous should default to false")
    }

    // MARK: - Equatable

    func testEquatable_samePost_isEqual() {
        let id = UUID()
        let createdAt = Date()
        let authorId = "author-1"
        let location = CLLocationCoordinate2D(latitude: 35.0, longitude: 139.0)

        let a = Post(
            id: id, createdAt: createdAt, location: location,
            text: "hi", authorName: "n", authorId: authorId
        )
        let b = Post(
            id: id, createdAt: createdAt, location: location,
            text: "hi", authorName: "n", authorId: authorId
        )
        XCTAssertEqual(a, b)
    }

    func testEquatable_differentText_isNotEqual() {
        let id = UUID()
        let createdAt = Date()
        let location = CLLocationCoordinate2D(latitude: 35.0, longitude: 139.0)

        let a = Post(id: id, createdAt: createdAt, location: location, text: "A", authorName: "n", authorId: "id")
        let b = Post(id: id, createdAt: createdAt, location: location, text: "B", authorName: "n", authorId: "id")
        XCTAssertNotEqual(a, b)
    }

    func testEquatable_differentLocation_isNotEqual() {
        let id = UUID()
        let createdAt = Date()
        let a = Post(
            id: id, createdAt: createdAt,
            location: CLLocationCoordinate2D(latitude: 35.0, longitude: 139.0),
            text: "x", authorName: "n", authorId: "id"
        )
        let b = Post(
            id: id, createdAt: createdAt,
            location: CLLocationCoordinate2D(latitude: 36.0, longitude: 139.0),
            text: "x", authorName: "n", authorId: "id"
        )
        XCTAssertNotEqual(a, b)
    }

    // MARK: - Hashable

    func testHashable_sameId_sameHash() {
        let id = UUID()
        let a = Post(
            id: id,
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "x", authorName: "n", authorId: "id"
        )
        let b = Post(
            id: id,
            location: CLLocationCoordinate2D(latitude: 99, longitude: 99),
            text: "different content",
            authorName: "different",
            authorId: "different"
        )

        // hash は id のみで計算されるため、他のフィールドが違っても同じハッシュ
        XCTAssertEqual(a.hashValue, b.hashValue)
    }

    func testHashable_useInSet_dedupesById() {
        let id = UUID()
        let a = Post(
            id: id,
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "x", authorName: "n", authorId: "id"
        )
        let b = Post(
            id: UUID(),
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "x", authorName: "n", authorId: "id"
        )

        let set: Set<Post> = [a, a, b]
        XCTAssertEqual(set.count, 2)
    }

    // MARK: - Init Defaults

    func testInit_defaultsAreApplied() {
        let post = Post(
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "x", authorName: "n", authorId: "id"
        )
        XCTAssertTrue(post.isPublic, "isPublic default = true")
        XCTAssertFalse(post.isAnonymous, "isAnonymous default = false")
        XCTAssertNil(post.expiresAt, "expiresAt default = nil → uses 7-day calculated cutoff")
        XCTAssertNil(post.imageData)
        XCTAssertNil(post.imageUrl)
        XCTAssertNil(post.authorUserId)
        XCTAssertNil(post.authorAvatarUrl)
    }
}
