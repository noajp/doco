//======================================================================
// MARK: - CountFormatterTests.swift
// Purpose: いいね/コメント数の省略表記(1.2k, 12M)の境界値を検証
// Path: DoCoTests/Unit/CountFormatterTests.swift
//======================================================================

import XCTest
@testable import DoCo

final class CountFormatterTests: XCTestCase {

    // MARK: - 正常系: 1000未満はそのまま

    func testAbbreviated_underOneThousand_returnsRawNumber() {
        XCTAssertEqual(CountFormatter.abbreviated(0), "0")
        XCTAssertEqual(CountFormatter.abbreviated(1), "1")
        XCTAssertEqual(CountFormatter.abbreviated(42), "42")
        XCTAssertEqual(CountFormatter.abbreviated(999), "999")
    }

    // MARK: - 境界値: k表記への切り替わり

    func testAbbreviated_atOneThousand_switchesToK() {
        // 999 -> 1000 の境目でだけ表記が変わる
        XCTAssertEqual(CountFormatter.abbreviated(999), "999")
        XCTAssertEqual(CountFormatter.abbreviated(1_000), "1k")
    }

    func testAbbreviated_singleDigitThousands_keepsOneDecimal() {
        XCTAssertEqual(CountFormatter.abbreviated(1_200), "1.2k")
        XCTAssertEqual(CountFormatter.abbreviated(9_900), "9.9k")
    }

    func testAbbreviated_tenThousandAndAbove_dropsDecimal() {
        // 桁数を抑えるため2桁以上は小数を出さない
        XCTAssertEqual(CountFormatter.abbreviated(10_000), "10k")
        XCTAssertEqual(CountFormatter.abbreviated(12_345), "12k")
        XCTAssertEqual(CountFormatter.abbreviated(999_999), "999k")
    }

    // MARK: - 境界値: M表記への切り替わり

    func testAbbreviated_atOneMillion_switchesToM() {
        XCTAssertEqual(CountFormatter.abbreviated(999_999), "999k")
        XCTAssertEqual(CountFormatter.abbreviated(1_000_000), "1M")
        XCTAssertEqual(CountFormatter.abbreviated(1_200_000), "1.2M")
        XCTAssertEqual(CountFormatter.abbreviated(15_000_000), "15M")
    }

    // MARK: - 仕様: 切り上げない(実際より多く見せない)

    func testAbbreviated_truncatesInsteadOfRounding() {
        // 1049は「1k」。四捨五入だと1.0k表記になり実数より多く見える場面が出る
        XCTAssertEqual(CountFormatter.abbreviated(1_049), "1k")
        // 1999を「2k」と出すと未達の数を表示することになる
        XCTAssertEqual(CountFormatter.abbreviated(1_999), "1.9k")
        XCTAssertEqual(CountFormatter.abbreviated(9_999), "9.9k")
    }

    // MARK: - 異常系: 想定外の入力でもクラッシュしない

    func testAbbreviated_negativeValue_doesNotCrash() {
        // 実際には発生しないが、楽観的更新のバグ等で負値が来ても落ちないこと
        XCTAssertEqual(CountFormatter.abbreviated(-5), "-5")
        XCTAssertFalse(CountFormatter.abbreviated(-1_500).isEmpty)
    }

    func testAbbreviated_extremeValue_doesNotCrash() {
        XCTAssertFalse(CountFormatter.abbreviated(Int.max).isEmpty)
    }
}
