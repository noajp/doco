//======================================================================
// MARK: - MapManagerFollowingFilterTests.swift
// Purpose: マップの「フォロー中」フィルタの絞り込み規則を検証
// Path: DoCoTests/Managers/MapManagerFollowingFilterTests.swift
//======================================================================

import XCTest
import CoreLocation
@testable import DoCo

@MainActor
final class MapManagerFollowingFilterTests: XCTestCase {

    // MARK: - Fixtures

    private let me = "AAAAAAAA-1111-2222-3333-444444444444"
    private let friend = "BBBBBBBB-1111-2222-3333-444444444444"
    private let stranger = "CCCCCCCC-1111-2222-3333-444444444444"

    private func makePost(authorId: String, isAnonymous: Bool = false, text: String = "post") -> Post {
        Post(
            location: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76),
            text: text,
            authorName: isAnonymous ? "匿名ユーザー" : "User",
            authorId: isAnonymous ? "anonymous" : authorId,
            isAnonymous: isAnonymous
        )
    }

    /// フォロー中ID集合は小文字で保持される(PostService.getFollowingIdsの契約)
    private var followingIds: Set<String> { [friend.lowercased()] }

    // MARK: - 正常系: フィルタOFF

    func testFilterOff_returnsEveryPostUntouched() {
        let posts = [
            makePost(authorId: me),
            makePost(authorId: friend),
            makePost(authorId: stranger),
            makePost(authorId: stranger, isAnonymous: true)
        ]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: false,
            followingIds: followingIds,
            currentUserId: me
        )

        // OFFのときは匿名投稿も含めて一切除外しない
        XCTAssertEqual(result.count, posts.count)
    }

    // MARK: - 正常系: フィルタON

    func testFilterOn_keepsFollowedAuthors() {
        let posts = [makePost(authorId: friend), makePost(authorId: stranger)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.authorId, friend)
    }

    func testFilterOn_alwaysKeepsOwnPosts() {
        // 自分はフォローしていない(followingIdsに自分は含まれない)が、
        // 一般的なフォロー中フィードと同じく自分の投稿は表示され続ける
        let posts = [makePost(authorId: me), makePost(authorId: stranger)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.authorId, me)
    }

    func testFilterOn_excludesStrangers() {
        let posts = [makePost(authorId: stranger)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - 仕様: 匿名投稿は投稿者を特定できないので常に除外

    func testFilterOn_excludesAnonymousPosts_evenFromFollowedAuthor() {
        // posts_feedビューが匿名投稿のuser_idをマスクするため、
        // フォロー中の相手の匿名投稿でも判定できない
        let posts = [makePost(authorId: friend, isAnonymous: true)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertTrue(result.isEmpty)
    }

    func testFilterOn_excludesOwnAnonymousPosts() {
        let posts = [makePost(authorId: me, isAnonymous: true)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - 異常系: ID表記ゆれ・未ログイン

    func testFilterOn_isCaseInsensitiveOnAuthorId() {
        // authorIdはUUIDの大文字表記で来るが、フォローIDは小文字で保持される
        let posts = [makePost(authorId: friend.uppercased())]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: me
        )

        XCTAssertEqual(result.count, 1)
    }

    func testFilterOn_withoutCurrentUser_stillKeepsFollowedAuthors() {
        // 未ログイン/セッション復元中でもフォロー分は壊れずに表示される
        let posts = [makePost(authorId: friend), makePost(authorId: stranger)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: followingIds,
            currentUserId: nil
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.authorId, friend)
    }

    func testFilterOn_withEmptyFollowingIds_keepsOnlyOwnPosts() {
        // 取得失敗時に空集合が返るケース。自分の投稿だけは残る
        let posts = [makePost(authorId: me), makePost(authorId: friend)]

        let result = MapManager.applyFollowingFilter(
            to: posts,
            showFollowingOnly: true,
            followingIds: [],
            currentUserId: me
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.authorId, me)
    }
}
