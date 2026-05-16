//======================================================================
// MARK: - CertificatePinningTests.swift
// Purpose: CertificatePinning の URLSession factory と公開 API の smoke test
// Path: DoCoTests/Security/CertificatePinningTests.swift
//
// Note: 実際の証明書ピンニングは TLS ハンドシェイク中に発火するもので、
//       unit test 環境で reproduce するのは困難。ここでは事前検証可能な
//       コンフィグ・ファクトリの正しさを確認する。
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class CertificatePinningTests: XCTestCase {

    let pinning = CertificatePinning.shared

    // MARK: - URLSession factory

    func testCreateSecureURLSession_returnsConfiguredSession() {
        let session = CertificatePinning.createSecureURLSession()

        // The factory configures TLS 1.2+ and disables caching
        XCTAssertEqual(session.configuration.tlsMinimumSupportedProtocolVersion, .TLSv12)
        XCTAssertEqual(session.configuration.tlsMaximumSupportedProtocolVersion, .TLSv13)
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertEqual(session.configuration.requestCachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        XCTAssertEqual(session.configuration.timeoutIntervalForRequest, 30)
        XCTAssertEqual(session.configuration.timeoutIntervalForResource, 60)
    }

    func testCreateSecureURLSession_setsPinningAsDelegate() {
        let session = CertificatePinning.createSecureURLSession()
        // The factory should set CertificatePinning.shared as delegate
        XCTAssertTrue(session.delegate === CertificatePinning.shared,
                      "Pinning delegate must be installed for TLS interception")
    }

    func testCreateSecureURLSession_withCustomConfig_preservesTLSOverrides() {
        let custom = URLSessionConfiguration.default
        custom.allowsCellularAccess = false
        let session = CertificatePinning.createSecureURLSession(configuration: custom)

        XCTAssertFalse(session.configuration.allowsCellularAccess)
        // TLS overrides are still applied
        XCTAssertEqual(session.configuration.tlsMinimumSupportedProtocolVersion, .TLSv12)
    }

    // MARK: - Singleton identity

    func testShared_isSingleton() {
        let a = CertificatePinning.shared
        let b = CertificatePinning.shared
        XCTAssertTrue(a === b)
    }

    // MARK: - validateCertificateExpiration (smoke)
    // The current implementation returns true unconditionally (date-checking removed because
    // kSecOIDX509V1ValidityNotAfter is unavailable on iOS). We verify that contract.

    func testValidateCertificateExpiration_withEmptyArray_returnsTrue() {
        XCTAssertTrue(pinning.validateCertificateExpiration([]))
    }

    // MARK: - updatePinnedCertificates (smoke — must not crash)

    func testUpdatePinnedCertificates_smoke() {
        XCTAssertNoThrow(
            pinning.updatePinnedCertificates(
                for: "example.com",
                certificateHashes: ["DEADBEEFCAFEBABE"]
            )
        )
    }
}
