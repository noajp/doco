//======================================================================
// MARK: - TestIsolationTests.swift
// Purpose: テスト実行中の Supabase クライアントが本番に向いていないことを保証する
// Path: DoCoTests/Security/TestIsolationTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class TestIsolationTests: XCTestCase {

    func testRunningUnderTests_isDetected() {
        XCTAssertTrue(TestEnvironment.isRunningTests)
    }

    func testSupabaseClient_isNotPointedAtProduction() async {
        _ = await SupabaseManager.shared.client
        let url = try? XCTUnwrap(SupabaseManager.shared.clientURL)
        XCTAssertNotNil(url, "client should record the URL it was built with")
        XCTAssertNotEqual(url?.host?.lowercased(), TestEnvironment.productionHost,
                          "tests must never reach the production Supabase project")
    }

    func testProductionHostIsRecognised() {
        XCTAssertTrue(TestEnvironment.isProduction(URL(string: "https://kkznkqshpdzlhtuawasm.supabase.co")!))
        XCTAssertTrue(TestEnvironment.isProduction(URL(string: "https://KKZNKQSHPDZLHTUAWASM.supabase.co/rest/v1")!))
        XCTAssertFalse(TestEnvironment.isProduction(URL(string: "http://127.0.0.1:54321")!))
    }
}
