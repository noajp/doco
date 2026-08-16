//======================================================================
// MARK: - EngagementCacheTests.swift
// Purpose: LikeService / CommentService のローカル状態とリセット挙動を検証
//          (ネットワークを伴う同期処理は対象外。純粋な状態管理のみ)
// Path: DoCoTests/Repositories/EngagementCacheTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class EngagementCacheTests: XCTestCase {

    private var likeService: LikeService!
    private var commentService: CommentService!

    override func setUp() {
        super.setUp()
        likeService = LikeService.shared
        commentService = CommentService.shared
        // シングルトンを共有するため、各テストの前に状態を空へ戻す
        likeService.reset()
        commentService.reset()
    }

    override func tearDown() {
        likeService.reset()
        commentService.reset()
        likeService = nil
        commentService = nil
        super.tearDown()
    }

    // MARK: - LikeService 正常系

    func testLike_initialState_isEmpty() {
        XCTAssertTrue(likeService.likedPosts.isEmpty)
        XCTAssertTrue(likeService.likeCounts.isEmpty)
    }

    func testLike_unknownPost_reportsNotLikedAndZeroCount() {
        // 未読み込みの投稿でもnilを返さず既定値で答える(UIが分岐不要)
        let postId = UUID()
        XCTAssertFalse(likeService.isLiked(postId))
        XCTAssertEqual(likeService.getLikeCount(for: postId), 0)
    }

    func testLike_readsBackCachedState() {
        let postId = UUID()
        likeService.likedPosts.insert(postId)
        likeService.likeCounts[postId] = 42

        XCTAssertTrue(likeService.isLiked(postId))
        XCTAssertEqual(likeService.getLikeCount(for: postId), 42)
    }

    // MARK: - LikeService: サインアウト時のリセット

    func testLike_reset_clearsEverything() {
        // 別アカウントで再ログインしたとき前ユーザーのハートが残らないこと
        let postId = UUID()
        likeService.likedPosts.insert(postId)
        likeService.likeCounts[postId] = 7

        likeService.reset()

        XCTAssertTrue(likeService.likedPosts.isEmpty)
        XCTAssertTrue(likeService.likeCounts.isEmpty)
        XCTAssertFalse(likeService.isLiked(postId))
        XCTAssertEqual(likeService.getLikeCount(for: postId), 0)
    }

    // MARK: - CommentService 正常系

    func testComment_initialState_isEmpty() {
        XCTAssertTrue(commentService.comments.isEmpty)
        XCTAssertTrue(commentService.commentCounts.isEmpty)
    }

    func testComment_unknownPost_returnsEmptyListAndZeroCount() {
        let postId = UUID()
        XCTAssertTrue(commentService.getComments(for: postId).isEmpty)
        XCTAssertEqual(commentService.getCommentCount(for: postId), 0)
    }

    func testComment_readsBackCachedState() {
        let postId = UUID()
        let comment = Comment(
            postId: postId,
            text: "いいね！",
            authorName: "Satoko",
            authorId: UUID().uuidString
        )
        commentService.comments[postId] = [comment]
        commentService.commentCounts[postId] = 1

        XCTAssertEqual(commentService.getComments(for: postId).count, 1)
        XCTAssertEqual(commentService.getComments(for: postId).first?.text, "いいね！")
        XCTAssertEqual(commentService.getCommentCount(for: postId), 1)
    }

    func testComment_isolatesPostsFromEachOther() {
        // 片方の投稿のコメントがもう片方に混ざらないこと
        let postA = UUID()
        let postB = UUID()
        commentService.comments[postA] = [
            Comment(postId: postA, text: "A", authorName: "A", authorId: "a")
        ]

        XCTAssertEqual(commentService.getComments(for: postA).count, 1)
        XCTAssertTrue(commentService.getComments(for: postB).isEmpty)
    }

    // MARK: - CommentService: サインアウト時のリセット

    func testComment_reset_clearsEverything() {
        let postId = UUID()
        commentService.comments[postId] = [
            Comment(postId: postId, text: "x", authorName: "n", authorId: "i")
        ]
        commentService.commentCounts[postId] = 3

        commentService.reset()

        XCTAssertTrue(commentService.comments.isEmpty)
        XCTAssertTrue(commentService.commentCounts.isEmpty)
        XCTAssertTrue(commentService.getComments(for: postId).isEmpty)
        XCTAssertEqual(commentService.getCommentCount(for: postId), 0)
    }

    // MARK: - 異常系: 空バッチではネットワークを呼ばない

    func testLoadLikes_withEmptyPostList_isNoOp() async {
        await likeService.loadLikes(for: [], userId: nil)
        XCTAssertTrue(likeService.likeCounts.isEmpty)
    }

    func testLoadCommentCounts_withEmptyPostList_isNoOp() async {
        await commentService.loadCommentCounts(for: [])
        XCTAssertTrue(commentService.commentCounts.isEmpty)
    }
}
