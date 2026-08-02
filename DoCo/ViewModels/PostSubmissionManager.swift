//======================================================================
// MARK: - PostSubmissionManager.swift
// Purpose: Background post submission with failure surfacing and retry
// Path: DoCo/ViewModels/PostSubmissionManager.swift
//======================================================================

import Foundation
import Combine
import CoreLocation

//###########################################################################
// MARK: - Post Submission Manager
// Function: PostSubmissionManager
// Overview: Owns the async post upload after CreatePostView dismisses,
//           so failures survive the view and can be shown app-wide
// Processing: Submit in background → On failure keep payload → Publish
//             failure for top-level toast → Retry or discard on demand
//###########################################################################

@MainActor
final class PostSubmissionManager: ObservableObject {
    static let shared = PostSubmissionManager()

    /// 投稿UIが閉じた後も再試行できるよう、送信内容を保持する
    struct PendingPost {
        let content: String
        let imageData: Data?
        let location: CLLocationCoordinate2D
        let locationName: String?
        let isAnonymous: Bool
    }

    // MARK: - Published Properties
    /// 直近で失敗した投稿（nilでなければ失敗トーストを表示）
    @Published var failedPost: PendingPost?
    @Published var failureMessage: String = ""
    @Published var isSubmitting: Bool = false

    // MARK: - Dependencies
    private let postManager: PostManager
    private let logger = SecureLogger.shared

    private convenience init() {
        self.init(postManager: PostManager.shared)
    }

    init(postManager: PostManager) {
        self.postManager = postManager
    }

    // MARK: - Submission

    /// 投稿UIを閉じた直後に呼ぶ。失敗時は failedPost に保持して通知する
    func submit(_ post: PendingPost) {
        // 新しい投稿を送るときは古い失敗通知を破棄する
        failedPost = nil
        Task { await send(post) }
    }

    func retry() {
        guard let post = failedPost, !isSubmitting else { return }
        failedPost = nil
        Task { await send(post) }
    }

    func dismissFailure() {
        failedPost = nil
    }

    private func send(_ post: PendingPost) async {
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            try await postManager.createPost(
                content: post.content,
                imageData: post.imageData,
                location: post.location,
                locationName: post.locationName,
                isAnonymous: post.isAnonymous
            )
            logger.info("Post created successfully")
        } catch {
            logger.error("Failed to create post: \(error.localizedDescription)")
            failureMessage = error.localizedDescription
            failedPost = post
        }
    }
}
