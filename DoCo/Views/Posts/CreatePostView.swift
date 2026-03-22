//======================================================================
// MARK: - CreatePostView.swift
// Function: Post Creation View
// Overview: Full-screen post creation with text, image, location, and privacy options
// Processing: Capture input → Validate content → Get location → Upload image → Create post → Dismiss
//======================================================================
import SwiftUI
import UIKit
import CoreLocation
import MapKit

//###########################################################################
// MARK: - Post Privacy Types
// Function: PostPrivacyType
// Overview: Privacy options for post visibility
// Processing: publicPost (visible to all) | anonymous (hide author identity)
//###########################################################################

enum PostPrivacyType: Equatable, Sendable {
    case publicPost
    case anonymous
}

//###########################################################################
// MARK: - Create Post View
// Function: CreatePostView
// Overview: Main post creation interface with camera, text input, and privacy controls
// Processing: Initialize state → Render UI → Handle user input → Validate → Submit post
//###########################################################################

struct CreatePostView: View {
    @Binding var isPresented: Bool
    @ObservedObject var mapManager: MapManager
    let initialLocation: CLLocationCoordinate2D? // Add parameter for exact post location

    @StateObject private var viewModel = CreatePostViewModel()
    @StateObject private var mapLocationService = MapLocationService()
    @EnvironmentObject var appSettings: AppSettings

    private let logger = SecureLogger.shared

    // カスタムデザイン用の色定義
    private let customBlack = MinimalDesign.Colors.background

    
    var body: some View {
        ZStack {
            GeometryReader { geometry in
                ZStack {
                    // Popup content with speech bubble design
                    GlassEffectContainer {
                        VStack(spacing: 0) {
                            // Main card with rounded corners
                            VStack(spacing: 0) {
                                postCreationView
                            }
                            .frame(width: 320, height: viewModel.selectedImageData != nil ? 450 : 250)
                            .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
                            )

                            // Simple triangle tail below card
                            Triangle()
                                .fill(Color.clear)
                                .frame(width: 50, height: 25)
                                .glassEffect(.clear, in: Triangle())
                                .rotationEffect(.degrees(180))
                                .offset(y: -1) // Slight overlap to hide seam
                        }
                    }
                    .shadow(radius: 10)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 1.8) // 画面の中央やや下に固定
                    .ignoresSafeArea(.keyboard) // キーボードが表示されてもカードを動かさない
                }
            }

