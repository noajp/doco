//======================================================================
// MARK: - ProfileImageCacheManagerTests.swift
// Purpose: ProfileImageCacheManager のキャッシュ意味論をネットワーク非依存で検証。
//          （キャッシュヒット経路は URLSession 注入が必要なため本バッチでは対象外）
// Path: DoCoTests/Features/ProfileImageCacheManagerTests.swift
//======================================================================

import XCTest
import UIKit
@testable import DoCo

@MainActor
final class ProfileImageCacheManagerTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        ProfileImageCacheManager.shared.clearCache()
    }

    override func tearDown() async throws {
        ProfileImageCacheManager.shared.clearCache()
        try await super.tearDown()
    }

    func testGetCachedImage_unknownUser_returnsNil() {
        XCTAssertNil(ProfileImageCacheManager.shared.getCachedImage(for: "no-such-user"))
    }

    func testGetImage_nilURL_returnsNilWithoutCaching() async {
        let mgr = ProfileImageCacheManager.shared
        let result = await mgr.getImage(for: nil, userId: "user-1")
        XCTAssertNil(result)
        XCTAssertNil(mgr.getCachedImage(for: "user-1"), "nil URL ではキャッシュを汚染しない")
    }

    func testGetImage_emptyURL_returnsNil() async {
        let result = await ProfileImageCacheManager.shared.getImage(for: "", userId: "user-2")
        XCTAssertNil(result)
    }

    func testClearCache_emptiesPublishedCache() {
        let mgr = ProfileImageCacheManager.shared
        mgr.clearCache()
        XCTAssertTrue(mgr.cachedImages.isEmpty)
        XCTAssertNil(mgr.getCachedImage(for: "anyone"))
    }
}
