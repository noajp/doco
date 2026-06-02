//======================================================================
// MARK: - BlockServiceTests.swift
// Purpose: BlockService の副作用（キャッシュ更新・投稿除去・自動アンフォロー・
//          モデレーション通報・getBlockedUsers のプロフィール結合）を、
//          BlockStore のモック注入により実ネットワークなしで検証。
//          ブロックは App Store Guideline 1.2 (UGC) の中核機能。
// Path: DoCoTests/Repositories/BlockServiceTests.swift
//======================================================================

import XCTest
import CoreLocation
@testable import DoCo

@MainActor
final class BlockServiceTests: XCTestCase {

    // MARK: - Mock Store

    final class MockBlockStore: BlockStore {
        var userId = "AAAA1111-0000-0000-0000-000000000001" // 大文字（SDK が返す形）
        var currentUserIdError: Error?

        private(set) var insertedBlocks: [(blocker: String, blocked: String)] = []
        private(set) var deletedBlocks: [(blocker: String, blocked: String)] = []
        private(set) var deletedFollows: [(follower: String, following: String)] = []
        private(set) var moderationReports: [(reporter: String, target: String)] = []

        var blockedIds: [String] = []
        var blockRows: [BlockRow] = []
        var profiles: [BlockedProfileRow] = []

        func currentUserId() async throws -> String {
            if let e = currentUserIdError { throw e }
            return userId
        }
        func insertBlock(blockerId: String, blockedId: String) async throws {
            insertedBlocks.append((blockerId, blockedId))
        }
        func deleteBlock(blockerId: String, blockedId: String) async throws {
            deletedBlocks.append((blockerId, blockedId))
        }
        func deleteFollow(followerId: String, followingId: String) async throws {
            deletedFollows.append((followerId, followingId))
        }
        func insertModerationReport(reporterId: String, targetUserId: String) async throws {
            moderationReports.append((reporterId, targetUserId))
        }
        func fetchBlockedIds(blockerId: String) async throws -> [String] { blockedIds }
        func fetchBlockRows(blockerId: String) async throws -> [BlockRow] { blockRows }
        func fetchProfiles(ids: [String]) async throws -> [BlockedProfileRow] { profiles }
    }

    // MARK: - Helpers

    override func setUp() async throws {
        try await super.setUp()
        PostService.shared.posts = []
    }

    override func tearDown() async throws {
        PostService.shared.posts = []
        try await super.tearDown()
    }

    private func makePost(authorId: String) -> Post {
        Post(
            location: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            text: "t",
            authorName: "n",
            authorId: authorId
        )
    }

    // MARK: - blockUser 副作用

    func testBlockUser_insertsBlock_updatesCache_returnsTrue() async {
        let mock = MockBlockStore()
        let svc = BlockService(store: mock)
        let target = "BBBB2222-0000-0000-0000-000000000002"

        let ok = await svc.blockUser(userId: target)

        XCTAssertTrue(ok)
        XCTAssertTrue(svc.blockedUserIds.contains(target.lowercased()), "キャッシュに小文字で追加される")
        XCTAssertEqual(mock.insertedBlocks.count, 1)
        XCTAssertEqual(mock.insertedBlocks.first?.blocker, mock.userId.lowercased())
        XCTAssertEqual(mock.insertedBlocks.first?.blocked, target.lowercased())
    }

    func testBlockUser_removesBlockedAuthorsPostsFromFeedCache() async {
        let mock = MockBlockStore()
        let svc = BlockService(store: mock)
        let target = "CCCC3333-0000-0000-0000-000000000003"
        PostService.shared.posts = [makePost(authorId: target), makePost(authorId: "other-user")]

        _ = await svc.blockUser(userId: target)

        XCTAssertFalse(
            PostService.shared.posts.contains { $0.authorId.lowercased() == target.lowercased() },
            "ブロック相手の投稿はフィードキャッシュから除去される"
        )
        XCTAssertTrue(PostService.shared.posts.contains { $0.authorId == "other-user" },
                      "無関係な投稿は残る")
    }