            // Privacy selection popup from bottom - outside GeometryReader
            if viewModel.showPrivacyDropdown {
                Color.clear // Transparent background
                    .ignoresSafeArea(.all)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            viewModel.showPrivacyDropdown = false
                        }
                    }

                VStack(spacing: 0) {
                    Spacer()
                    privacyPopupContent
                        .ignoresSafeArea(edges: .bottom)
                }
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: viewModel.showPrivacyDropdown)
        .onDisappear {
            // Clean up when popup closes
            mapManager.draftPostCoordinate = nil
            viewModel.postLocation = nil
        }
        .alert("エラー", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
        .alert(LocalizedStrings.locationPermissionTitle, isPresented: $viewModel.showingLocationPermissionAlert) {
            Button(LocalizedStrings.openSettings) {
                if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsUrl)
                }
            }
            Button(LocalizedStrings.cancel, role: .cancel) {}
        } message: {
            Text(LocalizedStrings.locationPermissionMessage)
        }
        .fullScreenCover(isPresented: $viewModel.showingCamera) {
            CameraPreviewView(capturedImage: $viewModel.capturedImage)
        }
        .onChange(of: viewModel.capturedImage) { _, newImage in
            if let image = newImage {
                logger.info("Image captured, processing...")
                // 画像を正方形にクロップして角丸を適用
                if let croppedImage = cropToSquare(image: image) {
                    viewModel.selectedImageData = croppedImage.jpegData(compressionQuality: 0.8)
                }
                // 画像処理後にcapturedImageをリセット
                viewModel.capturedImage = nil
                viewModel.showingCamera = false

                logger.info("Image processed, privacy type: \(viewModel.selectedPrivacyType)")

                // 公開投稿の場合、位置情報取得を開始
                if viewModel.selectedPrivacyType == .publicPost {
                    logger.info("Starting location fetch for public post")
                    Task {
                        await fetchLocationName()
                    }
                } else {
                    logger.info("Skipping location fetch - privacy type is anonymous")
                }
            }
        }
        .onChange(of: viewModel.selectedImageData) { oldValue, newValue in
            // 画像が追加された時に位置情報取得を開始（プライバシー設定に関わらず）
            if oldValue == nil && newValue != nil && viewModel.selectedPrivacyType == .publicPost {
                logger.info("Image data changed, starting location fetch")
                Task {
                    await fetchLocationName()
                }
            }
        }
        .onAppear {
            // CreatePostViewが表示されたことを通知
            mapManager.isCreatePostViewVisible = true

            // Use initial location if provided
            if let initial = initialLocation {
                viewModel.postLocation = initial
            }

            // 吹き出しの先端の位置で住所を取得
            Task {
                let tailCoordinate = await calculateTailCoordinate()
                await fetchLocationName(for: tailCoordinate)
            }
        }
        .onDisappear {
            // CreatePostViewが非表示になったことを通知
            mapManager.isCreatePostViewVisible = false
        }
        .onChange(of: mapManager.isMapMoving) { oldValue, newValue in
            // マップが動き始めた時
            if !oldValue && newValue {
                viewModel.isLoadingLocation = true
                viewModel.currentLocationName = nil
            }
            // マップが止まった時
            else if oldValue && !newValue {
                // 吹き出しの先端の座標を取得
                Task {
                    let tailCoordinate = await calculateTailCoordinate()
                    await fetchLocationName(for: tailCoordinate)
                }
            }
        }
    }

    // 吹き出しの先端の座標を計算
    @MainActor
    private func calculateTailCoordinate() async -> CLLocationCoordinate2D {
        // UIScreen.main.boundsで画面サイズを取得
        let screenHeight = await UIScreen.main.bounds.height

        // カードの高さ（画像あり: 420, なし: 250）+ 三角の高さ（25）
        let cardHeight: CGFloat = viewModel.selectedImageData != nil ? 450 : 250
        let tailHeight: CGFloat = 25

        // カードの位置は画面の中央やや下（y: screenHeight / 1.8）
        let cardCenterY = screenHeight / 1.8

        // 吹き出しの先端は、カードの下端 + 三角の高さ分下
        let tailTipY = cardCenterY + (cardHeight / 2) + tailHeight

        // 画面中央から吹き出し先端までのオフセット
        let offsetFromCenter = tailTipY - (screenHeight / 2)

        // マップ座標に変換
        return mapManager.coordinateOffset(verticalPixels: offsetFromCenter, screenHeight: screenHeight)
    }

    // MARK: - Post Creation View
    private var postCreationView: some View {
        VStack(spacing: 0) {
            headerView
            textInputView
            Spacer()
            bottomSectionView
        }
        .transition(.move(edge: .leading).combined(with: .opacity))
    }
    
    // MARK: - Header View
    private var headerView: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 320, height: 32)
            .overlay(alignment: .topLeading) {
                headerCloseButton
                    .padding(.leading, 10)
                    .padding(.top, 8)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 8) {
                    circularProgressCounter
                    postActionButton
                }
                .padding(.trailing, 14)
                .padding(.top, 8)
            }
    }

    private var headerCloseButton: some View {
        Button(action: {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            isPresented = false
        }) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.black.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.22), radius: 6, x: 0, y: 4)
        .accessibilityLabel(Text("投稿を閉じる"))
    }

    private var postActionButton: some View {
        Button(action: {
            logger.info("POST button pressed")
            logger.info("Post validation - hasImage=\(viewModel.selectedImageData != nil), textLength=\(viewModel.postText.count)")

            // 画像がある場合はテキストなしでもOK
            let hasValidContent = viewModel.selectedImageData != nil || (!viewModel.postText.isEmpty && viewModel.weightedCharacterCount <= 60)
            guard hasValidContent else {
                logger.warning("POST validation failed - no valid content")
                return
            }
            createPost()
        }) {
            Text("POST")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(viewModel.isLoadingLocation ? .gray : .black)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .background(
            Group {
                if viewModel.isLoadingLocation {
                    Color.gray.opacity(0.3)
                } else {
                    simpleWhiteBackground
                }
            }
        )
        .clipShape(Capsule())
        .disabled(viewModel.isLoadingLocation)
    }

    private var simpleWhiteBackground: some View {
        Capsule()
            .fill(.white.opacity(0.95))
            .shadow(color: .black.opacity(0.15), radius: 3, x: 0, y: 2)
    }

    // MARK: - Circular Progress Counter
    private var circularProgressCounter: some View {
        let progress = min(viewModel.weightedCharacterCount / 60, 1.0)
        let isOverLimit = viewModel.weightedCharacterCount > 60
        let isNearLimit = viewModel.weightedCharacterCount >= 60 * 0.9

        return ZStack {
            // 背景の円
            Circle()
                .stroke(Color.white.opacity(0.3), lineWidth: 2.5)

            // プログレスリング
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    isOverLimit ? Color.red :
                    isNearLimit ? Color.orange :
                    Color.white.opacity(0.9),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.2), value: viewModel.weightedCharacterCount)
        }
        .frame(width: 26, height: 26)
    }
    
    
    // MARK: - Text Input View
    private var textInputView: some View {
        VStack(alignment: .trailing, spacing: 4) {
            // 画像プレビュー
            if let imageData = viewModel.selectedImageData, let uiImage = UIImage(data: imageData) {
                VStack(spacing: 4) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 290, height: 218) // 4:3のアスペクト比で横長に
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        // 削除ボタン
                        Button(action: {
                            viewModel.selectedImageData = nil
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                                .background(Circle().fill(.black.opacity(0.6)))
                                .clipShape(Circle())
                        }
                        .padding(8)
                    }

                    // 画像がある時のテキスト入力
                    ZStack(alignment: .topLeading) {
                        if viewModel.postText.isEmpty {
                            Text("What's happening?")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.5))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 8)
                        }

                        TextEditor(text: Binding(
                            get: { viewModel.postText },
                            set: { newValue in
                                // 改行数を2行までに制限
                                let lineCount = newValue.components(separatedBy: "\n").count
                                if lineCount > 2 {
                                    return // 2行を超える改行は無視
                                }
                                // 重み付き文字数制限を適用
                                let newWeightedCount = newValue.reduce(0.0) { count, character in
                                    let scalar = character.unicodeScalars.first
                                    guard let unicodeScalar = scalar else { return count + 1.0 }
                                    let isAsianCharacter = (0x3040...0x309F).contains(unicodeScalar.value) ||
                                                           (0x30A0...0x30FF).contains(unicodeScalar.value) ||
                                                           (0x4E00...0x9FFF).contains(unicodeScalar.value) ||
                                                           (0xAC00...0xD7AF).contains(unicodeScalar.value)
                                    return count + (isAsianCharacter ? 1.0 : 0.5)
                                }
                                if newWeightedCount <= 60 {
                                    viewModel.postText = newValue
                                }
                            }
                        ))
                        .font(.system(size: 14))
                        .foregroundColor(viewModel.weightedCharacterCount > 60 ? .red : .white)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                    }
                    .frame(height: 50)
                }
            } else {
                // 画像がない時のみテキスト入力を表示
                ZStack(alignment: .topLeading) {
                    if viewModel.postText.isEmpty {
                        Text("What's happening?")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.5))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                    }

                    TextEditor(text: Binding(
                        get: { viewModel.postText },
                        set: { newValue in
                            // 改行数を5行までに制限
                            let lineCount = newValue.components(separatedBy: "\n").count
                            if lineCount > 5 {
                                return // 5行を超える改行は無視
                            }
                            // 重み付き文字数制限を適用
                            let newWeightedCount = newValue.reduce(0.0) { count, character in
                                let scalar = character.unicodeScalars.first
                                guard let unicodeScalar = scalar else { return count + 1.0 }
                                let isAsianCharacter = (0x3040...0x309F).contains(unicodeScalar.value) ||
                                                       (0x30A0...0x30FF).contains(unicodeScalar.value) ||
                                                       (0x4E00...0x9FFF).contains(unicodeScalar.value) ||
                                                       (0xAC00...0xD7AF).contains(unicodeScalar.value)
                                return count + (isAsianCharacter ? 1.0 : 0.5)
                            }
                            if newWeightedCount <= 60 {
                                viewModel.postText = newValue
                            }
                        }
                    ))
                    .font(.system(size: 16))
                    .foregroundColor(viewModel.weightedCharacterCount > 60 ? .red : .white)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                }
                .frame(height: 120) // 固定高さでスクロール可能に
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
    
    // MARK: - Bottom Section View
    private var bottomSectionView: some View {
        VStack(spacing: 2) {
            Spacer()

            // 上段: 住所表示（位置情報ボタンのすぐ上）
            HStack(alignment: .center, spacing: 8) {
                // 位置情報表示エリア
                if viewModel.isLoadingLocation {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.8)
                } else if let locationName = viewModel.currentLocationName {
                    Text(locationName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                } else {
                    Text("Location not set")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 2)

            // 下段: 位置情報ボタン、プライバシー、＞ボタン、カメラ（全て同じ高さ）
            ZStack(alignment: .center) {
                // 左右のボタン
                HStack(alignment: .center, spacing: 0) {
                    // Left: Location button
                    locationActionButton

                    Spacer()

                    // Right: Buttons
                    HStack(spacing: 8) {
                        chevronActionButton
                        cameraActionButton
                    }
                }

                // Center: Privacy label (完全中央にオーバーレイ)
                privacyDescriptionLabel
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .frame(height: 80)
    }

    private var chevronActionButton: some View {
        Button(action: {
            // キーボードを閉じる
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                viewModel.showPrivacyDropdown.toggle()
            }
        }) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.black.opacity(0.85))
                .rotationEffect(.degrees(viewModel.showPrivacyDropdown ? 90 : 0))
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: viewModel.showPrivacyDropdown)
                .frame(width: 26, height: 26)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 5, x: 0, y: 3)
    }

    private var locationActionButton: some View {
        Button(action: handleLocationButton) {
            Image(systemName: viewModel.postLocation != nil ? "location.fill" : "location")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.black.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 5, x: 0, y: 3)
    }

    private var cameraActionButton: some View {
        Button(action: handleCameraButton) {
            Image(systemName: "camera.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.black.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 5, x: 0, y: 3)
    }

    private var privacyDescriptionLabel: some View {
        Text(
            viewModel.selectedPrivacyType == .publicPost ? "Public" : "Anonymous"
        )
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(.white.opacity(0.85))
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.4), lineWidth: 0.6)
                )
                .overlay(
                    Capsule()
                        .stroke(Color.black.opacity(0.15), lineWidth: 0.6)
                        .blendMode(.overlay)
                )
        )
        .clipShape(Capsule())
    }

    //###########################################################################
    // MARK: - Action Handlers
    // Function: Button action handlers
    // Overview: Handle user interactions for location and camera buttons
    // Processing: Request permissions → Update state → Trigger appropriate action
    //###########################################################################

    private func handleLocationButton() {
        // Check location permission status
        let status = CLLocationManager.authorizationStatus()
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            viewModel.showingLocationPermissionAlert = true
            return
        }

        // Request location permission if needed
        mapLocationService.startLocationServices()

        // Move to current location if available
        if let currentLocation = mapLocationService.location?.coordinate {
            mapManager.focusOnLocation(currentLocation, zoomLevel: 0.0008)
            viewModel.postLocation = currentLocation
        }
    }

    private func handleCameraButton() {
        logger.info("Camera button pressed")
        viewModel.showingCamera = true
    }

    private var glassCircleBackground: some View {
        Circle()
            .fill(.white.opacity(0.95))
            .shadow(color: .black.opacity(0.15), radius: 3, x: 0, y: 2)
    }

    private var circleBackgroundGradient: LinearGradient {
        LinearGradient(
            colors: [Color.white, Color.white],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var circleStrokeOverlay: some View {
        Circle()
            .stroke(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.55),
                        Color.black.opacity(0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
    }

    
    // MARK: - Speech Bubble Tail
    private var speechBubbleTail: some View {
        Triangle()
            .fill(Color.clear)
            .frame(width: 20, height: 15)
            .glassEffect(.clear, in: Triangle())
            .rotationEffect(.degrees(180))
            .offset(y: 15)
    }

    // MARK: - Privacy Popup Content
    private var privacyPopupContent: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Select Post Privacy")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.black)

                Spacer()

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        viewModel.showPrivacyDropdown = false
                    }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.black.opacity(0.7))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            // Privacy options
            VStack(alignment: .leading, spacing: 1) {
                privacyPopupOption(.anonymous, "person.fill.questionmark", .black, "Anonymous", "Your identity will be hidden")
                privacyPopupOption(.publicPost, "globe", .black, "Public", "Everyone can see this post")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            // Spacer to push content to safe area and fill to bottom
            Spacer()
                .frame(height: 50)
        }
        .background(.white)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20).stroke(.black.opacity(0.1), lineWidth: 1))
        .shadow(radius: 10)
        .edgesIgnoringSafeArea(.bottom)
    }

    private func privacyPopupOption(_ type: PostPrivacyType, _ icon: String, _ color: Color, _ title: String, _ subtitle: String) -> some View {
        Button(action: {
            viewModel.selectedPrivacyType = type
            withAnimation(.easeInOut(duration: 0.3)) {
                viewModel.showPrivacyDropdown = false
            }
        }) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(color)
                    .frame(width: 24, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(title)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.black)
                        Spacer()
                    }
                    HStack {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(.black.opacity(0.6))
                        Spacer()
                    }
                }

                if viewModel.selectedPrivacyType == type {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.green)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .background(viewModel.selectedPrivacyType == type ? .black.opacity(0.05) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(PlainButtonStyle())
    }

    //###########################################################################
    // MARK: - Post Creation
    // Function: createPost
    // Overview: Create new post with text, image, and location data
    // Processing: Capture form values → Close UI → Call PostManager async → Handle errors
    //###########################################################################

    private func createPost() {
        logger.info("Starting post creation")

        // Capture values before closing UI
        let text = viewModel.postText
        let privacy = viewModel.selectedPrivacyType
        // 常に画面中央（吹き出しの先端が指す位置）の座標を使用
        let loc = mapManager.region.center
        let imageData = viewModel.selectedImageData
        let locationName = viewModel.currentLocationName

        logger.info("Post metadata - hasImage=\(imageData != nil), privacy=\(privacy), location=\(locationName ?? "none")")

        // Close UI immediately
        isPresented = false

        // Create post after UI is closed
        Task {
            do {
                try await PostManager.shared.createPost(
                    content: text,
                    imageData: imageData,
                    location: loc,
                    locationName: locationName,
                    isAnonymous: privacy == .anonymous
                )
                logger.info("Post created successfully with location: \(locationName ?? "none")")
            } catch {
                logger.error("Failed to create post: \(error.localizedDescription)")
            }
        }
    }

    // 位置情報取得関数
    private func fetchLocationName(for coordinate: CLLocationCoordinate2D? = nil) async {
        let loc = coordinate ?? mapManager.region.center
        logger.info("Starting location fetch for coordinates: \(loc.latitude), \(loc.longitude)")

        await MainActor.run {
            viewModel.isLoadingLocation = true
            viewModel.currentLocationName = nil
        }

        let locationName = await getLocationName(for: loc)

        await MainActor.run {
            viewModel.isLoadingLocation = false
            viewModel.currentLocationName = locationName
            logger.info("Location fetch complete: \(locationName ?? "nil")")
        }
    }

    //###########################################################################
    // MARK: - Reverse Geocoding
    // Function: getLocationName
    // Overview: Get location name from coordinates using CLGeocoder (free)
    // Processing: Create CLLocation → Reverse geocode → Extract locality/subLocality → Return area name
    //###########################################################################

    private func getLocationName(for coordinate: CLLocationCoordinate2D) async -> String? {
        let localLogger = logger
        localLogger.info("Starting reverse geocoding for coordinates: \(coordinate.latitude), \(coordinate.longitude)")

        // タイムアウト付きで実行
        return await withTaskGroup(of: String?.self) { group in
            // タスク1: 逆ジオコーディング
            group.addTask {
                await withCheckedContinuation { continuation in
                    let geocoder = CLGeocoder()
                    let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)

                    geocoder.reverseGeocodeLocation(location) { placemarks, error in
                        if let error = error {
                            Task { @MainActor in
                                localLogger.warning("Reverse geocoding failed: \(error.localizedDescription)")
                            }
                            continuation.resume(returning: nil)
                            return
                        }

                        if let placemark = placemarks?.first {
                            // 区・市 + 町名レベルの地名を取得（番地などの番号は除外）
                            var locationComponents: [String] = []
                            let locality = placemark.locality

                            // 1. 区・市レベル (locality)
                            if let locality = locality {
                                locationComponents.append(locality)
                            }

                            // 2. 町名レベル (subLocality) - 番号を除外
                            if let subLocality = placemark.subLocality {
                                // 町名から数字を除外（例: "蒲田5丁目" → "蒲田"）
                                let cleanedSubLocality = subLocality.components(separatedBy: CharacterSet.decimalDigits).joined()
                                                                     .replacingOccurrences(of: "丁目", with: "")
                                                                     .replacingOccurrences(of: "番地", with: "")
                                                                     .replacingOccurrences(of: "号", with: "")
                                                                     .trimmingCharacters(in: .whitespaces)

                                if !cleanedSubLocality.isEmpty && cleanedSubLocality != locality {
                                    locationComponents.append(cleanedSubLocality)
                                }
                            }

                            // 結合して表示（例: "大田区蒲田"）
                            let locationName = locationComponents.joined()

                            if !locationName.isEmpty {
                                Task { @MainActor in
                                    localLogger.info("Location name acquired: \(locationName)")
                                }
                                continuation.resume(returning: locationName)
                                return
                            }

                            // フォールバック: administrativeArea（都道府県レベル）
                            if let administrativeArea = placemark.administrativeArea {
                                Task { @MainActor in
                                    localLogger.info("Location name acquired (fallback): \(administrativeArea)")
                                }
                                continuation.resume(returning: administrativeArea)
                                return
                            }
                        }

                        Task { @MainActor in
                            localLogger.info("No location name found")
                        }
                        continuation.resume(returning: nil)
                    }
                }
            }

            // タスク2: タイムアウト（2秒）
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await MainActor.run {
                    localLogger.warning("Reverse geocoding timed out after 2 seconds")
                }
                return nil
            }

            // 最初に完了したタスクの結果を返す
            let result = await group.next()
            group.cancelAll()
            return result ?? nil
        }
    }


    //###########################################################################
    // MARK: - Image Processing
    // Function: cropToSquare
    // Overview: Crop image to square aspect ratio from center
    // Processing: Calculate side length → Determine crop rect → Crop CGImage → Return UIImage
    //###########################################################################

    private func cropToSquare(image: UIImage) -> UIImage? {
        let originalWidth = image.size.width
        let originalHeight = image.size.height
        let sideLength = min(originalWidth, originalHeight)

        let xOffset = (originalWidth - sideLength) / 2.0
        let yOffset = (originalHeight - sideLength) / 2.0

        let cropRect = CGRect(x: xOffset, y: yOffset, width: sideLength, height: sideLength)

        guard let cgImage = image.cgImage?.cropping(to: cropRect) else {
            return nil
        }

        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}


// MARK: - Speech Bubble Shape
// Replaced with separate RoundedRectangle and Triangle components for stability
