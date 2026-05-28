//======================================================================
// MARK: - InputValidatorExtendedTests.swift
// Purpose: 既存InputValidatorTests を補完する境界・攻撃ベクトル網羅テスト
// Path: DoCoTests/Unit/InputValidatorExtendedTests.swift
//======================================================================

import XCTest
@testable import DoCo

final class InputValidatorExtendedTests: XCTestCase {

    // MARK: - escapeHTML

    func testEscapeHTML_replacesAllSpecialCharacters() {
        let raw = "<script>alert('xss & evil')</script>/path"
        let escaped = InputValidator.escapeHTML(raw)
        XCTAssertFalse(escaped.contains("<"), "< must be escaped")
        XCTAssertFalse(escaped.contains(">"), "> must be escaped")
        // 検出のため正規化された "&" の存在を確認: 元の "&" は "&amp;" に
        XCTAssertTrue(escaped.contains("&amp;"))
        XCTAssertTrue(escaped.contains("&lt;"))
        XCTAssertTrue(escaped.contains("&gt;"))
        XCTAssertTrue(escaped.contains("&#x27;"), "Single quote must be escaped")
        XCTAssertTrue(escaped.contains("&#x2F;"), "Slash must be escaped")
    }

    func testEscapeHTML_emptyString_returnsEmpty() {
        XCTAssertEqual(InputValidator.escapeHTML(""), "")
    }

    func testEscapeHTML_safeText_unchanged() {
        let text = "Hello world 123 こんにちは"
        XCTAssertEqual(InputValidator.escapeHTML(text), text)
    }

    func testEscapeHTML_ampersandFirst_avoidsDoubleEscape() {
        // & を最初に変換することで、後続の < 変換時に &lt; が &amp;lt; にならないこと
        let result = InputValidator.escapeHTML("&<")
        XCTAssertEqual(result, "&amp;&lt;")
    }

    // MARK: - sanitizeText - Length Limit

    func testSanitizeText_truncatesToMaxLength() {
        let input = String(repeating: "a", count: 2000)
        let sanitized = InputValidator.sanitizeText(input, maxLength: 100)
        XCTAssertLessThanOrEqual(sanitized.count, 100)
    }

    func testSanitizeText_defaultMaxLength_is1000() {
        let input = String(repeating: "x", count: 1500)
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertLessThanOrEqual(sanitized.count, 1000)
    }

    func testSanitizeText_shortTextNotTruncated() {
        let input = "hello"
        XCTAssertEqual(InputValidator.sanitizeText(input), "hello")
    }

    // MARK: - sanitizeText - Path Traversal

