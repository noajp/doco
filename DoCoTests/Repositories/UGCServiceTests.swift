//======================================================================
// MARK: - UGCServiceTests.swift
// Purpose: ReportService / BlockService の UGC モデレーション機能を検証
//          App Store Guideline 1.2 コンプライアンスの核
// Path: DoCoTests/Repositories/UGCServiceTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class UGCServiceTests: XCTestCase {

    // MARK: - ReportReason Enum

    func testReportReason_rawValuesAreStable() {
        // DB に格納されるraw valueが変わると過去のレポートが壊れる
        XCTAssertEqual(ReportReason.spam.rawValue, "spam")
        XCTAssertEqual(ReportReason.harassment.rawValue, "harassment")
        XCTAssertEqual(ReportReason.hateSpeech.rawValue, "hate_speech")
        XCTAssertEqual(ReportReason.nudity.rawValue, "nudity")
        XCTAssertEqual(ReportReason.violence.rawValue, "violence")
        XCTAssertEqual(ReportReason.selfHarm.rawValue, "self_harm")
        XCTAssertEqual(ReportReason.falseInformation.rawValue, "false_information")
        XCTAssertEqual(ReportReason.other.rawValue, "other")
    }

    func testReportReason_allCases_count() {
        // 通報カテゴリ数が変わるとUIの選択肢が変わるため明示的に固定
        XCTAssertEqual(ReportReason.allCases.count, 8)
    }

    func testReportReason_displayName_allHaveText() {
        for reason in ReportReason.allCases {
            XCTAssertFalse(reason.displayName.isEmpty,
                "ReportReason \(reason) has empty displayName")
        }
    }

    func testReportReason_displayName_specificValues() {
        // UI に表示される文言が安易に変更されないように
        XCTAssertEqual(ReportReason.spam.displayName, "Spam")
        XCTAssertEqual(ReportReason.harassment.displayName, "Harassment or Bullying")
        XCTAssertEqual(ReportReason.hateSpeech.displayName, "Hate Speech")
        XCTAssertEqual(ReportReason.nudity.displayName, "Nudity or Sexual Content")
        XCTAssertEqual(ReportReason.violence.displayName, "Violence or Threats")
        XCTAssertEqual(ReportReason.selfHarm.displayName, "Self-Harm")
        XCTAssertEqual(ReportReason.falseInformation.displayName, "False Information")
        XCTAssertEqual(ReportReason.other.displayName, "Other")
    }

    func testReportReason_idIsRawValue() {
        // Identifiable準拠の id プロパティ
        XCTAssertEqual(ReportReason.spam.id, ReportReason.spam.rawValue)
        for reason in ReportReason.allCases {
            XCTAssertEqual(reason.id, reason.rawValue)
        }
    }

    func testReportReason_hateSpeechDisplayUsesProperCapitalization() {
        // App Store審査でレビュアーが「分類が雑」と判断するのを防ぐため、表示は適切な英語表記
        XCTAssertTrue(ReportReason.hateSpeech.displayName.contains("Hate"))
        XCTAssertTrue(ReportReason.hateSpeech.displayName.contains("Speech"))
    }

    // MARK: - BlockedUserInfo Struct

    func testBlockedUserInfo_initStoresAllFields() {
        let blockedAt = Date()
        let info = BlockedUserInfo(
            id: "row-1",
            userId: "user-2",
            displayName: "Alice",
            avatarUrl: "https://example.com/a.png",
            blockedAt: blockedAt
        )
        XCTAssertEqual(info.id, "row-1")
        XCTAssertEqual(info.userId, "user-2")
        XCTAssertEqual(info.displayName, "Alice")
        XCTAssertEqual(info.avatarUrl, "https://example.com/a.png")
        XCTAssertEqual(info.blockedAt, blockedAt)
    }

    func testBlockedUserInfo_nilAvatarUrl_allowed() {
        let info = BlockedUserInfo(
            id: "x", userId: "y", displayName: "z",
            avatarUrl: nil, blockedAt: Date()
        )
        XCTAssertNil(info.avatarUrl)
    }

    func testBlockedUserInfo_identifiableUsesId() {
        // Identifiable 準拠の id は struct の id を返す (使えればOK)
        let info = BlockedUserInfo(
            id: "abc", userId: "x", displayName: "y",
            avatarUrl: nil, blockedAt: Date()
        )
        XCTAssertEqual(info.id, "abc")
    }

    // MARK: - BlockService Local Cache Logic (Sync)

    func testBlockService_initialCache_isEmpty() {
        // 注: シングルトンを使うため、他のテストで状態を変えている可能性がある
        // → 状態をクリアしてから初期状態を確認
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        XCTAssertTrue(service.blockedUserIds.isEmpty)
    }

    func testBlockService_isBlocked_returnsFalseForUncached() {
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        XCTAssertFalse(service.isBlocked(userId: "any-user"))
    }

    func testBlockService_isBlocked_returnsTrueForCached() {
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        service.blockedUserIds.insert("blocked-user-123")
        XCTAssertTrue(service.isBlocked(userId: "blocked-user-123"))
    }

    func testBlockService_isBlocked_caseSensitive() {
        // 大文字小文字はそのまま比較される（Setのcontainsは厳密一致）
        // 実装が大文字小文字を意識しない場合はテスト失敗で発見できる
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        service.blockedUserIds.insert("user-abc")
        XCTAssertTrue(service.isBlocked(userId: "user-abc"))
        XCTAssertFalse(service.isBlocked(userId: "USER-ABC"),
            "Set lookup should be exact match")
    }

    func testBlockService_cacheHoldsMultipleUsers() {
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        let users = ["a", "b", "c", "d", "e"]
        for u in users {
            service.blockedUserIds.insert(u)
        }
        XCTAssertEqual(service.blockedUserIds.count, users.count)
        for u in users {
            XCTAssertTrue(service.isBlocked(userId: u))
        }
    }

    func testBlockService_setDeduplicatesEntries() {
        let service = BlockService.shared
        service.blockedUserIds.removeAll()
        service.blockedUserIds.insert("duplicate")
        service.blockedUserIds.insert("duplicate")
        service.blockedUserIds.insert("duplicate")
        XCTAssertEqual(service.blockedUserIds.count, 1)
    }

    // MARK: - BlockService Network Failure Behavior

    func testBlockService_blockUserWithoutSession_returnsFalse() async {
        // 認証なし状態: 内部で session 取得が失敗するため、ブロックは失敗(false)を返す
        // → 例外を投げずに graceful にfalse を返すことが重要 (UI崩壊防止)
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = BlockService.shared
        let result = await service.blockUser(userId: UUID().uuidString)

        // ネットワークエラー or 認証エラーで失敗するはず
        // 重要なのは「クラッシュせず false を返す」こと
        XCTAssertFalse(result, "blockUser without session must return false, not crash")
    }

    func testBlockService_unblockUserWithoutSession_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = BlockService.shared
        let result = await service.unblockUser(userId: UUID().uuidString)
        XCTAssertFalse(result)
    }

    func testBlockService_getBlockedUsersWithoutSession_returnsEmpty() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = BlockService.shared
        let result = await service.getBlockedUsers()
        XCTAssertTrue(result.isEmpty,
            "getBlockedUsers without session must return [] gracefully")
    }

    func testBlockService_loadBlockedUsersWithoutSession_doesNotCrash() async {
        // loadBlockedUsers は戻り値なしだが、クラッシュしないことを確認
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = BlockService.shared
        await service.loadBlockedUsers()

        // ここに到達すればクラッシュしていない
        XCTAssertTrue(true)
    }

    // MARK: - ReportService Network Failure Behavior

    func testReportService_submitWithoutSession_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = ReportService.shared
        let result = await service.submitReport(
            targetType: "post",
            targetId: UUID().uuidString,
            reason: .spam,
            description: nil
        )
        XCTAssertFalse(result, "submitReport without session must return false, not crash")
    }

    func testReportService_hasReportedWithoutSession_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let service = ReportService.shared
        let result = await service.hasReported(
            targetType: "post",
            targetId: UUID().uuidString
        )
        XCTAssertFalse(result)
    }

    func testReportService_submitWithDescription_handlesOptional() async {
        // descriptionあり/なしどちらでも例外を投げずに完了することを確認
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil
        let service = ReportService.shared

        let withDesc = await service.submitReport(
            targetType: "user",
            targetId: UUID().uuidString,
            reason: .harassment,
            description: "stalking me"
        )
        let withoutDesc = await service.submitReport(
            targetType: "user",
            targetId: UUID().uuidString,
            reason: .harassment,
            description: nil
        )
        let emptyDesc = await service.submitReport(
            targetType: "user",
            targetId: UUID().uuidString,
            reason: .harassment,
            description: ""
        )

        // 全て認証なしで失敗するが、クラッシュしない
        XCTAssertFalse(withDesc)
        XCTAssertFalse(withoutDesc)
        XCTAssertFalse(emptyDesc)
    }

    func testReportService_allReasons_canBeSubmitted() async {
        // 全レポート理由が引数として受理される（型違反でクラッシュしない）
        AuthManager.shared.isAuthenticated = false
        let service = ReportService.shared

        for reason in ReportReason.allCases {
            let result = await service.submitReport(
                targetType: "post",
                targetId: UUID().uuidString,
                reason: reason,
                description: nil
            )
            // 認証なしで全て false だが、クラッシュなし
            XCTAssertFalse(result, "Reason \(reason) caused unexpected success")
        }
    }
}
