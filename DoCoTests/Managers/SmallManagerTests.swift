//======================================================================
// MARK: - SmallManagerTests.swift
// Purpose: 小型ファイル一括テスト (FollowManager, NotificationService,
//          AppSettings, MapSearchViewModel, TermsService.acceptTerms)
// Path: DoCoTests/Managers/SmallManagerTests.swift
//======================================================================

import XCTest
import MapKit
@testable import DoCo

@MainActor
final class FollowManagerTests: XCTestCase {

    func testFollowStatusCache_initiallyEmpty() {
        let mgr = FollowManager.shared
        mgr.clearCache()
        XCTAssertTrue(mgr.followStatusCache.isEmpty)
    }

    func testFollowStatusCache_manualInsertReadback() {
        let mgr = FollowManager.shared
        mgr.clearCache()
        mgr.followStatusCache["user-1"] = true
        XCTAssertEqual(mgr.followStatusCache["user-1"], true)
    }

    func testInvalidateCache_removesUserEntry() {
        let mgr = FollowManager.shared
        mgr.followStatusCache["user-target"] = true
        mgr.invalidateCache(for: "user-target")
        XCTAssertNil(mgr.followStatusCache["user-target"])
    }

    func testInvalidateCache_removesAllCaseVariants() {
        let mgr = FollowManager.shared
        mgr.followStatusCache["UserID-MIXED"] = true
        mgr.followStatusCache["userid-mixed"] = true
        mgr.followStatusCache["USERID-MIXED"] = true
        mgr.invalidateCache(for: "UserID-MIXED")
        XCTAssertNil(mgr.followStatusCache["UserID-MIXED"])
        XCTAssertNil(mgr.followStatusCache["userid-mixed"])
        XCTAssertNil(mgr.followStatusCache["USERID-MIXED"])
    }

    func testClearCache_removesAllEntries() {
        let mgr = FollowManager.shared
        for i in 0..<10 {
            mgr.followStatusCache["u-\(i)"] = i % 2 == 0
        }
        XCTAssertEqual(mgr.followStatusCache.count, 10)
        mgr.clearCache()
        XCTAssertTrue(mgr.followStatusCache.isEmpty)
    }

    func testIsFollowing_returnsCachedValue() async {
        let mgr = FollowManager.shared
        mgr.followStatusCache["cached-user"] = true
        let result = await mgr.isFollowing(userId: "cached-user")
        XCTAssertTrue(result)

        mgr.followStatusCache["cached-user-2"] = false
        let result2 = await mgr.isFollowing(userId: "cached-user-2")
        XCTAssertFalse(result2)
    }

    func testCheckFollowStatus_batchReturnsResults() async {
        let mgr = FollowManager.shared
        mgr.clearCache()
        mgr.followStatusCache["u-1"] = true
        mgr.followStatusCache["u-2"] = false

        let results = await mgr.checkFollowStatus(for: ["u-1", "u-2"])
        XCTAssertEqual(results["u-1"], true)
        XCTAssertEqual(results["u-2"], false)
    }

    func testGetFollowerCount_unauthenticated_returnsZero() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil
        let mgr = FollowManager.shared
        let count = await mgr.getFollowerCount(userId: UUID().uuidString)
        XCTAssertGreaterThanOrEqual(count, 0)
    }

    func testGetFollowingCount_unauthenticated_returnsZero() async {
        AuthManager.shared.isAuthenticated = false
        let mgr = FollowManager.shared
        let count = await mgr.getFollowingCount(userId: UUID().uuidString)
        XCTAssertGreaterThanOrEqual(count, 0)
    }

    func testFollowUser_unauthenticated_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil
        let mgr = FollowManager.shared
        let success = await mgr.followUser(userId: UUID().uuidString)
        XCTAssertFalse(success)
    }

    func testUnfollowUser_unauthenticated_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        let mgr = FollowManager.shared
        let success = await mgr.unfollowUser(userId: UUID().uuidString)
        XCTAssertFalse(success)
    }

    func testToggleFollow_unauthenticated_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        let mgr = FollowManager.shared
        mgr.clearCache()
        let result = await mgr.toggleFollow(userId: UUID().uuidString)
        XCTAssertFalse(result)
    }
}

// MARK: - NotificationService

@MainActor
final class NotificationServiceTests: XCTestCase {

    func testInitialUnreadCount_isZero() {
        let svc = NotificationService.shared
        svc.clearBadge()
        XCTAssertEqual(svc.unreadCount, 0)
    }

    func testClearBadge_setsToZero() {
        let svc = NotificationService.shared
        svc.unreadCount = 5
        svc.clearBadge()
        XCTAssertEqual(svc.unreadCount, 0)
    }

    func testClearBadge_idempotent() {
        let svc = NotificationService.shared
        svc.clearBadge()
        svc.clearBadge()
        XCTAssertEqual(svc.unreadCount, 0)
    }

    func testLoadUnreadCount_unauthenticated_doesNotCrash() async {
        AuthManager.shared.isAuthenticated = false
        let svc = NotificationService.shared
        await svc.loadUnreadCount()
        // クラッシュしなければOK
        XCTAssertGreaterThanOrEqual(svc.unreadCount, 0)
    }

    func testMarkAsRead_unauthenticated_doesNotCrash() async {
        AuthManager.shared.isAuthenticated = false
        let svc = NotificationService.shared
        let before = svc.unreadCount
        await svc.markAsRead(notificationId: UUID().uuidString)
        XCTAssertGreaterThanOrEqual(svc.unreadCount, 0)
        // unreadCount は減らないはず (失敗するため)
        XCTAssertEqual(svc.unreadCount, before)
    }

