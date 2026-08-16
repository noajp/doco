//======================================================================
// MARK: - NotificationTypeTests.swift
// Purpose: 通知種別のデコードと表示文言/アイコンの対応を検証
// Path: DoCoTests/Unit/NotificationTypeTests.swift
//======================================================================

import XCTest
@testable import DoCo

final class NotificationTypeTests: XCTestCase {

    /// DBのtype列に入り得る値(トリガーが書き込む文字列と一致していること)
    private let serverTypes = [
        "follow",
        "follow_request",
        "follow_accepted",
        "like",
        "comment",
        "new_post"
    ]

    // MARK: - 正常系: サーバー側の全種別がデコードできる

    func testEveryServerType_decodesToACase() {
        // ここが漏れるとSupabaseServiceのフォールバックで.follow扱いになり、
        // 例えば新規投稿の通知が「フォローされました」と誤表示される
        for raw in serverTypes {
            XCTAssertNotNil(
                NotificationType(rawValue: raw),
                "\(raw) がNotificationTypeに定義されていない"
            )
        }
    }

    func testNewPostType_isDistinctFromFollow() {
        // 回帰防止: new_postがenumに無かった頃は.followへフォールバックしていた
        let type = NotificationType(rawValue: "new_post")
        XCTAssertEqual(type, .new_post)
        XCTAssertNotEqual(type, .follow)
    }

    // MARK: - 正常系: 種別ごとに文言とアイコンが異なる

    func testMessages_areDistinctPerType() {
        let messages = serverTypes.compactMap { raw -> String? in
            guard let type = NotificationType(rawValue: raw) else { return nil }
            return makeNotification(type: type).message
        }

        XCTAssertEqual(messages.count, serverTypes.count)
        // 全種別で異なる文言が出ること(コピペ漏れの検出)
        XCTAssertEqual(Set(messages).count, serverTypes.count)
    }

    func testMessages_containActorName() {
        for raw in serverTypes {
            guard let type = NotificationType(rawValue: raw) else { continue }
            let message = makeNotification(type: type).message
            XCTAssertTrue(message.contains("Satoko"), "\(raw) の文言に相手の名前が入っていない")
        }
    }

    func testIconNames_areNonEmptyForEveryType() {
        for raw in serverTypes {
            guard let type = NotificationType(rawValue: raw) else { continue }
            XCTAssertFalse(makeNotification(type: type).iconName.isEmpty)
        }
    }

    // MARK: - 異常系

    func testUnknownRawValue_returnsNil() {
        XCTAssertNil(NotificationType(rawValue: "mention"))
        XCTAssertNil(NotificationType(rawValue: ""))
    }

    // MARK: - Helper

    private func makeNotification(type: NotificationType) -> AppNotification {
        AppNotification(
            id: UUID().uuidString,
            type: type,
            actorName: "Satoko",
            actorId: UUID().uuidString,
            actorAvatarUrl: nil,
            postId: nil,
            createdAt: Date(),
            isRead: false
        )
    }
}