    func testSanitizeText_removesBasicPathTraversal() {
        let input = "../../etc/passwd"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains("../"))
    }

    func testSanitizeText_removesWindowsPathTraversal() {
        let input = "..\\..\\windows\\system32"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains("..\\"))
    }

    func testSanitizeText_removesURLEncodedPathTraversal() {
        let input = "%2e%2e%2fetc%2fpasswd"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.lowercased().contains("%2e%2e%2f"))
    }

    func testSanitizeText_removesNestedPathTraversal() {
        // 入れ子パターン: 単純除去だと中間に新しい "../" ができることがある
        // (e.g. "....//" → "../") → ループで反復除去されるはず
        let input = "....//....//....//etc/passwd"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains("../"), "Nested traversal not fully removed: \(sanitized)")
    }

    // MARK: - sanitizeText - Command Injection

    func testSanitizeText_removesShellMetacharacters() {
        let input = "; ls -la"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains(";"))
    }

    func testSanitizeText_removesBacktickSubshell() {
        let input = "name=`whoami`"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains("`"))
    }

    func testSanitizeText_removesDollarSubshell() {
        let input = "name=$(whoami)"
        let sanitized = InputValidator.sanitizeText(input)
        XCTAssertFalse(sanitized.contains("$("))
        XCTAssertFalse(sanitized.contains("$"))
    }

    func testSanitizeText_removesPipeAndAndOr() {
        let sanitized = InputValidator.sanitizeText("a | b && c || d")
        XCTAssertFalse(sanitized.contains("|"))
        XCTAssertFalse(sanitized.contains("&&"))
        XCTAssertFalse(sanitized.contains("||"))
    }

    // MARK: - sanitizeText - SQL escape

    func testSanitizeText_escapesSingleQuotes() {
        let result = InputValidator.sanitizeText("Bob's burger")
        XCTAssertTrue(result.contains("Bob''s burger"))
    }

    func testSanitizeText_escapesBackslash() {
        let result = InputValidator.sanitizeText("path\\to\\file")
        XCTAssertTrue(result.contains("\\\\"))
    }

    func testSanitizeText_escapesDoubleQuote() {
        let result = InputValidator.sanitizeText("say \"hi\"")
        XCTAssertTrue(result.contains("\\\""))
    }

    // MARK: - sanitizeText - Dangerous tags

    func testSanitizeText_removesScriptTags() {
        let result = InputValidator.sanitizeText("<script>alert(1)</script>safe")
        XCTAssertFalse(result.lowercased().contains("<script"))
        XCTAssertFalse(result.lowercased().contains("</script>"))
    }

    func testSanitizeText_removesIframeTags() {
        let result = InputValidator.sanitizeText("<iframe src='x'></iframe>safe")
        XCTAssertFalse(result.lowercased().contains("<iframe"))
    }

    func testSanitizeText_removesEventHandlers() {
        // onclick, onerror, onload etc.
        let result = InputValidator.sanitizeText("<img onerror=alert(1)>")
        XCTAssertFalse(result.lowercased().contains("onerror"))
    }

    func testSanitizeText_removesJavascriptScheme() {
        let result = InputValidator.sanitizeText("javascript:alert(1)")
        XCTAssertFalse(result.lowercased().contains("javascript:"))
    }

    func testSanitizeText_emptyInput_returnsEmpty() {
        XCTAssertEqual(InputValidator.sanitizeText(""), "")
    }

    func testSanitizeText_whitespaceOnly_returnsEmpty() {
        XCTAssertEqual(InputValidator.sanitizeText("   \n\t  "), "")
    }

    // MARK: - validateEmail - Edge Cases

    func testValidateEmail_emptyString_invalid() {
        XCTAssertFalse(InputValidator.validateEmail("").isValid)
    }

    func testValidateEmail_missingTLD_invalid() {
        XCTAssertFalse(InputValidator.validateEmail("user@domain").isValid)
    }

    func testValidateEmail_multipleAtSigns_invalid() {
        XCTAssertFalse(InputValidator.validateEmail("user@@domain.com").isValid)
        XCTAssertFalse(InputValidator.validateEmail("user@host@domain.com").isValid)
    }

    func testValidateEmail_singleCharacterTLD_invalid() {
        // 正規表現は TLD が 2文字以上必要
        XCTAssertFalse(InputValidator.validateEmail("user@domain.a").isValid)
    }

    func testValidateEmail_japaneseLocalPart_invalid() {
        // 現状の実装ではASCIIのみ許可
        XCTAssertFalse(InputValidator.validateEmail("ユーザー@example.com").isValid)
    }

    func testValidateEmail_dangerousProtocol_invalid() {
        XCTAssertFalse(InputValidator.validateEmail("user@javascript:alert(1)").isValid)
        XCTAssertFalse(InputValidator.validateEmail("user@data:text/html,foo").isValid)
    }

    func testValidateEmail_validVariants() {
        XCTAssertTrue(InputValidator.validateEmail("simple@example.com").isValid)
        XCTAssertTrue(InputValidator.validateEmail("a.b.c@example.co.jp").isValid)
        XCTAssertTrue(InputValidator.validateEmail("user+filter@example.com").isValid)
        XCTAssertTrue(InputValidator.validateEmail("user_name@example.com").isValid)
        XCTAssertTrue(InputValidator.validateEmail("user-tag@example.com").isValid)
    }

    func testValidateEmail_returnsValueOnSuccess() {
        let result = InputValidator.validateEmail("foo@bar.com")
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.value, "foo@bar.com")
    }

    // MARK: - validateUsername - Boundary

    func testValidateUsername_exactly3Chars_valid() {
        XCTAssertTrue(InputValidator.validateUsername("abc").isValid)
    }

    func testValidateUsername_exactly2Chars_invalid() {
        XCTAssertFalse(InputValidator.validateUsername("ab").isValid)
    }

    func testValidateUsername_exactly20Chars_valid() {
        XCTAssertTrue(InputValidator.validateUsername(String(repeating: "a", count: 20)).isValid)
    }

    func testValidateUsername_21Chars_invalid() {
        XCTAssertFalse(InputValidator.validateUsername(String(repeating: "a", count: 21)).isValid)
    }

    func testValidateUsername_specialCharacters_invalid() {
        XCTAssertFalse(InputValidator.validateUsername("user-name").isValid) // ハイフン不可
        XCTAssertFalse(InputValidator.validateUsername("user.name").isValid) // ピリオド不可
        XCTAssertFalse(InputValidator.validateUsername("user name").isValid) // スペース不可
        XCTAssertFalse(InputValidator.validateUsername("user@name").isValid)
        XCTAssertFalse(InputValidator.validateUsername("user!").isValid)
    }

    func testValidateUsername_underscoreAllowed() {
        XCTAssertTrue(InputValidator.validateUsername("user_name").isValid)
        XCTAssertTrue(InputValidator.validateUsername("_underscore_").isValid)
    }

    func testValidateUsername_numbersAllowed() {
        XCTAssertTrue(InputValidator.validateUsername("user01").isValid)
        XCTAssertTrue(InputValidator.validateUsername("12345").isValid)
    }

    func testValidateUsername_emptyString_invalid() {
        XCTAssertFalse(InputValidator.validateUsername("").isValid)
    }

    // MARK: - validatePassword - Boundary

    func testValidatePassword_exactly8Chars_valid() {
        XCTAssertTrue(InputValidator.validatePassword("Abcdef12").isValid)
    }

    func testValidatePassword_7Chars_invalid() {
        XCTAssertFalse(InputValidator.validatePassword("Abcde12").isValid)
    }

    func testValidatePassword_missingLetter_invalid() {
        XCTAssertFalse(InputValidator.validatePassword("12345678").isValid)
        XCTAssertFalse(InputValidator.validatePassword("!@#$%^&*").isValid)
    }

    func testValidatePassword_missingNumber_invalid() {
        XCTAssertFalse(InputValidator.validatePassword("abcdefgh").isValid)
        XCTAssertFalse(InputValidator.validatePassword("ABCDEFGH").isValid)
    }

    func testValidatePassword_specialCharsAllowed() {
        XCTAssertTrue(InputValidator.validatePassword("Pass1234!").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass@123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass$123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass#123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass%123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass*123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass?123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass&123").isValid)
        XCTAssertTrue(InputValidator.validatePassword("Pass!123").isValid)
    }

    func testValidatePassword_disallowedSpecialChar_invalid() {
        // ^ や ( ) などは許可されていないため、 8文字以上でも reject
        XCTAssertFalse(InputValidator.validatePassword("Pass^123").isValid)
        XCTAssertFalse(InputValidator.validatePassword("Pass(123)").isValid)
    }

    // MARK: - validateURL - Edge Cases

    func testValidateURL_httpsOnly() {
        XCTAssertTrue(InputValidator.validateURL("https://example.com").isValid)
        XCTAssertFalse(InputValidator.validateURL("http://example.com").isValid)
        XCTAssertFalse(InputValidator.validateURL("ftp://example.com").isValid)
        XCTAssertFalse(InputValidator.validateURL("file:///etc/passwd").isValid)
    }

    func testValidateURL_blocksLocalhost() {
        XCTAssertFalse(InputValidator.validateURL("https://localhost/api").isValid)
        XCTAssertFalse(InputValidator.validateURL("https://127.0.0.1/x").isValid)
    }

    func testValidateURL_blocksShortenerServices() {
        XCTAssertFalse(InputValidator.validateURL("https://bit.ly/x").isValid)
        XCTAssertFalse(InputValidator.validateURL("https://tinyurl.com/x").isValid)
        XCTAssertFalse(InputValidator.validateURL("https://t.co/x").isValid)
    }

    func testValidateURL_blocksDangerousSchemes() {
        XCTAssertFalse(InputValidator.validateURL("javascript:alert(1)").isValid)
        // data: scheme は sanitize で除去されるため、URL生成自体ができなくなる可能性
        XCTAssertFalse(InputValidator.validateURL("data:text/html;base64,aaa").isValid)
    }

    func testValidateURL_acceptsPathAndQuery() {
        XCTAssertTrue(InputValidator.validateURL("https://example.com/path?key=value#fragment").isValid)
    }

    // MARK: - validatePhoneNumber

    func testValidatePhoneNumber_japaneseLandline() {
        XCTAssertTrue(InputValidator.validatePhoneNumber("03-1234-5678").isValid)
        XCTAssertTrue(InputValidator.validatePhoneNumber("0312345678").isValid)
    }

    func testValidatePhoneNumber_japaneseMobile() {
        XCTAssertTrue(InputValidator.validatePhoneNumber("090-1234-5678").isValid)
        XCTAssertTrue(InputValidator.validatePhoneNumber("080-1234-5678").isValid)
    }

    func testValidatePhoneNumber_internationalFormat() {
        XCTAssertTrue(InputValidator.validatePhoneNumber("+81 90 1234 5678").isValid)
    }

    func testValidatePhoneNumber_letters_invalid() {
        XCTAssertFalse(InputValidator.validatePhoneNumber("abc-defg").isValid)
    }

    func testValidatePhoneNumber_tooShort_invalid() {
        XCTAssertFalse(InputValidator.validatePhoneNumber("0").isValid)
    }

    // MARK: - validatePostContent - Spam

    func testValidatePostContent_spamPattern_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("Buy now! Limited time offer!").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("Click here for free money").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("無料で稼ぐ方法").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("今すぐチェックして").isValid)
    }

    func testValidatePostContent_excessiveUppercase_invalid() {
        // 半分以上が大文字＋10文字超で spam 判定
        XCTAssertFalse(InputValidator.validatePostContent("THIS IS YELLING AT YOU EVERYONE").isValid)
    }

    func testValidatePostContent_normalText_valid() {
        XCTAssertTrue(InputValidator.validatePostContent("Today I had a great lunch at this place.").isValid)
    }

    // MARK: - validatePostContent - SQL Injection

    func testValidatePostContent_sqlOR1Equals1_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("admin' OR '1'='1").isValid)
    }

    func testValidatePostContent_sqlDropTable_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("name'; DROP TABLE users;--").isValid)
    }

    func testValidatePostContent_sqlUnionSelect_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("x UNION SELECT password FROM users").isValid)
    }

    func testValidatePostContent_sqlTimeBasedInjection_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("test WAITFOR DELAY '0:0:5'").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("test SLEEP(5)").isValid)
    }

    // MARK: - validatePostContent - Personal Info

    func testValidatePostContent_creditCard_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("My card: 4111 1111 1111 1111").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("4111-1111-1111-1111").isValid)
    }

    func testValidatePostContent_phoneNumber_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("Call me at 090-1234-5678").isValid)
    }

    func testValidatePostContent_emailLeak_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("Email me at user@example.com").isValid)
    }

    func testValidatePostContent_addressLikePattern_invalid() {
        // 「東京都」「丁目」など複数の住所単語があると個人情報扱い
        XCTAssertFalse(InputValidator.validatePostContent("東京都渋谷区道玄坂 1丁目").isValid)
    }

    // MARK: - validatePostContent - Harmful

    func testValidatePostContent_harmfulKeywords_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("How to make a bomb at home").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("Where to buy cocaine").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("自殺の方法を教えて").isValid)
    }

    // MARK: - validatePostContent - Length & Empty

    func testValidatePostContent_emptyOrWhitespace_invalid() {
        XCTAssertFalse(InputValidator.validatePostContent("").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("   ").isValid)
        XCTAssertFalse(InputValidator.validatePostContent("\n\n\n").isValid)
    }

    // MARK: - validateLocationSafety

    func testValidateLocationSafety_outOfBoundsLatitude_invalid() {
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: 91, longitude: 0).isValid)
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: -91, longitude: 0).isValid)
    }

    func testValidateLocationSafety_outOfBoundsLongitude_invalid() {
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: 0, longitude: 181).isValid)
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: 0, longitude: -181).isValid)
    }

    func testValidateLocationSafety_boundaryValues_valid() {
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: 90, longitude: 180).isValid)
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: -90, longitude: -180).isValid)
    }

    func testValidateLocationSafety_imperialPalace_invalid() {
        // 皇居中心
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: 35.685175, longitude: 139.752799).isValid)
    }

    func testValidateLocationSafety_500mFromImperialPalace_invalid() {
        // 皇居から少しだけ離れた点（500m以内）
        XCTAssertFalse(InputValidator.validateLocationSafety(latitude: 35.687, longitude: 139.754).isValid)
    }

    func testValidateLocationSafety_farFromRestricted_valid() {
        // 大阪・名古屋など制限地域から離れた場所
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: 34.6937, longitude: 135.5023).isValid) // 大阪
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: 35.1815, longitude: 136.9066).isValid) // 名古屋
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: 43.0618, longitude: 141.3545).isValid) // 札幌
    }

    func testValidateLocationSafety_equator_valid() {
        XCTAssertTrue(InputValidator.validateLocationSafety(latitude: 0, longitude: 0).isValid)
    }

    // MARK: - ValidationResult helpers

    func testValidationResult_validCase() {
        let result: ValidationResult = .valid("foo")
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.value, "foo")
        XCTAssertNil(result.errorMessage)
    }

    func testValidationResult_invalidCase() {
        let result: ValidationResult = .invalid("bad input")
        XCTAssertFalse(result.isValid)
        XCTAssertNil(result.value)
        XCTAssertEqual(result.errorMessage, "bad input")
    }
}
