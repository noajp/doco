//======================================================================
// MARK: - CreatePostViewModelLogicTests.swift
// Purpose: CreatePostViewModel の純ロジック（文字数計算・ボタン活性・正方形クロップ）を
//          ネットワーク非依存で検証。投稿の文字数ビジネスルール
//          （ASCII=0.5 / アジア文字=1.0・加重上限 30）の回帰を防ぐ。
// Path: DoCoTests/Features/CreatePostViewModelLogicTests.swift
//======================================================================

import XCTest
import UIKit
@testable import DoCo

@MainActor
final class CreatePostViewModelLogicTests: XCTestCase {

    private func makeVM() -> CreatePostViewModel { CreatePostViewModel() }

    // MARK: - weightedCharacterCount（ASCII=0.5 / アジア文字=1.0）

    func testWeightedCount_empty_isZero() {
        let vm = makeVM()
        vm.postText = ""
        XCTAssertEqual(vm.weightedCharacterCount, 0.0, accuracy: 0.0001)
    }

    func testWeightedCount_ascii_isHalfPerChar() {
        let vm = makeVM()
        vm.postText = "abcd"          // 4 ASCII × 0.5 = 2.0
        XCTAssertEqual(vm.weightedCharacterCount, 2.0, accuracy: 0.0001)
    }

    func testWeightedCount_japanese_isOnePerChar() {
        let vm = makeVM()
        vm.postText = "あいう"          // 3 ひらがな × 1.0 = 3.0
        XCTAssertEqual(vm.weightedCharacterCount, 3.0, accuracy: 0.0001)
    }

    func testWeightedCount_mixed_asciiAndKanji() {
        let vm = makeVM()
        vm.postText = "ab漢字"          // 2×0.5 + 2×1.0 = 3.0
        XCTAssertEqual(vm.weightedCharacterCount, 3.0, accuracy: 0.0001)
    }

    // MARK: - isButtonDisabled / isPostActionEnabled

    func testButton_disabledWhenEmpty() {
        let vm = makeVM()
        vm.postText = ""
        XCTAssertTrue(vm.isButtonDisabled)
        XCTAssertFalse(vm.isPostActionEnabled)
    }

    func testButton_disabledWhenWhitespaceOnly() {
        let vm = makeVM()
        vm.postText = "   \n\t "
        XCTAssertTrue(vm.isButtonDisabled)
        XCTAssertFalse(vm.isPostActionEnabled)
    }

    func testButton_enabledForValidShortText() {
        let vm = makeVM()
        vm.postText = "Hello"          // 加重 2.5 <= 30
        XCTAssertFalse(vm.isButtonDisabled)
        XCTAssertTrue(vm.isPostActionEnabled)
    }

    func testButton_disabledWhenOverWeightedLimit() {
        let vm = makeVM()
        vm.postText = String(repeating: "あ", count: 31)   // 31.0 > 30
        XCTAssertTrue(vm.isButtonDisabled)
        XCTAssertFalse(vm.isPostActionEnabled)
    }

    func testButton_atExactlyWeightedLimit_isEnabled() {
        let vm = makeVM()
        vm.postText = String(repeating: "あ", count: 30)   // ちょうど 30（境界, <=）
        XCTAssertFalse(vm.isButtonDisabled)
        XCTAssertTrue(vm.isPostActionEnabled)
    }

    func testPostAction_disabledWhileSubmitting() {
        let vm = makeVM()
        vm.postText = "Valid text"
        vm.isSubmitting = true
        XCTAssertFalse(vm.isPostActionEnabled, "submit 中はアクション不可")
    }

    // MARK: - cropToSquare（中央を短辺で正方形クロップ）

    /// scale=1.0 の UIImage を生成（点==ピクセルにして検証を素直にする）
    private func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func testCropToSquare_landscape_becomesSquareOfShortSide() {
        let vm = makeVM()
        let cropped = vm.cropToSquare(image: makeImage(width: 100, height: 50))
        XCTAssertNotNil(cropped)
        XCTAssertEqual(cropped!.size.width, cropped!.size.height, accuracy: 0.5, "正方形になる")
        XCTAssertEqual(cropped!.size.width, 50, accuracy: 0.5, "短辺(50)に合わせる")
    }

    func testCropToSquare_portrait_becomesSquareOfShortSide() {
        let vm = makeVM()
        let cropped = vm.cropToSquare(image: makeImage(width: 40, height: 90))
        XCTAssertNotNil(cropped)
        XCTAssertEqual(cropped!.size.width, cropped!.size.height, accuracy: 0.5)
        XCTAssertEqual(cropped!.size.width, 40, accuracy: 0.5)
    }

    func testCropToSquare_alreadySquare_keepsDimensions() {
        let vm = makeVM()
        let cropped = vm.cropToSquare(image: makeImage(width: 60, height: 60))
        XCTAssertNotNil(cropped)
        XCTAssertEqual(cropped!.size.width, 60, accuracy: 0.5)
        XCTAssertEqual(cropped!.size.height, 60, accuracy: 0.5)
    }
}
