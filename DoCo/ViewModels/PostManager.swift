import Foundation
import CoreLocation
import UIKit
import Combine

//======================================================================
// MARK: - PostManager.swift
// Purpose: Thin facade for post operations, delegating to PostService
// Path: DoCo/ViewModels/PostManager.swift
//======================================================================

@MainActor
class PostManager: PostServiceProtocol {
    static let shared = PostManager()

    @Published var posts: [Post] = []
    @Published var isLoading = false
    @Published var error: String?

    // MARK: - Dependencies
    private let postService: PostService
    private let likeService: SupabaseService
    private let authService: any AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization (with DI support for testing)

    /// Initialize with default singletons (production use)
    private convenience init() {
        self.init(
            postService: PostService.shared,
            likeService: SupabaseService.shared,
            authService: AuthManager.shared
        )
    }

    /// Initialize with injected dependencies (testing use)
    init(postService: PostService, likeService: SupabaseService, authService: any AuthServiceProtocol) {
        self.postService = postService
        self.likeService = likeService
        self.authService = authService

        // Observe PostService's published properties
        postService.$posts.assign(to: &$posts)
        postService.$isLoading.assign(to: &$isLoading)
        postService.$error.assign(to: &$error)
    }

    // MARK: - Fetch Operations

    func fetchPosts() async {
        await postService.fetchPosts()
    }

    /// Fetch posts within a geographic bounding box
    func fetchPostsInBounds(
        minLat: Double,
        maxLat: Double,
        minLng: Double,
        maxLng: Double,
        zoomLevel: Double
    ) async {
        await postService.fetchPostsInBounds(
            minLat: minLat,
            maxLat: maxLat,
            minLng: minLng,
            maxLng: maxLng,
            zoomLevel: zoomLevel
        )
    }

    func createPost(
        content: String,
        imageData: Data?,
        location: CLLocationCoordinate2D,
        locationName: String?,
        isAnonymous: Bool = false
    ) async throws {
        // 認証状態を確認
        guard authService.isAuthenticated else {
            throw AuthError.userNotAuthenticated
        }

        // 文字数制限チェックとトリミング
        let maxLength = 60  // 画像の有無に関わらず60文字まで
        let trimmedContent = content.count > maxLength ? String(content.prefix(maxLength)) : content

        // コンテンツの検証とサニタイズ
        let sanitizedContent: String
        if trimmedContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData != nil {
            // 写真のみの投稿の場合
            sanitizedContent = ""
        } else {
            // テキストがある場合は通常の検証
            let contentValidation = InputValidator.validatePostContent(trimmedContent)
            guard contentValidation.isValid, let validatedContent = contentValidation.value else {
                throw AuthError.invalidInput(contentValidation.errorMessage ?? "投稿内容が無効です")
            }
            sanitizedContent = validatedContent
        }

        // 投稿内容が空でないか確認（テキストまたは写真が必要）
        if sanitizedContent.isEmpty && imageData == nil {
            throw AuthError.invalidInput("投稿にはテキストまたは写真が必要です")
        }

        // 位置情報名のサニタイズ
        let sanitizedLocationName = locationName.map { InputValidator.sanitizeText($0, maxLength: 100) }

        // Use PostService to create post with proper validation
        // Don't pass userId - let PostService get it from session
        let success = await postService.createPost(
            content: sanitizedContent,
            imageData: imageData,
            latitude: location.latitude,
            longitude: location.longitude,
            locationName: sanitizedLocationName,
            isAnonymous: isAnonymous
        )

        if !success {
            let errorMessage = postService.error ?? "不明なエラー"
            throw AuthError.invalidInput("投稿の作成に失敗しました: \(errorMessage)")
        }

        // 投稿成功後、最新の投稿リストを取得
        await fetchPosts()
    }

    func deletePost(_ postId: UUID) async -> Bool {
        return await postService.deletePost(postId)
    }

    // MARK: - Like Operations

    func toggleLike(for postId: UUID) async -> Bool {
        guard let userIdString = authService.currentUser?.id else {
            return false
        }
        return await likeService.toggleLike(postId: postId, userId: userIdString)
    }

    func updatePosts(_ newPosts: [Post]) {
        self.posts = newPosts
    }
}
