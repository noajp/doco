//======================================================================
// MARK: - CreatePostViewModel.swift
// Purpose: Business logic for post creation
// Path: DoCo/ViewModels/CreatePostViewModel.swift
//======================================================================

import SwiftUI
import Combine
import CoreLocation
import UIKit

//###########################################################################
// MARK: - Create Post ViewModel
// Function: CreatePostViewModel
// Overview: Manages post creation state and business logic
// Processing: Handle input → Validate → Process image → Create post → Handle errors
//###########################################################################

@MainActor
class CreatePostViewModel: ObservableObject {
    // MARK: - Published Properties
    @Published var postText: String = ""
    @Published var showError: Bool = false
    @Published var errorMessage: String = ""
    @Published var showingLocationPermissionAlert: Bool = false
    @Published var postLocation: CLLocationCoordinate2D?
    @Published var areaName: String = ""
    @Published var showPrivacyDropdown: Bool = false
    @Published var selectedPrivacyType: PostPrivacyType = .publicPost
    @Published var isSubmitting: Bool = false
    @Published var showingCamera: Bool = false
    @Published var selectedImageData: Data?
    @Published var selectedImageIsPortrait: Bool = false
    /// 選択中画像の縦横比（height / width）。プレビューを実比率で表示するために保持
    @Published var selectedImageAspectRatio: CGFloat = 0.75
    @Published var capturedImage: UIImage?
    @Published var isLoadingLocation: Bool = false
    @Published var currentLocationName: String?

    // MARK: - Dependencies
    private let authManager = AuthManager.shared
    private let postManager = PostManager.shared
    private let logger = SecureLogger.shared

    // MARK: - Constants
    private let maxTextLength: Int = 60 // Max single-byte characters (60 * 0.5 = 30.0 weighted)
    private let maxWeightedCount: Double = 30.0 // Max weighted character count

    //###########################################################################
    // MARK: - Computed Properties
    // Function: Validation and UI state calculations
    // Overview: Calculate button states, character counts, and validation results
    // Processing: Check conditions → Apply business rules → Return computed value
    //###########################################################################

    var isButtonDisabled: Bool {
        postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || weightedCharacterCount > maxWeightedCount
    }

    var isPostActionEnabled: Bool {
        !postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && weightedCharacterCount <= maxWeightedCount && !isSubmitting
    }

    var weightedCharacterCount: Double {
        postText.reduce(0.0) { count, character in
            let scalar = character.unicodeScalars.first
            guard let unicodeScalar = scalar else { return count + 1.0 }

            // 日本語（ひらがな、カタカナ、漢字）、中国語、韓国語
            let isAsianCharacter = (0x3040...0x309F).contains(unicodeScalar.value) || // ひらがな
                                   (0x30A0...0x30FF).contains(unicodeScalar.value) || // カタカナ
                                   (0x4E00...0x9FFF).contains(unicodeScalar.value) || // 漢字
                                   (0xAC00...0xD7AF).contains(unicodeScalar.value)    // ハングル

            return count + (isAsianCharacter ? 1.0 : 0.5)
        }
    }

    //###########################################################################
    // MARK: - Post Creation
    // Function: createPost
    // Overview: Create and submit a new post with text, image, and location
    // Processing: Validate input → Process image → Get location → Submit to PostManager → Handle result
    //###########################################################################

    func createPost(completion: @escaping (Bool) -> Void) {
        guard isPostActionEnabled else {
            logger.warning("Post creation attempted with invalid state")
            completion(false)
            return
        }

        guard authManager.currentUser?.id != nil else {
            showError(message: "User not authenticated")
            completion(false)
            return
        }

        isSubmitting = true

        Task {
            do {
                // Prepare image data
                var finalImageData: Data?
                if let imageData = selectedImageData {
                    if let uiImage = UIImage(data: imageData) {
                        if let croppedImage = cropToSquare(image: uiImage) {
                            finalImageData = croppedImage.jpegData(compressionQuality: 0.8)
                        }
                    }
                }

                // Validate location
                guard let location = postLocation else {
                    await MainActor.run {
                        showError(message: "位置情報が取得できませんでした")
                        isSubmitting = false
                    }
                    completion(false)
                    return
                }

                // Create post
                let isAnonymous = (selectedPrivacyType == .anonymous)

                try await postManager.createPost(
                    content: postText,
                    imageData: finalImageData,
                    location: location,
                    locationName: areaName.isEmpty ? nil : areaName,
                    isAnonymous: isAnonymous
                )

                await MainActor.run {
                    logger.info("Post created successfully")
                    isSubmitting = false
                    resetForm()
                    completion(true)
                }
            } catch {
                await MainActor.run {
                    logger.error("Failed to create post: \(error.localizedDescription)")
                    showError(message: "投稿の作成に失敗しました: \(error.localizedDescription)")
                    isSubmitting = false
                    completion(false)
                }
            }
        }
    }

    //###########################################################################
    // MARK: - Image Processing
    // Function: cropToSquare
    // Overview: Crop image to square aspect ratio for consistent post display
    // Processing: Calculate crop rect → Apply crop → Return processed image
    //###########################################################################

    /// 撮影/注入された画像を投稿用に整えてセットする（縮小＋回転正規化＋縦横判定）。
    /// プレビューとカードの高さは縦写真かどうかで変わるため、必ずここを通すこと。
    func setSelectedImage(_ image: UIImage) {
        let resized = image.resizedToFit(maxDimension: 2048)
        selectedImageIsPortrait = resized.size.height > resized.size.width
        selectedImageAspectRatio = resized.size.width > 0
            ? resized.size.height / resized.size.width
            : 0.75
        selectedImageData = resized.jpegData(compressionQuality: 0.8)
    }

    func cropToSquare(image: UIImage) -> UIImage? {
        // 共有実装（UIImage+Extensions）に委譲。EXIF回転を正規化してから
        // 切り抜くので、カメラ撮影写真でも位置ズレ・横向き化しない。
        return image.croppedToSquare()
    }

    //###########################################################################
    // MARK: - Helper Methods
    // Function: showError, resetForm
    // Overview: Utility functions for error handling and form reset
    // Processing: Set error state or clear all form fields
    //###########################################################################

    private func showError(message: String) {
        errorMessage = message
        showError = true
    }

    private func resetForm() {
        postText = ""
        selectedImageData = nil
        capturedImage = nil
        areaName = ""
        selectedPrivacyType = .publicPost
        isLoadingLocation = false
        currentLocationName = nil
    }
}