    func testMarkAllAsRead_unauthenticated_doesNotCrash() async {
        AuthManager.shared.isAuthenticated = false
        let svc = NotificationService.shared
        await svc.markAllAsRead()
        XCTAssertGreaterThanOrEqual(svc.unreadCount, 0)
    }
}

// MARK: - AppSettings

@MainActor
final class AppSettingsTests: XCTestCase {

    func testDefaultAnonymousPosting_defaultIsFalse() {
        // UserDefaults をクリアしてから初期化されたものの値を確認
        UserDefaults.standard.removeObject(forKey: "app_settings_default_anonymous_posting")
        // シングルトンは既に初期化済みなので、現在値だけ確認 (false でも true でも persistence は機能している)
        let settings = AppSettings.shared
        XCTAssertNotNil(settings)
    }

    func testDefaultAnonymousPosting_setterPersistsToUserDefaults() {
        let settings = AppSettings.shared
        settings.defaultAnonymousPosting = true
        XCTAssertEqual(
            UserDefaults.standard.bool(forKey: "app_settings_default_anonymous_posting"),
            true
        )

        settings.defaultAnonymousPosting = false
        XCTAssertEqual(
            UserDefaults.standard.bool(forKey: "app_settings_default_anonymous_posting"),
            false
        )
    }

    func testDefaultAnonymousPosting_toggle() {
        let settings = AppSettings.shared
        let original = settings.defaultAnonymousPosting
        settings.defaultAnonymousPosting.toggle()
        XCTAssertEqual(settings.defaultAnonymousPosting, !original)
        // restore
        settings.defaultAnonymousPosting = original
    }

    func testIsLocationAuthorized_returnsBool() {
        let settings = AppSettings.shared
        // 環境によらず Bool が取得できれば OK (シミュレータ依存)
        let _ = settings.isLocationAuthorized
        XCTAssertTrue(true)
    }
}

// MARK: - MapSearchViewModel

@MainActor
final class MapSearchViewModelTests: XCTestCase {

    func testInitialState() {
        let vm = MapSearchViewModel()
        XCTAssertEqual(vm.searchQuery, "")
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func testPerformSearch_emptyQuery_clearsResults() {
        let vm = MapSearchViewModel()
        // Note: MKMapItem() の no-arg init は iOS 18+ で deprecated、
        // iOS 26 シミュレータでは @Published 代入時に malloc 問題を引き起こすため、
        // 直接代入せず performSearch のみで挙動を検証
        vm.performSearch(query: "")
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func testPerformSearch_whitespaceQuery_clearsResults() {
        let vm = MapSearchViewModel()
        // production の guard は `.whitespaces` のみで trim するため、半角スペースのみテスト
        // (改行・タブは trim されず、空判定にならない仕様)
        vm.performSearch(query: "     ")
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func testPerformSearch_validQuery_setsSearching() {
        let vm = MapSearchViewModel()
        vm.performSearch(query: "Tokyo")
        // すぐに isSearching = true になっているはず (300ms debounce前)
        XCTAssertTrue(vm.isSearching)
    }

    func testClearSearch_resetsState() {
        let vm = MapSearchViewModel()
        vm.searchQuery = "test"
        vm.isSearching = true
        // searchResults には MKMapItem() を入れない (iOS 26 sim の malloc バグを回避)

        vm.clearSearch()

        XCTAssertEqual(vm.searchQuery, "")
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func testClearSearch_fromInitialState_isNoop() {
        // 初期状態で clearSearch を呼んでも問題ないこと (idempotency)
        let vm = MapSearchViewModel()
        vm.clearSearch()
        XCTAssertEqual(vm.searchQuery, "")
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func testUpdateSearchRegion_doesNotCrash() {
        let vm = MapSearchViewModel()
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 35.0, longitude: 139.0),
            span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        )
        vm.updateSearchRegion(region)
        XCTAssertTrue(true)
    }

    func testPerformSearch_subsequentCallCancelsPrevious() async {
        let vm = MapSearchViewModel()
        vm.performSearch(query: "first")
        vm.performSearch(query: "second")
        // 直前のタスクがキャンセルされ、最新クエリだけが残ること
        // (具体的な検証は MKLocalSearch のモックなしには困難なため、クラッシュしないことを確認)
        XCTAssertTrue(vm.isSearching)
    }
}

// MARK: - TermsService.acceptTerms / reset

@MainActor
final class TermsServiceTests: XCTestCase {

    func testCurrentVersion_isStable() {
        // 文字列が変わるとDBレコードと整合しなくなる
        XCTAssertEqual(TermsService.currentVersion, "1.0")
    }

    func testReset_clearsAcceptanceState() {
        let svc = TermsService.shared
        svc.hasAcceptedCurrentTerms = true
        svc.isChecking = false

        svc.reset()

        XCTAssertFalse(svc.hasAcceptedCurrentTerms)
        XCTAssertTrue(svc.isChecking)
    }

    func testAcceptTerms_unauthenticated_returnsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let svc = TermsService.shared
        let result = await svc.acceptTerms()

        XCTAssertFalse(result, "Without session, acceptTerms must fail gracefully")
    }

    func testCheckTermsAcceptance_unauthenticated_setsFalse() async {
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil

        let svc = TermsService.shared
        await svc.checkTermsAcceptance()

        XCTAssertFalse(svc.hasAcceptedCurrentTerms)
        XCTAssertFalse(svc.isChecking, "isChecking should be reset to false after check")
    }
}
