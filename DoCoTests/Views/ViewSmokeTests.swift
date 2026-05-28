//======================================================================
// MARK: - ViewSmokeTests.swift
// Purpose: SwiftUI View のレンダリング smoke test。
//          UIHostingController で実際に body / レイアウトを実行することで
//          View 内のコードがカバレッジに計上される。
// Path: DoCoTests/Views/ViewSmokeTests.swift
//======================================================================

import XCTest
import SwiftUI
import CoreLocation
@testable import DoCo

@MainActor
final class ViewSmokeTests: XCTestCase {

    // MARK: - Helper

    /// View を UIHostingController + UIWindow で実際にレンダリングして body 評価を強制する
    /// UIWindow に attach しないと SwiftUI の body は評価されないためカバレッジに計上されない
    private func render<V: View>(_ view: V) {
        let configured = view
            .environmentObject(AuthManager.shared)
            .environmentObject(PostManager.shared)
            .environmentObject(AppSettings.shared)
            .environmentObject(BlockService.shared)
            .environmentObject(NotificationService.shared)
            .environmentObject(ReportService.shared)
            .environmentObject(TermsService.shared)
            .environmentObject(FollowManager.shared)

        let host = UIHostingController(rootView: configured)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        // RunLoop を1回回すことで非同期な onAppear / Task ブロックの開始まで踏ませる
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        // クリーンアップ
        window.isHidden = true
    }

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.currentUser = nil
    }

    // MARK: - Legal Views (静的、確実に動く)

    func testRender_CommunityGuidelinesView() {
        render(CommunityGuidelinesView())
    }

    func testRender_ContentModerationPolicyView() {
        render(ContentModerationPolicyView())
    }

    func testRender_PrivacyPolicyView() {
        render(PrivacyPolicyView())
    }

    func testRender_TermsOfServiceView() {
        render(TermsOfServiceView())
    }

    func testRender_CommercialTransactionsView() {
        render(CommercialTransactionsView())
    }

    func testRender_EULAAcceptanceView() {
        render(EULAAcceptanceView())
    }

    // MARK: - Settings (single-binding)

    func testRender_SettingsView() {
        render(SettingsView(isPresented: .constant(true), showingAuth: .constant(false)))
    }

    func testRender_PrivacySettingsView() {
        render(PrivacySettingsView())
    }

    // MARK: - Profile

    func testRender_FollowRequestsView() {
        render(FollowRequestsView())
    }

    // MARK: - Auth Views

    func testRender_SignInView() {
        render(SignInView())
    }

    func testRender_SignUpView() {
        render(SignUpView())
    }

    func testRender_SignUpFlowView() {
        render(SignUpFlowView())
    }

    func testRender_EmailVerificationView() {
        render(EmailVerificationView(email: "test@example.com"))
    }

    func testRender_SignUpPasswordSetupView() {
        render(SignUpPasswordSetupView(email: "test@example.com"))
    }

    func testRender_SignUpVerificationView() {
        render(SignUpVerificationView(email: "test@example.com"))
    }

    func testRender_EmailPasswordStepView() {
        render(EmailPasswordStepView(
            email: .constant(""),
            password: .constant(""),
            onNext: {}
        ))
    }

    // MARK: - Notifications

    func testRender_NotificationListView() {
        render(NotificationListView())
    }

    // MARK: - Post Components

    func testRender_PostCard_withSamplePost() {
        let post = Post(
            id: UUID(),
            createdAt: Date(),
            location: CLLocationCoordinate2D(latitude: 35.6, longitude: 139.7),
            locationName: "Shibuya",
            text: "Test post content",
            authorName: "Test User",
            authorId: UUID().uuidString
        )
        render(PostCard(post: post))
    }

    func testRender_PostCard_anonymousPost() {
        let post = Post(
            id: UUID(),
            createdAt: Date(),
            location: CLLocationCoordinate2D(latitude: 35.6, longitude: 139.7),
            locationName: "Shibuya",
            text: "Anonymous post",
            authorName: "Anonymous",
            authorId: UUID().uuidString,
            isAnonymous: true
        )
        render(PostCard(post: post))
    }

    func testRender_PostCard_expiredPost() {
        let oldDate = Date().addingTimeInterval(-(8 * 24 * 60 * 60))
        let post = Post(
            id: UUID(),
            createdAt: oldDate,
            location: CLLocationCoordinate2D(latitude: 35.6, longitude: 139.7),
            text: "Expired post",
            authorName: "User",
            authorId: UUID().uuidString
        )
        render(PostCard(post: post))
    }

    // MARK: - Report View (UGC compliance)

    func testRender_ReportView_postTarget() {
        render(ReportView(targetType: "post", targetId: UUID().uuidString))
    }

    func testRender_ReportView_userTarget() {
        render(ReportView(targetType: "user", targetId: UUID().uuidString))
    }

    // MARK: - Container

    func testRender_ContentView_unauthenticated() {
        render(ContentView())
    }

    // MARK: - Post Detail (needs isPresented)

    func testRender_PostDetailView() {
        let post = Post(
            location: CLLocationCoordinate2D(latitude: 35.6, longitude: 139.7),
            text: "Detail test",
            authorName: "Test",
            authorId: UUID().uuidString
        )
        render(PostDetailView(post: post, isPresented: .constant(true)))
    }

    // MARK: - User Search

    func testRender_UserSearchView() {
        render(UserSearchView())
    }

    // MARK: - Edit Profile / Account

    func testRender_EditProfileView() {
        render(EditProfileView())
    }

    func testRender_EditUserIDView() {
        render(EditUserIDView(currentUserID: "test_user", onSave: { _ in }))
    }

    func testRender_AccountSettingsView() {
        render(AccountSettingsView())
    }

    // MARK: - Follow List

    func testRender_FollowListView_followers() {
        render(FollowListView(
            userId: UUID().uuidString,
            listType: .followers,
            selectedUserIdForProfile: .constant(nil)
        ))
    }

    func testRender_FollowListView_following() {
        render(FollowListView(
            userId: UUID().uuidString,
            listType: .following,
            selectedUserIdForProfile: .constant(nil)
        ))
    }

    // MARK: - TabBarProfileView (3,360行 - 最大の0%ファイル)

    func testRender_TabBarProfileView_currentUser() {
        render(TabBarProfileView())
    }

    func testRender_TabBarProfileView_otherUser() {
        render(TabBarProfileView(userId: UUID().uuidString))
    }
}
