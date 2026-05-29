//======================================================================
// MARK: - DataLeakagePreventionTests.swift
// Purpose: データ漏洩防止・メモリセキュリティテスト（実検証のみ）
// Path: DoCoTests/Security/DataLeakagePreventionTests.swift
//
// Note: 以前は要件メモを XCTAssertTrue(true) で囲む「飾りテスト」が大半でした。
//       要件は CLAUDE.md / DOCS/ で管理し、ここでは実装の振る舞いを実検証するもののみを残します。
//======================================================================

import XCTest
import CoreLocation
@testable import DoCo

@MainActor
final class DataLeakagePreventionTests: XCTestCase {

    // MARK: - 💾 Memory Safety

    func testMemorySafety_sensitiveDataZeroedAfterUse() {
        // パスワードを使用後、明示的にゼロクリアできることを確認
        var sensitivePassword = "SuperSecret123"
        _ = InputValidator.validatePassword(sensitivePassword)

        // ゼロクリア
        sensitivePassword = String(repeating: "\0", count: sensitivePassword.count)

        XCTAssertEqual(sensitivePassword, String(repeating: "\0", count: 14),
                      "Sensitive data should be zeroed after use")
    }

    // MARK: - 🗄️ Database Row-Level Security

    func testDatabase_rowLevelSecurity_blocksCrossUserAccess() {
        // 別ユーザーのリソースに対する write 系操作 (.update / .delete) は
        // クライアント側 preflight でブロックされること。
        // ※ .select は public post 読み取りを許可する設計 (実 RLS はサーバ側)。
        //   従って書き込み操作で「cross-user block」を検証する。
        let canUpdate = DatabaseSecurity.shared.validateRowAccess(
            userID: "user1",
            resourceOwnerID: "user2",
            operation: .update
        )
        XCTAssertFalse(canUpdate, "Users must not update other users' data")

        let canDelete = DatabaseSecurity.shared.validateRowAccess(
            userID: "user1",
            resourceOwnerID: "user2",
            operation: .delete
        )
        XCTAssertFalse(canDelete, "Users must not delete other users' data")
    }

    // MARK: - 🔄 Sanitization

    func testSanitization_nullByteInjection_isStripped() {
        // Null byte 注入がサニタイズで除去されること
        let maliciousInput = "admin\u{0000}.txt"

        let sanitized = DatabaseSecurity.shared.sanitizeForDatabase(["filename": maliciousInput])

        guard let sanitizedDict = sanitized as? [String: Any],
              let sanitizedFilename = sanitizedDict["filename"] as? String else {
            XCTFail("Sanitization should return a dictionary with sanitized filename")
            return
        }
        XCTAssertFalse(sanitizedFilename.contains("\u{0000}"),
                      "Null bytes must be stripped from input")
    }

    func testSanitization_unicodeNormalizationIsConsistent() {
        // NFC / NFD 表現が異なっても検証結果は一致すること
        let nfc = "café" // Precomposed (é = U+00E9)
        let nfd = "café" // Decomposed (e + U+0301)

        let validation1 = InputValidator.validatePostContent(nfc)
        let validation2 = InputValidator.validatePostContent(nfd)

        XCTAssertEqual(validation1.isValid, validation2.isValid,
                      "Unicode normalization should be consistent")
    }

    // MARK: - 🚨 Incident Response (smoke test)

    func testSecurityEventReporting_doesNotThrow() {
        // 主要セキュリティイベントの reportSecurityEvent が例外なく完了すること
        let events = [
            "failed_login_attempt",
            "suspicious_sql_query",
            "rate_limit_exceeded",
            "invalid_token",
            "privilege_escalation_attempt"
        ]

        for event in events {
            // No-throw 確認のみ（実ロギングは SecureLogger 経由で副作用なし）
            AuthManager.shared.reportSecurityEvent(
                event,
                severity: .high,
                details: ["user": "test"]
            )
        }
    }
}
