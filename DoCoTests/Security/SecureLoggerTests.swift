//======================================================================
// MARK: - SecureLoggerTests.swift
// Purpose: SecureLogger の機密情報マスキングが「実際に」効くことを検証する。
//          CLAUDE.md の非交渉ルール（ログにトークン/パスワードを出力しない）の中核。
//          ※ 既存 DataLeakagePreventionTests は no-throw 確認のみで、マスク結果を
//            一切検証していなかった（飾りテスト）。本ファイルでその穴を埋める。
// Path: DoCoTests/Security/SecureLoggerTests.swift
//======================================================================

import XCTest
@testable import DoCo

final class SecureLoggerTests: XCTestCase {

    private let logger = SecureLogger.shared

    // MARK: - sanitizePublic / sanitizeLogMessage（中核マスキング）

    func testSanitize_jwtToken_isMasked() {
        // 3 セグメントの base64url（"token=" を付けないことで JWT パターンの結果を直接確認）
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"
            + ".eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkRvQ28ifQ"
            + ".SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        let out = logger.sanitizePublic("Bearer \(jwt)")
        XCTAssertFalse(out.contains(jwt), "生の JWT が残ってはいけない: \(out)")
        XCTAssertTrue(out.contains("JWT_TOKEN_***"), "JWT はマスクされるべき: \(out)")
    }

    func testSanitize_apiKey_isMasked() {
        // Google API キー形式: "AIza" + 35 文字
        let key = "AIza" + String(repeating: "a", count: 35)
        let out = logger.sanitizePublic("loaded \(key) ok")
        XCTAssertFalse(out.contains(key), "生の API キーが残ってはいけない: \(out)")
        XCTAssertTrue(out.contains("API_KEY_***"), out)
    }

    func testSanitize_email_isPartiallyMasked() {
        // 実装は local 部の直後に "***@" を挿入する
        // （"john.doe@example.com" → "john.doe***@example.com"）
        let out = logger.sanitizePublic("contact john.doe@example.com now")
        XCTAssertFalse(out.contains("john.doe@example.com"), "元のメール全体が残ってはいけない: \(out)")
        XCTAssertTrue(out.contains("***@"), "@ の直前に *** が挿入される: \(out)")
    }

    func testSanitize_uuid_isPartiallyMasked() {
        let uuid = "550E8400-E29B-41D4-A716-446655440000"
        let out = logger.sanitizePublic("id=\(uuid)")
        XCTAssertFalse(out.contains(uuid), "完全な UUID が残ってはいけない: \(out)")
        XCTAssertTrue(out.contains("550E8400") && out.contains("446655440000"),
                      "先頭8桁/末尾12桁は残しつつ中間をマスク: \(out)")
        XCTAssertTrue(out.contains("***"), out)
    }

    func testSanitize_passwordField_isMasked() {
        let out = logger.sanitizePublic("password: hunter2secret")
        XCTAssertFalse(out.contains("hunter2secret"), out)
        XCTAssertTrue(out.contains("password: ***"), out)
    }

    func testSanitize_tokenField_isMasked() {
        let out = logger.sanitizePublic("token=abc123def456ghi")
        XCTAssertFalse(out.contains("abc123def456ghi"), out)
        XCTAssertTrue(out.contains("token: ***"), out)
    }

    func testSanitize_creditCard_isMasked() {
        let out = logger.sanitizePublic("card 4111 1111 1111 1111 used")
        XCTAssertFalse(out.contains("4111 1111 1111 1111"), out)
        XCTAssertTrue(out.contains("CARD_***"), out)
    }

    func testSanitize_cleanMessage_isUnchanged() {
        let msg = "User opened the map and created a post"
        XCTAssertEqual(logger.sanitizePublic(msg), msg, "無害なメッセージは変更しない")
    }

    func testSanitize_multipleSecretsInOneLine_allMasked() {
        let uuid = "550E8400-E29B-41D4-A716-446655440000"
        let out = logger.sanitizePublic("user a@b.com id=\(uuid) password: topsecret done")
        XCTAssertFalse(out.contains("a@b.com"), out)
        XCTAssertFalse(out.contains(uuid), out)
        XCTAssertFalse(out.contains("topsecret"), out)
    }

    // MARK: - isSensitiveKey

    func testIsSensitiveKey_trueForSensitive() {
        for key in ["password", "token", "api_key", "client_secret", "authorization",
                    "credential", "email", "user_id", "pin", "ssn"] {
            XCTAssertTrue(logger.isSensitiveKey(key), "\(key) は機密キーとして扱うべき")
        }
    }

    func testIsSensitiveKey_falseForBenign() {
        for key in ["username", "count", "status", "city"] {
            XCTAssertFalse(logger.isSensitiveKey(key), "\(key) は機密キーではない")
        }
    }

    // MARK: - maskSensitiveValue

    func testMaskSensitiveValue_longValue_keepsEnds() {
        // count > 4: prefix(2) + "***" + suffix(2)
        XCTAssertEqual(logger.maskSensitiveValue("abcdef"), "ab***ef")
    }

    func testMaskSensitiveValue_shortValue_fullyMasked() {
        // count <= 4: "***"
        XCTAssertEqual(logger.maskSensitiveValue("abcd"), "***")
        XCTAssertEqual(logger.maskSensitiveValue("x"), "***")
    }

    // MARK: - maskUserID

    func testMaskUserID_longID_keepsEnds() {
        // count > 8: prefix(4) + "***" + suffix(4)
        XCTAssertEqual(logger.maskUserID("550e8400-e29b-41d4-a716-446655440000"), "550e***0000")
    }

    func testMaskUserID_shortID_fullyMasked() {
        // count <= 8: "***"
        XCTAssertEqual(logger.maskUserID("1234567"), "***")
        XCTAssertEqual(logger.maskUserID("12345678"), "***")
    }
}
