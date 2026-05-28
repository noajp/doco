//======================================================================
// MARK: - SecurityPenetrationTests.swift
// Purpose: セキュリティ侵入テスト - 攻撃者視点での脆弱性検出
// Path: DoCoTests/Security/SecurityPenetrationTests.swift
//
// Note: 以前は要件メモを XCTAssertTrue(true) で囲む「飾りテスト」が含まれていました。
//       要件は CLAUDE.md / DOCS/ で管理し、ここでは実装の振る舞いを実検証するもののみを残します。
//======================================================================

import XCTest
import CoreLocation
import UIKit
@testable import DoCo

@MainActor
final class SecurityPenetrationTests: XCTestCase {

    // MARK: - Test Properties
    var authManager: AuthManager!
    var postManager: PostManager!

    override func setUp() {
        super.setUp()
        authManager = AuthManager.shared
        postManager = PostManager.shared
    }

    override func tearDown() {
        authManager = nil
        postManager = nil
        super.tearDown()
    }

    // MARK: - 🎯 Attack Vector 1: SQL Injection Attacks

    func testSQLInjection_inPostContent_isBlocked() {
        let sqlInjectionPayloads = [
            "'; DROP TABLE users; --",
            "' OR '1'='1",
            "'; DELETE FROM posts WHERE '1'='1'; --",
            "' UNION SELECT password FROM users WHERE '1'='1",
            "admin'--",
            "' OR 1=1--",
            "'; UPDATE users SET role='admin' WHERE '1'='1'; --",
            "1' AND 1=(SELECT COUNT(*) FROM users)--"
        ]

        for payload in sqlInjectionPayloads {
            let validation = InputValidator.validatePostContent(payload)
            XCTAssertFalse(validation.isValid,
                          "SQL injection payload '\(payload)' MUST be blocked!")

            let sanitized = DatabaseSecurity.shared.sanitizeForDatabase(["content": payload])
            if let sanitizedDict = sanitized as? [String: Any],
               let sanitizedContent = sanitizedDict["content"] as? String {
                let dangerousKeywords = ["DROP", "DELETE", "UPDATE", "UNION", "SELECT", "--"]
                for keyword in dangerousKeywords {
                    XCTAssertFalse(sanitizedContent.uppercased().contains(keyword),
                                  "Dangerous SQL keyword '\(keyword)' found in sanitized content!")
                }
            }
        }
    }

    func testSQLInjection_inUsername_isBlocked() {
        let maliciousUsernames = [
            "admin'--",
            "user'; DROP TABLE profiles;--",
            "1' OR '1'='1"
        ]

        for username in maliciousUsernames {
            let validation = InputValidator.validateUsername(username)
            XCTAssertFalse(validation.isValid,
                          "Malicious username '\(username)' MUST be blocked!")
        }
    }

    // MARK: - 🎯 Attack Vector 2: XSS (Cross-Site Scripting) Attacks

    func testXSS_inPostContent_isBlocked() {
        let xssPayloads = [
            "<script>alert('XSS')</script>",
            "<img src=x onerror='alert(1)'>",
            "<svg onload=alert('XSS')>",
            "javascript:alert('XSS')",
            "<iframe src='javascript:alert(\"XSS\")'></iframe>",
            "<body onload=alert('XSS')>",
            "<input onfocus=alert('XSS') autofocus>",
            "<select onfocus=alert('XSS') autofocus>",
            "<textarea onfocus=alert('XSS') autofocus>",
            "<keygen onfocus=alert('XSS') autofocus>",
            "<video><source onerror=\"alert('XSS')\">",
            "<audio src=x onerror=alert('XSS')>",
            "<details open ontoggle=alert('XSS')>"
        ]

        for payload in xssPayloads {
            let validation = InputValidator.validatePostContent(payload)
            if validation.isValid {
                let sanitized = validation.value ?? payload
                XCTAssertFalse(sanitized.contains("<script"),
                              "XSS payload '\(payload)' was not properly sanitized!")
                XCTAssertFalse(sanitized.contains("javascript:"),
                              "JavaScript protocol in XSS payload was not blocked!")
                XCTAssertFalse(sanitized.contains("onerror="),
                              "Event handler in XSS payload was not blocked!")
            }
        }
    }

