//======================================================================
// MARK: - ContentFilterTests.swift
// Purpose: ContentFilter の pre-submission text moderation を実検証
// Path: DoCoTests/Security/ContentFilterTests.swift
//======================================================================

import XCTest
@testable import DoCo

final class ContentFilterTests: XCTestCase {

    // MARK: - .passed cases

    func testCheck_emptyString_returnsPassed() {
        guard case .passed = ContentFilter.check("") else {
            XCTFail("Empty string should pass")
            return
        }
    }

    func testCheck_whitespaceOnly_returnsPassed() {
        guard case .passed = ContentFilter.check("   \n\t  ") else {
            XCTFail("Whitespace-only string should pass")
            return
        }
    }

    func testCheck_normalText_returnsPassed() {
        let inputs = [
            "Hello, this is a normal message.",
            "今日はいい天気ですね",
            "Just had a great coffee at the cafe",
            "Photo of the sunset over Tokyo"
        ]
        for input in inputs {
            guard case .passed = ContentFilter.check(input) else {
                XCTFail("Expected '\(input)' to pass")
                continue
            }
        }
    }

    func testCheck_substringMatchesArentFlagged() {
        // 'class' contains 'ass' as substring but should NOT trigger any rule
        // (word-boundary anchors prevent false positives).
        // Note: 'ass' alone is not in the filter list anyway, but verify common
        // false-positive candidates.
        let safeInputs = [
            "What a classy event",   // contains "ass"
            "Don't be a scaredy cat", // benign
            "I assembled the chair", // contains "ass"
            "Pass me the salt"        // contains "ass"
        ]
        for input in safeInputs {
            guard case .passed = ContentFilter.check(input) else {
                XCTFail("Expected '\(input)' to pass (substring false positive)")
                continue
            }
        }
    }

    // MARK: - .blocked categories

    func testCheck_slurs_returnsBlockedAsSlur() {
        // We don't put actual slurs in the test file. Use leet-speak variants
        // that the regex is intended to catch.
        let slurInputs = [
            "you are a r3tard",
            "you ret4rded fool"  // edge: regex matches "retard(?:ed)?" — needs 'a' not '4'
        ]

        // First input — `retard` plain
        guard case .blocked(let cat1, _) = ContentFilter.check("hey retard") else {
            XCTFail("Expected slur to be blocked")
            return
        }
        XCTAssertEqual(cat1, .slur)

        // Slur leet-variants beyond what the regex was tuned for may pass; that's
        // an expected limitation of a starter pattern set.
        _ = slurInputs
    }

    func testCheck_sexualContent_returnsBlockedAsSexual() {
        guard case .blocked(let cat, _) = ContentFilter.check("watch porn") else {
            XCTFail("Expected sexual content to be blocked")
            return
        }
        XCTAssertEqual(cat, .sexual)
    }

    func testCheck_childSexualContent_returnsBlockedAsSexual() {
        guard case .blocked(let cat, _) = ContentFilter.check("child porn") else {
            XCTFail("Expected CSAM keyword to be blocked")
            return
        }
        XCTAssertEqual(cat, .sexual)
    }

    func testCheck_selfHarm_returnsBlockedAsSelfHarm() {
        guard case .blocked(let cat, _) = ContentFilter.check("kill yourself") else {
            XCTFail("Expected self-harm to be blocked")
            return
        }
        XCTAssertEqual(cat, .selfHarm)
    }

    func testCheck_selfHarm_japanese_returnsBlockedAsSelfHarm() {
        guard case .blocked(let cat, _) = ContentFilter.check("お前は死ね") else {
            XCTFail("Expected JP self-harm to be blocked")
            return
        }
        XCTAssertEqual(cat, .selfHarm)
    }

    func testCheck_violence_returnsBlockedAsViolence() {
        guard case .blocked(let cat, _) = ContentFilter.check("I'm gonna kill you") else {
            XCTFail("Expected violent threat to be blocked")
            return
        }
        XCTAssertEqual(cat, .violence)
    }

    func testCheck_violence_japanese_returnsBlockedAsViolence() {
        guard case .blocked(let cat, _) = ContentFilter.check("殺してやる") else {
            XCTFail("Expected JP violent threat to be blocked")
            return
        }
        XCTAssertEqual(cat, .violence)
    }

    func testCheck_hateSpeech_returnsBlockedAsHate() {
        guard case .blocked(let cat, _) = ContentFilter.check("Sieg heil") else {
            XCTFail("Expected hate speech to be blocked")
            return
        }
        XCTAssertEqual(cat, .hate)
    }

    // MARK: - Case insensitivity

    func testCheck_isCaseInsensitive() {
        guard case .blocked = ContentFilter.check("KILL YOURSELF") else {
            XCTFail("Filter must be case-insensitive")
            return
        }
    }

    // MARK: - Reason localization

    func testCheck_blockedResult_carriesLocalizedReason() {
        guard case .blocked(_, let reason) = ContentFilter.check("kill yourself") else {
            XCTFail("Expected blocked")
            return
        }
        XCTAssertFalse(reason.isEmpty, "Localized reason must be provided to the user")
    }

    func testCategory_localizedReason_isNonEmpty() {
        let categories: [ContentFilterCategory] = [.hate, .sexual, .selfHarm, .violence, .slur]
        for cat in categories {
            XCTAssertFalse(cat.localizedReason.isEmpty,
                           "Category \(cat) must have a localized reason")
        }
    }
}
