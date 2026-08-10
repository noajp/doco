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
    // キーボードの表示状態（両TextEditorのフォーカスと連動）。
    // 外側タップ/スワイプでの確実なキーボード閉じに使う
    @FocusState private var isTextEditorFocused: Bool

    private let logger = SecureLogger.shared

    // カスタムデザイン用の色定義
    private let customBlack = MinimalDesign.Colors.background

    // システム外観に追従したカード配色（ダーク=黒地に白文字 / ライト=白地に黒文字）
    @Environment(\.colorScheme) private var colorScheme
    // 透け感ゼロの完全不透明。ダークはアプリ背景と同じ #121212
    private var cardFill: Color { colorScheme == .dark ? MinimalDesign.Colors.background : Color.white }
    private var cardStroke: Color { colorScheme == .dark ? Color.white.opacity(0.3) : Color.black.opacity(0.12) }
    private var textPrimary: Color { colorScheme == .dark ? .white : .black }
    private var textSecondary: Color { colorScheme == .dark ? Color.white.opacity(0.5) : Color.black.opacity(0.5) }
    private var actionButtonFill: Color { colorScheme == .dark ? Color.white : MinimalDesign.Colors.background }
    private var actionButtonIcon: Color { colorScheme == .dark ? Color.black.opacity(0.85) : .white }


    /// カードの幅。縦写真のときはカード全体を小さくする（幅360のままだと
    /// 実比率表示でカードが縦590ptになりiPhoneで画面からはみ出し、プレビュー
    /// だけ縮めると左右の余白が目立つため、カードごとミニ版にする）
    private var cardDisplayWidth: CGFloat {
        guard viewModel.selectedImageData != nil else { return 360 }
        return viewModel.selectedImageIsPortrait ? 260 : 360
    }

    /// プレビュー画像はカード幅いっぱい×実比率（余白なし）。縦写真は360ptで頭打ち
    private var previewImageWidth: CGFloat {
        cardDisplayWidth - 24
    }
    private var previewImageHeight: CGFloat {
        min(previewImageWidth * viewModel.selectedImageAspectRatio, 300)
    }

    /// カードの表示高さ。ヘッダー40+画像+本文56+下部80+余白に追従する
    private var cardDisplayHeight: CGFloat {
        guard viewModel.selectedImageData != nil else { return 290 }
        return previewImageHeight + 190
    }

    
    var body: some View {
        ZStack {
            // 入力中はカード外（地図側）へのタップ/スワイプでキーボードを閉じる。
            // このシールドがないと、外側の操作は地図のパンに吸われてキーボードを
            // 閉じる手段が「たまたまスクロールできた場合」だけになる（テスター報告）。
            // シールドはキーボード表示中のみ存在するので、通常時の地図操作は不変。
            if isTextEditorFocused {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { isTextEditorFocused = false }
                    .gesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { _ in isTextEditorFocused = false }
                    )
            }

            GeometryReader { geometry in
                ZStack {
                    // Popup content with speech bubble design
                    VStack(spacing: 0) {
                            // Main card with rounded corners
                            VStack(spacing: 0) {
                                postCreationView
                            }
                            .frame(width: cardDisplayWidth, height: cardDisplayHeight)
                            // パフォーマンス検証: ガラス→単色背景（ピンと同様）
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(cardFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(cardStroke, lineWidth: 1)
                            )

                            // Simple triangle tail below card
                            Triangle()
                                .fill(cardFill)
                                .frame(width: 50, height: 25)
                                .rotationEffect(.degrees(180))
                                .offset(y: -1) // Slight overlap to hide seam
                    }
                    .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
                    // 通常時は画面の中央やや下。キーボード表示中は上端を画面上部から
                    // 60ptに固定する（中央基準のままだとキーボードで基準領域が縮み、
                    // カード上端＝POSTボタンがステータスバーに張り付いて押せなくなる）
                    .position(
                        x: geometry.size.width / 2,
                        y: isTextEditorFocused
                            ? (cardDisplayHeight + 25) / 2 + 60
                            : geometry.size.height / 1.8
                    )
                    .animation(.easeInOut(duration: 0.25), value: isTextEditorFocused)
                    .ignoresSafeArea(.keyboard)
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
                // 任意アスペクト比対応（Twitter方式）: 正方形に切り抜かず撮影した
                // ままの比率で投稿する（縮小・回転正規化・縦横判定はVM側で実施）
                viewModel.setSelectedImage(image)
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

            #if DEBUG
            // シミュレータ検証用: カメラが無い環境で「写真添付済み」状態を再現する
            // （DOCO_DEV_FAKE_PHOTO=1 のときのみ。リリースには含まれない）
            if let fakeMode = ProcessInfo.processInfo.environment["DOCO_DEV_FAKE_PHOTO"],
               fakeMode != "0",
               viewModel.selectedImageData == nil {
                // "portrait" 指定で縦写真、それ以外は横写真を注入
                let size = fakeMode == "portrait"
                    ? CGSize(width: 1200, height: 1600)
                    : CGSize(width: 1600, height: 1200)
                let renderer = UIGraphicsImageRenderer(size: size)
                let testImage = renderer.image { ctx in
                    UIColor.systemTeal.setFill()
                    ctx.fill(CGRect(origin: .zero, size: size))
                    UIColor.white.setFill()
                    ctx.fill(CGRect(x: size.width / 2 - 100, y: size.height / 2 - 100, width: 200, height: 200))
                }
                viewModel.setSelectedImage(testImage)
            }
            #endif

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
        // UIScreen.main は iOS 26 で deprecated。アクティブな windowScene 経由で取得
        let screenHeight: CGFloat = {
            if let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
                return scene.screen.bounds.height
            }
            // フォールバック: iPhone 13 Pro デフォルト
            return 844
        }()

        // カードの高さ（画像あり: 470, なし: 290）+ 三角の高さ（25）
        let cardHeight: CGFloat = cardDisplayHeight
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
            .frame(width: cardDisplayWidth, height: 40)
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(actionButtonIcon)
                .frame(width: 34, height: 34)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 1, x: 0, y: 1)
        .accessibilityLabel(Text("投稿を閉じる"))
    }

    /// 投稿を実行（カード上のPOSTとキーボードツールバーのPOSTで共用）
    private func submitPost() {
        // 画像がある場合はテキストなしでもOK
        let hasValidContent = viewModel.selectedImageData != nil || (!viewModel.postText.isEmpty && viewModel.weightedCharacterCount <= 60)
        guard hasValidContent else {
            return
        }
        isTextEditorFocused = false
        createPost()
    }

    private var postActionButton: some View {
        Button(action: {
            submitPost()
        }) {
            Text("POST")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(actionButtonIcon)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
        }
        .background(simpleWhiteBackground)
        .clipShape(Capsule())
        .disabled(false)
    }

    private var simpleWhiteBackground: some View {
        Capsule()
            .fill(actionButtonFill)
            .shadow(color: .black.opacity(0.10), radius: 1, x: 0, y: 1)
    }

    // MARK: - Circular Progress Counter
    private var circularProgressCounter: some View {
        let progress = min(viewModel.weightedCharacterCount / 60, 1.0)
        let isOverLimit = viewModel.weightedCharacterCount > 60
        let isNearLimit = viewModel.weightedCharacterCount >= 60 * 0.9

        return ZStack {
            // 背景の円
            Circle()
                .stroke(textSecondary.opacity(0.6), lineWidth: 2.5)

            // プログレスリング
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    isOverLimit ? Color.red :
                    isNearLimit ? Color.orange :
                    textPrimary.opacity(0.9),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.2), value: viewModel.weightedCharacterCount)
        }
        .frame(width: 32, height: 32)
    }


    // MARK: - Text Input View
    private var textInputView: some View {
        VStack(alignment: .trailing, spacing: 4) {
            // 画像プレビュー
            if let imageData = viewModel.selectedImageData, let uiImage = UIImage(data: imageData) {
                VStack(spacing: 4) {
                    ZStack(alignment: .topTrailing) {
                        // 任意アスペクト比: 切り抜かず .fit で全体を表示（枠内に収まる
                        // ためタップ判定のはみ出しも発生しない）。allowsHitTesting は
                        // 二重の保険（POSTボタンをプレビューが覆って押せなくなった
                        // 過去バグの再発防止）
                        // カード幅いっぱい×実比率で表示（ピンの見た目に合わせる）。
                        // 縦写真は高さ上限でわずかにクロップされるため .fill+clip。
                        // タップ判定のはみ出しは allowsHitTesting(false) で遮断
                        // （POSTボタンが押せなくなった過去バグの再発防止）
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: previewImageWidth, height: previewImageHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .allowsHitTesting(false)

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
                                .font(.system(size: 16))
                                .foregroundColor(textSecondary)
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
                        .font(.system(size: 16))
                        .foregroundColor(viewModel.weightedCharacterCount > 60 ? .red : textPrimary)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .focused($isTextEditorFocused)
                    }
                    .frame(height: 56)
                }
            } else {
                // 画像がない時のみテキスト入力を表示
                ZStack(alignment: .topLeading) {
                    if viewModel.postText.isEmpty {
                        Text("What's happening?")
                            .font(.system(size: 18))
                            .foregroundColor(textSecondary)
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
                    .font(.system(size: 18))
                    .foregroundColor(viewModel.weightedCharacterCount > 60 ? .red : textPrimary)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .focused($isTextEditorFocused)
                }
                .frame(height: 140) // 固定高さでスクロール可能に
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
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(textPrimary.opacity(0.85))
                        .lineLimit(1)
                } else {
                    Text("Location not set")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(textSecondary)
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(actionButtonIcon)
                .rotationEffect(.degrees(viewModel.showPrivacyDropdown ? 90 : 0))
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: viewModel.showPrivacyDropdown)
                .frame(width: 34, height: 34)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 1, x: 0, y: 1)
    }

    private var locationActionButton: some View {
        Button(action: handleLocationButton) {
            Image(systemName: viewModel.postLocation != nil ? "location.fill" : "location")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(actionButtonIcon)
                .frame(width: 34, height: 34)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 1, x: 0, y: 1)
    }

    private var cameraActionButton: some View {
        Button(action: handleCameraButton) {
            Image(systemName: "camera.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(actionButtonIcon)
                .frame(width: 34, height: 34)
                .background(glassCircleBackground)
                .clipShape(Circle())
                .overlay(circleStrokeOverlay)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 1, x: 0, y: 1)
    }

    private var privacyDescriptionLabel: some View {
        Text(
            viewModel.selectedPrivacyType == .publicPost ? "Public" : "Anonymous"
        )
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(textPrimary.opacity(0.85))
        .padding(.vertical, 7)
        .padding(.horizontal, 14)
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
        let status = mapLocationService.authorizationStatus
        if status == .notDetermined {
            // まだOSの許可ダイアログを出していない状態。設定誘導アラートを出すと
            // 設定アプリにDoCoの位置情報項目が存在せずユーザーが詰む（MainTabView
            // のLocationタブと同じバグ、PR #40の修正漏れ）。まずOSダイアログを出す。
            // 許可されればdelegate経由で自動的に位置情報サービスが開始される。
            mapLocationService.requestLocation()
            return
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            // .denied / .restricted のみ設定アプリへ誘導
            viewModel.showingLocationPermissionAlert = true
            return
        }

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
            .fill(actionButtonFill)
            .shadow(color: .black.opacity(0.10), radius: 1, x: 0, y: 1)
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
            .fill(cardFill)
            .frame(width: 20, height: 15)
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
        .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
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
    // Processing: Capture form values → Close UI → Submit via PostSubmissionManager
    //###########################################################################

    private func createPost() {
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

        // このViewは閉じてしまうので、送信と失敗通知はViewの外の
        // PostSubmissionManagerに委ねる（失敗時はトップレベルのトーストで再試行可能）
        PostSubmissionManager.shared.submit(
            PostSubmissionManager.PendingPost(
                content: text,
                imageData: imageData,
                location: loc,
                locationName: locationName,
                isAnonymous: privacy == .anonymous
            )
        )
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
        // EXIF回転を実ピクセルに正規化してから中央スクエアを切り抜く共有実装。
        // 旧実装は回転前の寸法で計算した矩形を生のcgImageに適用していたため、
        // カメラ撮影写真で切り抜き位置がズレる＋横向きになるバグがあった。
        return image.croppedToSquare()
    }
}


// MARK: - Speech Bubble Shape
// Replaced with separate RoundedRectangle and Triangle components for stability