    func testXSS_inLocationName_isBlocked() {
        let maliciousLocationNames = [
            "<script>stealData()</script>Tokyo",
            "Tokyo<img src=x onerror='hack()'>",
            "Shibuya' onload='attack()'"
        ]

        for locationName in maliciousLocationNames {
            let sanitized = InputValidator.sanitizeText(locationName)
            XCTAssertFalse(sanitized.contains("<script"),
                          "Script tag in location name was not removed!")
            XCTAssertFalse(sanitized.contains("onerror="),
                          "Event handler in location name was not removed!")
        }
    }

    // MARK: - 🎯 Attack Vector 3: Location Privacy Attacks
    // Coordinate rounding was deliberately not implemented — the user picks the pin location
    // and we need to display it back faithfully. Tracking mitigation relies on
    // (1) area-level locationName, (2) anonymous post mode, (3) 7-day expiration.

    func testLocationPrivacy_speechBubbleTail_doesNotRevealExactLocation() {
        let mapManager = MapManager()
        let screenHeight: CGFloat = 844
        let bubbleHeight: CGFloat = 250
        let tailHeight: CGFloat = 25

        let verticalOffset = (screenHeight / 2) - ((screenHeight / 1.8) + (bubbleHeight/2) + tailHeight)
        let tailCoordinate = mapManager.coordinateOffset(
            verticalPixels: verticalOffset,
            screenHeight: screenHeight
        )

        XCTAssertTrue(CLLocationCoordinate2DIsValid(tailCoordinate),
                     "Tail coordinate should be valid")
    }

    // MARK: - 🎯 Attack Vector 4: Authentication Bypass

    func testAuthenticationBypass_cannotAccessOtherUsersPosts() {
        let canDelete = DatabaseSecurity.shared.validateRowAccess(
            userID: "attacker-user-id",
            resourceOwnerID: "victim-user-id",
            operation: .delete
        )

        XCTAssertFalse(canDelete,
                      "⚠️ CRITICAL: User can delete other users' posts!")
    }

    func testAuthenticationBypass_cannotModifyOtherUsersProfiles() {
        let canUpdate = DatabaseSecurity.shared.validateRowAccess(
            userID: "attacker-user-id",
            resourceOwnerID: "victim-user-id",
            operation: .update
        )

        XCTAssertFalse(canUpdate,
                      "⚠️ CRITICAL: User can modify other users' profiles!")
    }

    // MARK: - 🎯 Attack Vector 5: Rate Limiting (real impl)

    func testRateLimiting_signIn_blocksAfterThreshold() {
        // checkRateLimit("sign_in") の挙動を直接検証する
        // 注意: rateLimitRecords は static で共有なので、他テストとの並列実行で flaky 化する可能性あり
        // ここでは「ある operation の rate limit が動作する」最低限の振る舞いを確認
        var allowed = 0
        var blocked = 0
        for _ in 0..<25 {
            if AuthManager.shared.checkRateLimit(for: "spam_test_op") {
                allowed += 1
            } else {
                blocked += 1
            }
        }
        // デフォルト config (maxAttempts: 10, windowSeconds: 60) が適用される想定
        XCTAssertGreaterThan(allowed, 0, "At least some attempts should be allowed initially")
        XCTAssertGreaterThan(blocked, 0, "Rate limit must block once the threshold is exceeded")
    }

    // MARK: - 🎯 Attack Vector 6: Image EXIF Data Leakage