    func testBlockUser_autoUnfollowsBothDirections() async {
        let mock = MockBlockStore()
        let svc = BlockService(store: mock)
        let target = "DDDD4444-0000-0000-0000-000000000004"

        _ = await svc.blockUser(userId: target)

        XCTAssertEqual(mock.deletedFollows.count, 2, "双方向のフォローを解除する")
        let me = mock.userId.lowercased()
        let t = target.lowercased()
        XCTAssertTrue(mock.deletedFollows.contains { $0.follower == me && $0.following == t })
        XCTAssertTrue(mock.deletedFollows.contains { $0.follower == t && $0.following == me })
    }

    func testBlockUser_writesModerationReport() async {
        let mock = MockBlockStore()
        let svc = BlockService(store: mock)
        let target = "EEEE5555-0000-0000-0000-000000000005"

        _ = await svc.blockUser(userId: target)

        XCTAssertEqual(mock.moderationReports.count, 1, "ブロックはモデレーション通報を自動記録する")
        XCTAssertEqual(mock.moderationReports.first?.reporter, mock.userId.lowercased())
        XCTAssertEqual(mock.moderationReports.first?.target, target, "target_id は生の userId（挙動保存）")
    }

    func testBlockUser_whenStoreThrows_returnsFalse_andLeavesCacheUntouched() async {
        let mock = MockBlockStore()
        mock.currentUserIdError = NSError(domain: "test", code: 1)
        let svc = BlockService(store: mock)

        let ok = await svc.blockUser(userId: "x")

        XCTAssertFalse(ok)
        XCTAssertTrue(svc.blockedUserIds.isEmpty)
        XCTAssertEqual(mock.insertedBlocks.count, 0)
    }

    // MARK: - loadBlockedUsers

    func testLoadBlockedUsers_populatesCacheFromStore() async {
        let mock = MockBlockStore()
        mock.blockedIds = ["u1", "u2", "u3"]
        let svc = BlockService(store: mock)

        await svc.loadBlockedUsers()

        XCTAssertEqual(svc.blockedUserIds, ["u1", "u2", "u3"])
    }

    // MARK: - unblockUser

    func testUnblockUser_deletesBlock_removesFromCache() async {
        let mock = MockBlockStore()
        let svc = BlockService(store: mock)
        svc.blockedUserIds = ["target", "keep"]

        let ok = await svc.unblockUser(userId: "target")

        XCTAssertTrue(ok)
        XCTAssertFalse(svc.blockedUserIds.contains("target"))
        XCTAssertTrue(svc.blockedUserIds.contains("keep"))
        XCTAssertEqual(mock.deletedBlocks.count, 1)
        XCTAssertEqual(mock.deletedBlocks.first?.blocked, "target")
    }

    // MARK: - getBlockedUsers（プロフィール結合 + フォールバック）

    func testGetBlockedUsers_mapsProfiles_andFallsBackToUnknownUser() async {
        let mock = MockBlockStore()
        mock.blockRows = [
            BlockRow(id: "r1", blocked_id: "user-a", created_at: "2026-01-01T00:00:00.000Z"),
            BlockRow(id: "r2", blocked_id: "user-b", created_at: "2026-01-02T00:00:00.000Z")
        ]
        mock.profiles = [
            BlockedProfileRow(id: "user-a", display_name: "Alice", avatar_url: "http://a")
            // user-b はプロフィールなし → "Unknown User"
        ]
        let svc = BlockService(store: mock)

        let list = await svc.getBlockedUsers()

        XCTAssertEqual(list.count, 2)
        let a = list.first { $0.userId == "user-a" }
        XCTAssertEqual(a?.displayName, "Alice")
        XCTAssertEqual(a?.avatarUrl, "http://a")
        let b = list.first { $0.userId == "user-b" }
        XCTAssertEqual(b?.displayName, "Unknown User", "プロフィール欠落時はフォールバック")
        XCTAssertNil(b?.avatarUrl)
    }

    func testGetBlockedUsers_emptyRecords_returnsEmpty() async {
        let mock = MockBlockStore()
        mock.blockRows = []
        let svc = BlockService(store: mock)

        let list = await svc.getBlockedUsers()

        XCTAssertTrue(list.isEmpty)
    }

    // Note: isBlocked() synchronous cache behavior is already covered by
    // UGCServiceTests (returnsTrueForCached / returnsFalseForUncached / caseSensitive),
    // so it is intentionally not duplicated here.
}
