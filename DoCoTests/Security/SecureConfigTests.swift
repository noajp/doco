//======================================================================
// MARK: - SecureConfigTests.swift
// Purpose: SecureConfig が Supabase 設定を非空・非プレースホルダで返すことを確認
// Path: DoCoTests/Security/SecureConfigTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class SecureConfigTests: XCTestCase {

    let config = SecureConfig.shared

    // MARK: - URL / Anon Key 値の存在チェック

    func testSupabaseURL_isNotEmpty() {
        let url = config.supabaseURL
        XCTAssertFalse(url.isEmpty, "supabaseURL must be configured in Info.plist or Keychain")
    }

    func testSupabaseURL_isNotPlaceholder() {
        let url = config.supabaseURL
        XCTAssertFalse(url.hasPrefix("YOUR_SUPABASE_"),
                       "supabaseURL still contains placeholder. Check Info.plist / Keychain")
    }

    func testSupabaseURL_startsWithHTTPS() {
        let url = config.supabaseURL
        XCTAssertTrue(url.hasPrefix("https://"),
                      "supabaseURL must be HTTPS, got: \(url)")
    }

    func testSupabaseURLSync_returnsSameValueAsAsync() {
        // sync accessor は非同期初期化を待たず Keychain → Info.plist → Secrets.plist の順
        let sync = config.supabaseURLSync()
        let async = config.supabaseURL
        XCTAssertEqual(sync, async,
                       "sync and async accessors must return the same URL")
    }

    func testSupabaseAnonKey_isNotEmpty() {
        let key = config.supabaseAnonKey
        XCTAssertFalse(key.isEmpty, "supabaseAnonKey must be configured")
    }

    func testSupabaseAnonKey_isNotPlaceholder() {
        let key = config.supabaseAnonKey
        XCTAssertFalse(key.hasPrefix("YOUR_SUPABASE_"),
                       "supabaseAnonKey still contains placeholder")
    }

    func testSupabaseAnonKey_isReasonableLength() {
        // Supabase の anon key は 2 形式存在する:
        //   - Legacy JWT 形式: "eyJ..." で 200 文字以上
        //   - New publishable key 形式: "sb_publishable_..." で 40 文字程度
        // どちらか一方を満たしていれば valid。
        let key = config.supabaseAnonKey
        let isLegacyJWT = key.hasPrefix("eyJ") && key.count >= 100
        let isPublishableKey = key.hasPrefix("sb_publishable_") && key.count >= 30
        XCTAssertTrue(isLegacyJWT || isPublishableKey,
                      "supabaseAnonKey does not match expected format. " +
                      "Expected JWT (eyJ..., 100+ chars) or publishable key (sb_publishable_..., 30+ chars). " +
                      "Got \(key.count) chars, prefix: '\(key.prefix(20))'")
    }
}
