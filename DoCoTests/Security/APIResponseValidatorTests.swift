//======================================================================
// MARK: - APIResponseValidatorTests.swift
// Purpose: APIResponseValidator の HTTPS / Content-Type / JSON 構造検証を実検証
// Path: DoCoTests/Security/APIResponseValidatorTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class APIResponseValidatorTests: XCTestCase {

    let validator = APIResponseValidator.shared

    // MARK: - Helpers

    private func makeResponse(url: URL = URL(string: "https://example.com")!,
                              statusCode: Int = 200,
                              headers: [String: String] = ["Content-Type": "application/json"]) -> HTTPURLResponse {
        return HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    // MARK: - validateResponseSize

    func testValidateResponseSize_withNilData_throwsEmpty() {
        XCTAssertThrowsError(try validator.validateResponseSize(nil, response: makeResponse())) { error in
            if case ValidationError.emptyResponse = error {
                // OK
            } else {
                XCTFail("Expected .emptyResponse, got \(error)")
            }
        }
    }

    func testValidateResponseSize_withTooLargeData_throws() {
        // 10MB + 1 byte
        let big = Data(count: 10 * 1024 * 1024 + 1)
        XCTAssertThrowsError(try validator.validateResponseSize(big, response: makeResponse())) { error in
            if case ValidationError.responseTooLarge = error {
                // OK
            } else {
                XCTFail("Expected .responseTooLarge, got \(error)")
            }
        }
    }

    func testValidateResponseSize_withSmallData_passes() {
        XCTAssertNoThrow(try validator.validateResponseSize(Data(count: 1024), response: makeResponse()))
    }

    // MARK: - validateContentType

    func testValidateContentType_withJSON_passes() {
        let res = makeResponse(headers: ["Content-Type": "application/json"])
        XCTAssertNoThrow(try validator.validateContentType(res))
    }

    func testValidateContentType_withHTML_throws() {
        let res = makeResponse(headers: ["Content-Type": "text/html"])
        XCTAssertThrowsError(try validator.validateContentType(res)) { error in
            if case ValidationError.invalidContentType = error {
                // OK
            } else {
                XCTFail("Expected .invalidContentType, got \(error)")
            }
        }
    }

    // MARK: - validateHTTPS

    func testValidateHTTPS_overHTTPS_passes() {
        let res = makeResponse(url: URL(string: "https://api.example.com")!)
        XCTAssertNoThrow(try validator.validateHTTPS(res))
    }

    func testValidateHTTPS_overHTTP_throws() {
        let res = makeResponse(url: URL(string: "http://insecure.example.com")!)
        XCTAssertThrowsError(try validator.validateHTTPS(res)) { error in
            if case ValidationError.insecureConnection = error {
                // OK
            } else {
                XCTFail("Expected .insecureConnection, got \(error)")
            }
        }
    }

    // MARK: - validateJSONStructure

    func testValidateJSONStructure_validJSON_decodes() throws {
        struct Payload: Codable, Equatable {
            let id: Int
            let name: String
        }
        let json = #"{"id": 42, "name": "test"}"#.data(using: .utf8)!
        // The validator uses keyDecodingStrategy = .convertFromSnakeCase, so 'name' stays 'name'
        let result = try validator.validateJSONStructure(json, as: Payload.self)
        XCTAssertEqual(result, Payload(id: 42, name: "test"))
    }

    func testValidateJSONStructure_invalidJSON_throws() {
        struct Payload: Codable { let id: Int }
        let bad = Data("not json at all".utf8)
        XCTAssertThrowsError(try validator.validateJSONStructure(bad, as: Payload.self)) { error in
            if case ValidationError.invalidJSONFormat = error {
                // OK
            } else {
                XCTFail("Expected .invalidJSONFormat, got \(error)")
            }
        }
    }

    func testValidateJSONStructure_withScriptTag_throws() {
        // Payload contains a script tag in a value - should trip the suspicious-content check
        struct Payload: Codable { let html: String }
        let json = #"{"html": "<script>alert('x')</script>"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try validator.validateJSONStructure(json, as: Payload.self)) { error in
            if case ValidationError.suspiciousContent = error {
                // OK
            } else {
                XCTFail("Expected .suspiciousContent, got \(error)")
            }
        }
    }

    // MARK: - validateResponseIntegrity (checksum)

    func testValidateResponseIntegrity_matchingChecksum_passes() throws {
        let data = Data("hello world".utf8)
        // SHA256("hello world") = b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9
        let expected = "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9"
        XCTAssertNoThrow(try validator.validateResponseIntegrity(data, expectedChecksum: expected))
    }

    func testValidateResponseIntegrity_wrongChecksum_throws() {
        let data = Data("hello world".utf8)
        XCTAssertThrowsError(try validator.validateResponseIntegrity(data, expectedChecksum: "deadbeef")) { error in
            if case ValidationError.checksumMismatch = error {
                // OK
            } else {
                XCTFail("Expected .checksumMismatch, got \(error)")
            }
        }
    }
}
