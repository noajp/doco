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
        // Supabase の anon key は JWT で通常 200 文字以上
        let key = config.supabaseAnonKey
        XCTAssertGreaterThan(key.count, 100,
                             "supabaseAnonKey looks too short to be a real JWT: \(key.count) chars")
    }
}
