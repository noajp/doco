//======================================================================
// MARK: - PostServiceLogicTests.swift
// Purpose: PostService の純ロジック層を検証 — DatabasePost→Post マッピング、
//          プライバシー(非公開アカウント)フィルタ、ブロックフィルタ。すべて
//          ネットワーク非依存。
//          ※ createPost / deletePost / fetch* のネットワーク CRUD は Store DI 導入
//            後の別バッチで扱う（本バッチはロジック層のみ）。
// Path: DoCoTests/Services/PostServiceLogicTests.swift
//======================================================================

import XCTest
import CoreLocation
@testable import DoCo

@MainActor
final class PostServiceLogicTests: XCTestCase {

    private var service: PostService { PostService.shared }

    // MARK: - Helpers

    private func makeDBPost(
        userId: UUID = UUID(),
        isAnonymous: Bool? = false,
        isPublic: Bool? = true,
        profile: DatabaseProfile? = nil,
        expiresAt: Date? = nil
    ) -> DatabasePost {
        DatabasePost(
            id: UUID(),
            user_id: userId,
            content: "hello",
            image_url: nil,
            location_name: "Shibuya",
            latitude: 35.6,
            longitude: 139.7,
            is_public: isPublic,
            is_anonymous: isAnonymous,
            created_at: Date(),
            expires_at: expiresAt,
            profiles: profile
        )
    }

    private func makePost(authorId: String, isAnonymous: Bool = false) -> Post {
        Post(
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "t",
            authorName: "n",
            authorId: authorId,
            isAnonymous: isAnonymous
        )
    }

    // MARK: - mapDatabasePostToPost

    func testMap_anonymousPost_masksIdentity() {
        let profile = DatabaseProfile(id: UUID(), display_name: "Real Name",
                                      avatar_url: "http://a", userid: "real", is_private: false)
        let post = service.mapDatabasePostToPost(makeDBPost(isAnonymous: true, profile: profile))
        XCTAssertTrue(post.isAnonymous)
        XCTAssertEqual(post.authorName, "匿名ユーザー")
        XCTAssertEqual(post.authorId, "anonymous", "匿名は実IDを露出しない")
        XCTAssertNil(post.authorUserId)
        XCTAssertNil(post.authorAvatarUrl)
    }

    func testMap_withProfile_usesProfileFields() {
        let uid = UUID()
        let profile = DatabaseProfile(id: uid, display_name: "Alice",
                                      avatar_url: "http://a", userid: "alice", is_private: false)
        let post = service.mapDatabasePostToPost(makeDBPost(userId: uid, isAnonymous: false, profile: profile))
        XCTAssertFalse(post.isAnonymous)
        XCTAssertEqual(post.authorName, "Alice")
        XCTAssertEqual(post.authorAvatarUrl, "http://a")
        XCTAssertEqual(post.authorUserId, "alice")
        XCTAssertEqual(post.authorId, uid.uuidString)
    }

    func testMap_nilProfile_fallsBackToDefaults() {
        let post = service.mapDatabasePostToPost(makeDBPost(isAnonymous: false, profile: nil))
        XCTAssertEqual(post.authorName, "ユーザー")
        XCTAssertNil(post.authorAvatarUrl)
        XCTAssertNil(post.authorUserId)
    }

    func testMap_nilDisplayName_fallsBackToUser() {
        let profile = DatabaseProfile(id: UUID(), display_name: nil,
                                      avatar_url: nil, userid: nil, is_private: false)
        let post = service.mapDatabasePostToPost(makeDBPost(isAnonymous: false, profile: profile))
        XCTAssertEqual(post.authorName, "ユーザー")
    }

    func testMap_isPublicNil_defaultsToTrue() {
        XCTAssertTrue(service.mapDatabasePostToPost(makeDBPost(isPublic: nil)).isPublic)
        XCTAssertFalse(service.mapDatabasePostToPost(makeDBPost(isPublic: false)).isPublic)
    }

    func testMap_mapsLocationAndExpiry() {
        let expiry = Date().addingTimeInterval(86_400)
        let post = service.mapDatabasePostToPost(makeDBPost(expiresAt: expiry))
        XCTAssertEqual(post.location.latitude, 35.6, accuracy: 0.0001)
        XCTAssertEqual(post.location.longitude, 139.7, accuracy: 0.0001)
        XCTAssertEqual(post.locationName, "Shibuya")
        XCTAssertEqual(post.expiresAt, expiry)
    }

    // MARK: - filterBlockedPosts

    func testFilterBlocked_removesBlockedAuthor_keepsOthers() {
        BlockService.shared.blockedUserIds = ["aaaaaaaa-0000-0000-0000-000000000001"]
        defer { BlockService.shared.blockedUserIds = [] }
        // blockedUserIds は小文字保存・post.authorId は大文字でも除去される（#10 の case 対応）
        let posts = [
            makePost(authorId: "AAAAAAAA-0000-0000-0000-000000000001"),
            makePost(authorId: "BBBBBBBB-0000-0000-0000-000000000002")
        ]
        let result = service.filterBlockedPosts(posts)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.authorId, "BBBBBBBB-0000-0000-0000-000000000002")
    }

    func testFilterBlocked_keepsAnonymousPosts() {
        BlockService.shared.blockedUserIds = ["anonymous"]
        defer { BlockService.shared.blockedUserIds = [] }
        let result = service.filterBlockedPosts([makePost(authorId: "anonymous", isAnonymous: true)])
        XCTAssertEqual(result.count, 1, "匿名投稿は常に残す")
    }

    func testFilterBlocked_emptyBlockSet_returnsAll() {
        BlockService.shared.blockedUserIds = []
        let posts = [makePost(authorId: "x"), makePost(authorId: "y")]
        XCTAssertEqual(service.filterBlockedPosts(posts).count, 2)
    }

    // MARK: - applyPrivateAccountFilter（純粋ルール）

    func testPrivateFilter_keepsOwnPost() {
        let me = "11111111-0000-0000-0000-000000000001"
        let result = service.applyPrivateAccountFilter(
            [makePost(authorId: me.uppercased())],
            privateUserIds: [me], currentUserIdLower: me, followingIds: []
        )
        XCTAssertEqual(result.count, 1, "自分の投稿は private 集合に入っていても残す")
    }

    func testPrivateFilter_keepsNonPrivateAuthor() {
        let result = service.applyPrivateAccountFilter(
            [makePost(authorId: "pub-user")],
            privateUserIds: ["someone-else"], currentUserIdLower: "me", followingIds: []
        )
        XCTAssertEqual(result.count, 1)
    }

    func testPrivateFilter_keepsPrivateFollowed() {
        let priv = "priv-user"
        let result = service.applyPrivateAccountFilter(
            [makePost(authorId: priv)],
            privateUserIds: [priv], currentUserIdLower: "me", followingIds: [priv]
        )
        XCTAssertEqual(result.count, 1, "非公開でもフォロー済みなら残す")
    }

    func testPrivateFilter_dropsPrivateNotFollowed() {
        let priv = "priv-user"
        let result = service.applyPrivateAccountFilter(
            [makePost(authorId: priv)],
            privateUserIds: [priv], currentUserIdLower: "me", followingIds: []
        )
        XCTAssertTrue(result.isEmpty, "非公開で未フォローなら除去")
    }

    func testPrivateFilter_keepsAnonymous() {
        let result = service.applyPrivateAccountFilter(
            [makePost(authorId: "anonymous", isAnonymous: true)],
            privateUserIds: ["anonymous"], currentUserIdLower: "me", followingIds: []
        )
        XCTAssertEqual(result.count, 1, "匿名投稿は常に残す")
    }
}