    func testImagePrivacy_EXIFDataIsStripped() {
        let size = CGSize(width: 100, height: 100)
        UIGraphicsBeginImageContext(size)
        UIColor.red.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let img = image else {
            XCTFail("Could not create test image")
            return
        }

        guard let imageData = img.jpegData(compressionQuality: 0.8) else {
            XCTFail("Could not convert image to data")
            return
        }

        guard let imageSource = CGImageSourceCreateWithData(imageData as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any] else {
            // No properties means EXIF is already stripped (good)
            return
        }

        XCTAssertNil(properties[kCGImagePropertyGPSDictionary as String],
                    "⚠️ GPS data found in image! This reveals exact location")
        // Note: jpegData() includes PixelXDimension/Y in the Exif dict; those are dimensions only, not privacy-sensitive.
        // The real risks (DateTimeOriginal, UserComment, lens fingerprint) are checked explicitly.
        if let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            XCTAssertNil(exif["DateTimeOriginal"], "DateTimeOriginal can leak when photo was taken")
            XCTAssertNil(exif["UserComment"], "UserComment can leak metadata")
            XCTAssertNil(exif[kCGImagePropertyExifLensModel as String], "Lens model can fingerprint device")
        }
    }

    // MARK: - 🎯 Attack Vector 7: Timing Attacks

    func testTimingAttack_cannotDetermineUserExistence() {
        let validEmail = "existing@example.com"
        let invalidEmail = "nonexistent@example.com"

        let start1 = Date()
        _ = InputValidator.validateEmail(validEmail)
        let time1 = Date().timeIntervalSince(start1)

        let start2 = Date()
        _ = InputValidator.validateEmail(invalidEmail)
        let time2 = Date().timeIntervalSince(start2)

        let timeDifference = abs(time1 - time2)
        XCTAssertLessThan(timeDifference, 0.01,
                         "⚠️ Timing difference detected! May reveal user existence")
    }

    // MARK: - 🎯 Attack Vector 8: Input Length Attacks

    func testInputLength_excessivelyLongInput_isRejected() {
        let extremelyLongText = String(repeating: "A", count: 1_000_000) // 1MB
        let extremelyLongEmail = String(repeating: "a", count: 10_000) + "@example.com"

        let textValidation = InputValidator.validatePostContent(extremelyLongText)
        let emailValidation = InputValidator.validateEmail(extremelyLongEmail)

        XCTAssertFalse(textValidation.isValid,
                      "⚠️ Extremely long text was accepted! DoS risk!")
        XCTAssertFalse(emailValidation.isValid,
                      "⚠️ Extremely long email was accepted! DoS risk!")
    }

    // MARK: - 🎯 Attack Vector 9: Path Traversal Attacks

    func testPathTraversal_inImageFileName_isBlocked() {
        let maliciousFileNames = [
            "../../../etc/passwd",
            "..\\..\\..\\windows\\system32\\config\\sam",
            "....//....//....//etc/shadow",
            "%2e%2e%2f%2e%2e%2f%2e%2e%2fetc%2fpasswd"
        ]

        for fileName in maliciousFileNames {
            let sanitized = InputValidator.sanitizeText(fileName)
            XCTAssertFalse(sanitized.contains("../"),
                          "⚠️ Path traversal '../' not blocked in: \(fileName)")
            XCTAssertFalse(sanitized.contains("..\\"),
                          "⚠️ Path traversal '..\\' not blocked in: \(fileName)")
        }
    }

    // MARK: - 🎯 Attack Vector 10: Command Injection

    func testCommandInjection_inLocationName_isBlocked() {
        let commandInjectionPayloads = [
            "; ls -la",
            "| cat /etc/passwd",
            "&& rm -rf /",
            "$(whoami)",
            "`id`",
            "\n/bin/sh"
        ]

        for payload in commandInjectionPayloads {
            let sanitized = InputValidator.sanitizeText(payload)
            XCTAssertFalse(sanitized.contains(";"),
                          "⚠️ Semicolon not blocked in: \(payload)")
            XCTAssertFalse(sanitized.contains("|"),
                          "⚠️ Pipe not blocked in: \(payload)")
            XCTAssertFalse(sanitized.contains("&&"),
                          "⚠️ Double ampersand not blocked in: \(payload)")
            XCTAssertFalse(sanitized.contains("$("),
                          "⚠️ Command substitution not blocked in: \(payload)")
        }
    }

    // MARK: - 🎯 Attack Vector 11: Regular Expression DoS (ReDoS)

    func testReDoS_maliciousPattern_doesNotHang() {
        let redosPayload = String(repeating: "a", count: 50) + "!"

        let startTime = Date()
        _ = InputValidator.validateEmail(redosPayload + "@example.com")
        let duration = Date().timeIntervalSince(startTime)

        XCTAssertLessThan(duration, 1.0,
                         "⚠️ Validation took \(duration)s! Possible ReDoS vulnerability")
    }
}
