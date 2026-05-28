//======================================================================
// MARK: - DeleteAccountTests.swift
// Purpose: AuthManager.deleteAccount の入力ガード + AuthError 検証
//          App Store Guideline 5.1.1(v) コンプライアンス
// Path: DoCoTests/Auth/DeleteAccountTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class DeleteAccountTests: XCTestCase {

    // MARK: - Authentication Guard

    func testDeleteAccount_noCurrentUser_throwsUserNotAuthenticated() async {
        // Given: currentUser が nil
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        // When: 削除を試みる
        do {
            try await AuthManager.shared.deleteAccount()
            XCTFail("Expected userNotAuthenticated error but none thrown")
        } catch let error as AuthError {
            // Then: userNotAuthenticated エラー
            switch error {
            case .userNotAuthenticated:
                break // 期待通り
            default:
                XCTFail("Expected userNotAuthenticated but got: \(error)")
            }
        } catch {
            XCTFail("Expected AuthError but got: \(error)")
        }
    }

    // MARK: - UUID Validation Guard

    func testDeleteAccount_invalidUUIDFormat_throwsUnknown() async {
        // Given: currentUser.id が UUID 形式でない
        AuthManager.shared.isAuthenticated = true
        AuthManager.shared.currentUser = AppUser(
            id: "not-a-uuid",
            email: nil,
            createdAt: nil,
            homeCountry: nil
        )

        // When: 削除を試みる
        do {
            try await AuthManager.shared.deleteAccount()
            XCTFail("Expected unknown error but none thrown")
        } catch let error as AuthError {
            // Then: unknown エラー (UUID形式違反)
            switch error {
            case .unknown(let message):
                XCTAssertTrue(
                    message.contains("無効") || message.contains("Invalid"),
                    "Error message should indicate invalid format, got: \(message)"
                )
            default:
                XCTFail("Expected .unknown but got: \(error)")
            }
        } catch {
            XCTFail("Expected AuthError but got: \(error)")
        }
    }

    func testDeleteAccount_emptyStringID_throwsUnknown() async {
        AuthManager.shared.isAuthenticated = true
        AuthManager.shared.currentUser = AppUser(
            id: "",
            email: nil, createdAt: nil, homeCountry: nil
        )

        do {
            try await AuthManager.shared.deleteAccount()
            XCTFail("Expected error for empty ID")
        } catch let error as AuthError {
            // 空文字も UUID 化できないので unknown が投げられるはず
            switch error {
            case .unknown, .userNotAuthenticated:
                break // どちらも適切な失敗
            default:
                XCTFail("Expected .unknown or .userNotAuthenticated, got: \(error)")
            }
        } catch {
            XCTFail("Expected AuthError, got: \(error)")
        }
    }

    func testDeleteAccount_uuidVariants() async {
        // UUID形式の様々なバリアントが受理されるか
        // (大文字/小文字、ハイフン位置)
        let validUUIDs = [
            UUID().uuidString,                            // 大文字
            UUID().uuidString.lowercased(),               // 小文字
        ]

        for uuid in validUUIDs {
            AuthManager.shared.isAuthenticated = true
            AuthManager.shared.currentUser = AppUser(
                id: uuid,
                email: nil, createdAt: nil, homeCountry: nil
            )

            // 有効UUIDなのでUUID guard を通過 → 次のSupabase呼び出しで失敗するはず
            // 重要なのは「unknown(無効なユーザーID)」を投げないこと
            do {
                try await AuthManager.shared.deleteAccount()
                // 何らかの形で完了したらOK（モック環境では起こり得ないが）
            } catch let error as AuthError {
                switch error {
                case .unknown(let msg):
                    XCTAssertFalse(
                        msg.contains("無効なユーザーID"),
                        "Valid UUID '\(uuid)' incorrectly flagged as invalid"
                    )
                default:
                    break // 他のエラーはネットワークエラー等で許容
                }
            } catch {
                // 非AuthErrorは Supabase 由来等で許容
            }
        }
    }

    // MARK: - AuthError Coverage

    func testAuthError_userNotAuthenticated_description() {
        let error = AuthError.userNotAuthenticated
        XCTAssertEqual(error.errorDescription, "ユーザーが認証されていません")
    }

    func testAuthError_invalidInput_description() {
        let error = AuthError.invalidInput("bad email")
        XCTAssertEqual(error.errorDescription, "bad email")
    }

    func testAuthError_rateLimitExceeded_description() {
        let error = AuthError.rateLimitExceeded(300) // 5分
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("5"))
    }

    func testAuthError_accountLocked_description() {
        let error = AuthError.accountLocked
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("ロック"))
    }

    func testAuthError_weakPassword_description() {
        let error = AuthError.weakPassword(["too short", "no number"])
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("too short"))
        XCTAssertTrue(error.errorDescription!.contains("no number"))
    }

    func testAuthError_unknown_description() {
        let error = AuthError.unknown("server down")
        XCTAssertNotNil(error.errorDescription)
        XCTAssertTrue(error.errorDescription!.contains("server down"))
    }

    func testAuthError_localizedDescription_neverEmpty() {
        // 全ての error case でユーザーに見える説明が空文字でないこと
        let errors: [AuthError] = [
            .invalidInput("x"),
            .rateLimitExceeded(60),
            .accountLocked,
            .weakPassword(["err"]),
            .unknown("e"),
            .userNotAuthenticated
        ]
        for error in errors {
            XCTAssertFalse(
                (error.errorDescription ?? "").isEmpty,
                "Error \(error) has empty description"
            )
        }
    }

    // MARK: - AppUser Codable

    func testAppUser_codable_roundTrip() throws {
        let original = AppUser(
            id: UUID().uuidString,
            email: "user@example.com",
            createdAt: "2025-01-01T00:00:00Z",
            homeCountry: "JP"
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppUser.self, from: data)

        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.email, original.email)
        XCTAssertEqual(decoded.createdAt, original.createdAt)
        XCTAssertEqual(decoded.homeCountry, original.homeCountry)
    }

    func testAppUser_codable_snakeCaseMapping() throws {
        // CodingKeys が snake_case にマップされていることを確認
        let json = """
        {
            "id": "abc",
            "email": "test@example.com",
            "created_at": "2025-01-01",
            "home_country": "US"
        }
        """.data(using: .utf8)!

        let user = try JSONDecoder().decode(AppUser.self, from: json)
        XCTAssertEqual(user.id, "abc")
        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.createdAt, "2025-01-01")
        XCTAssertEqual(user.homeCountry, "US")
    }

    func testAppUser_codable_optionalFields() throws {
        // email, createdAt, homeCountry は optional → 欠落していても decode できる
        let json = """
        {"id": "abc"}
        """.data(using: .utf8)!

        let user = try JSONDecoder().decode(AppUser.self, from: json)
        XCTAssertEqual(user.id, "abc")
        XCTAssertNil(user.email)
        XCTAssertNil(user.createdAt)
        XCTAssertNil(user.homeCountry)
    }

    func testAppUser_equatable_same() {
        let a = AppUser(id: "1", email: "a@b.com", createdAt: "t", homeCountry: "JP")
        let b = AppUser(id: "1", email: "a@b.com", createdAt: "t", homeCountry: "JP")
        XCTAssertEqual(a, b)
    }

    func testAppUser_equatable_different() {
        let a = AppUser(id: "1", email: nil, createdAt: nil, homeCountry: nil)
        let b = AppUser(id: "2", email: nil, createdAt: nil, homeCountry: nil)
        XCTAssertNotEqual(a, b)
    }

    // MARK: - SignOut Idempotency

    func testSignOut_whenAlreadySignedOut_doesNotCrash() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        await AuthManager.shared.signOut()

        // クラッシュせずに到達
        XCTAssertFalse(AuthManager.shared.isAuthenticated)
        XCTAssertNil(AuthManager.shared.currentUser)
    }

    func testSignOut_resetsState() async {
        // 認証済み状態を作って sign out
        AuthManager.shared.isAuthenticated = true
        AuthManager.shared.currentUser = AppUser(
            id: UUID().uuidString,
            email: "test@x.com",
            createdAt: nil, homeCountry: nil
        )

        await AuthManager.shared.signOut()

        XCTAssertFalse(AuthManager.shared.isAuthenticated)
        XCTAssertNil(AuthManager.shared.currentUser)
    }
}
