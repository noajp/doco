//======================================================================
// MARK: - PushNotificationRouteTests.swift
// Purpose: プッシュ通知ペイロードから遷移先を決める処理を検証
// Path: DoCoTests/Repositories/PushNotificationRouteTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class PushNotificationRouteTests: XCTestCase {

    private let actorId = "AAAAAAAA-1111-2222-3333-444444444444"
    private let postId = "BBBBBBBB-1111-2222-3333-444444444444"

    private func payload(type: String, actor: String? = nil, post: String? = nil) -> [AnyHashable: Any] {
        var userInfo: [AnyHashable: Any] = ["type": type]
        if let actor { userInfo["actor_id"] = actor }
        if let post { userInfo["post_id"] = post }
        return userInfo
    }

    // MARK: - 正常系: フォロー系はプロフィールへ

    func testFollowTypes_routeToProfile() {
        for type in ["follow", "follow_request", "follow_accepted"] {
            let route = PushNotificationService.route(from: payload(type: type, actor: actorId))
            XCTAssertEqual(route, .profile(userId: actorId), "type=\(type) はプロフィール遷移であるべき")
        }
    }

    // MARK: - 正常系: 投稿系は投稿へ

    func testPostTypes_routeToPost() {
        for type in ["like", "comment", "new_post"] {
            let route = PushNotificationService.route(
                from: payload(type: type, actor: actorId, post: postId)
            )
            XCTAssertEqual(route, .post(postId: postId), "type=\(type) は投稿遷移であるべき")
        }
    }

    // MARK: - 異常系: 投稿が消えている場合のフォールバック

    func testPostType_withoutPostId_fallsBackToProfile() {
        // 投稿が削除・失効済みでpost_idが無い場合、行き止まりにせず
        // 相手のプロフィールへ逃がす
        let route = PushNotificationService.route(from: payload(type: "like", actor: actorId))
        XCTAssertEqual(route, .profile(userId: actorId))
    }

    func testPostType_withEmptyPostId_fallsBackToProfile() {
        let route = PushNotificationService.route(
            from: payload(type: "new_post", actor: actorId, post: "")
        )
        XCTAssertEqual(route, .profile(userId: actorId))
    }

    func testPostType_withNeitherId_returnsNil() {
        XCTAssertNil(PushNotificationService.route(from: payload(type: "comment")))
    }

    // MARK: - 異常系: 不正・欠損ペイロード

    func testFollowType_withoutActorId_returnsNil() {
        XCTAssertNil(PushNotificationService.route(from: payload(type: "follow")))
    }

    func testFollowType_withEmptyActorId_returnsNil() {
        XCTAssertNil(PushNotificationService.route(from: payload(type: "follow", actor: "")))
    }

    func testUnknownType_returnsNil() {
        // 将来サーバー側に通知種別が増えても、古いクライアントが誤遷移しないこと
        let route = PushNotificationService.route(
            from: payload(type: "future_type", actor: actorId, post: postId)
        )
        XCTAssertNil(route)
    }

    func testMissingType_returnsNil() {
        XCTAssertNil(PushNotificationService.route(from: ["actor_id": actorId]))
    }

    func testEmptyPayload_returnsNil() {
        XCTAssertNil(PushNotificationService.route(from: [:]))
    }

    func testNonStringValues_returnNil() {
        // 型が違う値が入っていてもクラッシュせずnilになること
        let userInfo: [AnyHashable: Any] = ["type": "follow", "actor_id": 12345]
        XCTAssertNil(PushNotificationService.route(from: userInfo))
    }
}
