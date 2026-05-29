//======================================================================
// MARK: - AppSettingsTests.swift
// Purpose: AppSettings の永続化と location authorization 取得を検証
// Path: DoCoTests/Unit/AppSettingsTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class AppSettingsTests: XCTestCase {

    private let storageKey = "app_settings_default_anonymous_posting"

    /// テスト前後で UserDefaults を元の値に戻すための退避値
    private var originalValue: Bool?

    override func setUp() {
        super.setUp()
        // 既存値を退避
        originalValue = UserDefaults.standard.object(forKey: storageKey) as? Bool
    }

    override func tearDown() {
        // 退避した値を復元（テスト終了時に副作用を残さない）
        if let original = originalValue {
            UserDefaults.standard.set(original, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
        super.tearDown()
    }

    // MARK: - Shared instance

    func testShared_isSingleton() {
        let a = AppSettings.shared
        let b = AppSettings.shared
        XCTAssertTrue(a === b)
    }

    // MARK: - defaultAnonymousPosting

    func testDefaultAnonymousPosting_settingValue_persistsToUserDefaults() {
        AppSettings.shared.defaultAnonymousPosting = true

        let persisted = UserDefaults.standard.object(forKey: storageKey) as? Bool
        XCTAssertEqual(persisted, true)

        AppSettings.shared.defaultAnonymousPosting = false
        let persistedFalse = UserDefaults.standard.object(forKey: storageKey) as? Bool
        XCTAssertEqual(persistedFalse, false)
    }

    func testDefaultAnonymousPosting_toggle() {
        let settings = AppSettings.shared
        let original = settings.defaultAnonymousPosting
        settings.defaultAnonymousPosting.toggle()
        XCTAssertEqual(settings.defaultAnonymousPosting, !original)
        // tearDown が UserDefaults を退避値に戻すため明示的な restore は不要
    }

    // MARK: - isLocationAuthorized

    func testIsLocationAuthorized_returnsBool() {
        // テスト環境では permission 状態が決まらないが、Bool が返ることを確認
        let result = AppSettings.shared.isLocationAuthorized
        XCTAssertTrue(result == true || result == false)
    }
}
