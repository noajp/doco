//======================================================================
// MARK: - SupabaseServiceSanitizerTests.swift
// Purpose: SupabaseService.sanitizeSearchQuery の SQL/パターンインジェクション対策を検証。
//          CLAUDE.md 必須（DatabaseSecurity: SQLインジェクション防止）の中核経路。
// Path: DoCoTests/Repositories/SupabaseServiceSanitizerTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class SupabaseServiceSanitizerTests: XCTestCase {

    private func sanitize(_ q: String) -> String {
        SupabaseService.sanitizeSearchQuery(q)
    }

    // MARK: - 正常系

    func testPlainText_unchanged() {
        XCTAssertEqual(sanitize("Tokyo"), "Tokyo")
    }

    func testTrimsSurroundingWhitespace() {
        XCTAssertEqual(sanitize("  hello  "), "hello")
    }

    func testEmptyString_returnsEmpty() {
        XCTAssertEqual(sanitize(""), "")
    }

    // MARK: - DoS 対策（長さ制限）

    func testTruncatesTo50Chars() {
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(sanitize(long).count, 50, "50文字に切り詰める（DoS防止）")
    }

    // MARK: - LIKE/ILIKE パターン文字のエスケープ

    func testEscapesPercentWildcard() {
        XCTAssertEqual(sanitize("50%"), "50\\%")        // % → \%
    }

    func testEscapesUnderscoreWildcard() {
        XCTAssertEqual(sanitize("a_b"), "a\\_b")        // _ → \_
    }

    func testRemovesAsteriskWildcard() {
        // PostgREST aliases `*` to `%` inside ilike, bypassing the `%`-escaping above, so a
        // bare `*` would match every row. It must be stripped.
        XCTAssertEqual(sanitize("a*b"), "ab")
        XCTAssertEqual(sanitize("*"), "")
    }

    func testEscapesSingleQuote() {
        XCTAssertEqual(sanitize("O'Brien"), "O''Brien") // ' → ''
    }

    func testDoublesBackslash() {
        // 実文字列 a\b → a\\b （バックスラッシュは最初にエスケープ）
        XCTAssertEqual(sanitize("a\\b"), "a\\\\b")
    }

    // MARK: - 危険トークンの除去

    func testRemovesDoubleQuotes() {
        XCTAssertEqual(sanitize("say \"hi\""), "say hi")
    }

    func testRemovesSemicolon() {
        XCTAssertEqual(sanitize("a;b"), "ab")
    }

    func testRemovesSqlLineComment() {
        XCTAssertEqual(sanitize("admin--"), "admin")
    }

    func testRemovesBlockCommentMarkers() {
        let out = sanitize("a/*x*/b")
        XCTAssertFalse(out.contains("/*"))
        XCTAssertFalse(out.contains("*/"))
        XCTAssertEqual(out, "axb")
    }

    func testRemovesNullByte() {
        XCTAssertEqual(sanitize("a\0b"), "ab")
    }

    // MARK: - 典型的なインジェクションの無害化

    func testClassicInjection_isNeutralized() {
        // ' OR '1'='1';--  のような古典的インジェクション
        let out = sanitize("' OR '1'='1';--")
        XCTAssertFalse(out.contains(";"), "セミコロンは除去: \(out)")
        XCTAssertFalse(out.contains("--"), "SQLコメントは除去: \(out)")
        XCTAssertTrue(out.contains("''"), "シングルクォートは二重化（エスケープ）: \(out)")
    }
}
