//======================================================================
// MARK: - PostPin.swift
// Function: Map Post Pin Components
// Overview: Speech bubble design post pins with image support and tap interaction
// Processing: Render bubble shape → Display post content → Handle user interaction → Show location marker
//======================================================================

import SwiftUI
import Foundation
import CoreLocation
import UIKit

//###########################################################################
// MARK: - Post Pin View
// Function: PostPin
// Overview: Main post pin component with speech bubble design
// Processing: Calculate layout → Render bubble → Display content/image → Handle interactions → Show action buttons
//###########################################################################

struct PostPin: View {
    @Environment(\.colorScheme) private var colorScheme

    // システム外観に追従したカード配色（ダーク=黒地に白文字 / ライト=白地に黒文字）
    // 透け感ゼロの完全不透明。ダークは真っ黒ではなくアプリ背景と同じ #121212
    private var bubbleFill: Color { colorScheme == .dark ? MinimalDesign.Colors.background : Color.white }
    /// フォロー中ユーザーはアバターに青リングを付けて示す(ストーリーリング方式)
    private static let friendRing = LinearGradient(
        colors: [Color(red: 0.35, green: 0.80, blue: 1.0), Color(red: 0.25, green: 0.45, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    private var bubbleStroke: Color { colorScheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.12) }
    private var textPrimary: Color { colorScheme == .dark ? .white : .black }
    private var textSecondary: Color { colorScheme == .dark ? Color.white.opacity(0.5) : Color.black.opacity(0.5) }

    private let customBlack = Color.black
    private let iconExtraOffset: CGFloat = 8
    private let bottomPadding: CGFloat = 0
    private let cardCornerRadius: CGFloat = 8
    let post: Post
    /// 投稿者がフォロー中のユーザーか（吹き出しを青枠にする）
    var isFriend: Bool = false
    /// プロフィール内の投稿タップでマップをその場所へ寄せる（MapContentViewが渡す）
    var onNavigateToPost: ((Post) -> Void)?
    let onTap: () -> Void
    @EnvironmentObject var authManager: AuthManager
    // Map annotation内は環境が伝播しない場所があるため、環境注入ではなく
    // シングルトンを直接観測する（MapContentViewの明示注入と同じ理由）
    @ObservedObject private var likeService = LikeService.shared
    @ObservedObject private var commentService = CommentService.shared
    @State private var showingComments = false
    @State private var showingLikedBy = false
    /// いいね一覧から選ばれたユーザー(プロフィールへ遷移する)
    @State private var likedBySelectedUserId: String?
    @State private var showingLikerProfile = false
    @State private var showingUserProfile = false
    @State private var showingImageViewer = false
    @State private var showingDeleteAlert = false
    @State private var showingReport = false
    @State private var showingPostOptions = false
    private var borderWidth: CGFloat { 1.2 }

    //###########################################################################
    // MARK: - Computed Properties
    // Function: Layout calculation properties
    // Overview: Calculate dynamic dimensions based on post content
    // Processing: Check content type → Calculate height/width → Return computed value
    //###########################################################################

    private var hasImageContent: Bool {
        (post.imageData != nil) || (post.imageUrl != nil)
    }

    // Calculate dynamic height based on content (legacy)
    private var legacyCardHeight: CGFloat {
        let hasImage = hasImageContent
        let hasText = !post.text.isEmpty

        if hasImage && !hasText {
            return max(cardWidth * 0.80, 120)
        }

        let textFont = UIFont.systemFont(ofSize: 9, weight: .medium)
        let textWidth = contentWidth
        let textHeight = hasText ? measuredTextHeight(for: post.text, width: textWidth, font: textFont) : 0

        if hasImage {
            let imageHeight = cardWidth - 8
            let imageTopPadding: CGFloat = 4
            let textInset: CGFloat = post.isAnonymous ? 8 : 4
            let textTopPadding: CGFloat = hasText ? max(4, textInset) : 0
            let textBottomPadding: CGFloat = hasText ? textInset : 0
            let actionHeight: CGFloat = (!post.isAnonymous && !post.isPublic) ? (8 + 1 + 6) : 0
            let computedHeight = imageHeight + imageTopPadding + textTopPadding + textHeight + textBottomPadding + actionHeight
            return max(computedHeight, cardWidth * 0.78)
        }

        if hasText {
            let textInset: CGFloat = post.isAnonymous ? 8 : 4
            let topPadding: CGFloat = textInset
            let bottomPadding: CGFloat = textInset
            let headerHeight: CGFloat = (!post.isAnonymous && !post.isPublic && !hasImage) ? (8 + 6) : 0
            let actionHeight: CGFloat = (!post.isAnonymous && !post.isPublic) ? (8 + 1 + 6) : 0
            let computedHeight = headerHeight + topPadding + textHeight + bottomPadding + actionHeight
            return max(computedHeight, 54)
        }

        return 38
    }
    
    private var cardWidth: CGFloat {
        return 200 // すべてのカードで統一幅
    }

    private var isPhotoOnly: Bool {
        return post.text.isEmpty && hasImageContent
    }

    private var cardHeight: CGFloat {
        // 動的高さ計算
        let baseHeight: CGFloat = 40 // 最小高さ

        // 画像がある場合の高さ（insetは常に3px）
        let imageInset: CGFloat = 3
        // 横長にするため、幅の75%の高さにする（4:3のアスペクト比）
        let imageHeight: CGFloat = hasImageContent ? ((cardWidth - imageInset * 2) * 0.75) : 0

        // ヘッダー（アバター・ID）の高さ - 非匿名投稿は常に表示
        let headerHeight: CGFloat = post.isAnonymous ? 0 : 26

        // アクションバーの高さ
        let actionBarHeight: CGFloat = 0

        // テキストがある場合の高さ計算
        let textHeight: CGFloat
        if !post.text.isEmpty {
            let textFont = UIFont.systemFont(ofSize: 9, weight: .medium)
            let measuredHeight = measuredTextHeight(for: post.text, width: contentWidth - 16, font: textFont)
            let topPadding: CGFloat = hasImageContent ? 2 : 4
            // 本文がバブル下端に張り付かないよう下余白を確保（実レイアウトの .padding(.bottom) と一致させる）
            let bottomPadding: CGFloat = 8
            textHeight = measuredHeight + topPadding + bottomPadding
        } else {
            textHeight = 0
        }

        // 画像のみの場合
        if hasImageContent && post.text.isEmpty {
            let height = imageHeight + headerHeight + actionBarHeight + 6 // 上下の余白3pxずつ
            return height
        }

        // 画像 + テキストの場合
        if hasImageContent && !post.text.isEmpty {
            let height = imageHeight + headerHeight + textHeight + actionBarHeight + 12 // 上下のパディングを増加
            return height
        }

        // テキストのみの場合
        if !post.text.isEmpty {
            let height = headerHeight + textHeight + actionBarHeight + 1
            return height
        }

        return baseHeight
    }

    private var contentWidth: CGFloat {
        cardWidth - 24
    }

    //###########################################################################
    // MARK: - Text Measurement
    // Function: measuredTextHeight
    // Overview: Calculate required height for text with given width constraint
    // Processing: Use shared utility for text height calculation
    //###########################################################################

    private func measuredTextHeight(for text: String, width: CGFloat, font: UIFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return PostPinUtilities.measuredTextHeight(for: text, width: width, font: font)
    }

    // MARK: - Helper Methods
    private func captionText(_ text: String, fontSize: CGFloat = 9) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundColor(textPrimary)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: contentWidth, alignment: .leading)
            .padding(.horizontal, 8)
    }


    //###########################################################################
    // MARK: - Action Bar (Like + Comment)
    //###########################################################################

    /// いいねハート。systemNameを差し替えるとタップのたびにシンボル画像を
    /// 作り直すことになり、数字(不透明度の切り替えだけ)より一拍遅れて色が付く。
    /// 両方の状態を最初から重ねて置き、切り替えは不透明度だけにして揃える
    private var heartIcon: some View {
        let liked = likeService.isLiked(post.id)
        return ZStack {
            Image(systemName: "heart")
                .foregroundColor(textSecondary)
                .opacity(liked ? 0 : 1)
            Image(systemName: "heart.fill")
                .foregroundColor(.red.opacity(0.85))
                .opacity(liked ? 1 : 0)
        }
        .font(.system(size: 11, weight: .medium))
        .contentShape(Rectangle())
    }

    private var actionBar: some View {
        let likeCount = likeService.getLikeCount(for: post.id)
        let commentCount = commentService.getCommentCount(for: post.id)

        // カウントの有無でアイコン位置がズレないよう、数字は0のとき透明にしつつ
        // minWidth で場所だけ確保する。固定幅スロットだと最大表記(1.2k)に
        // 合わせる必要があり、普段の1〜2桁のときに無駄な空きが出て
        // いいねとコメントが離れて見えていた
        return HStack(spacing: 6) {
            // Like: ハートはトグル、数字は「いいねした人」一覧を開く
            HStack(spacing: 2) {
                Button {
                    if let userId = authManager.currentUser?.id {
                        likeService.toggleLike(for: post, userId: userId)
                    }
                } label: {
                    heartIcon
                }
                .buttonStyle(PlainButtonStyle())

                Button {
                    showingLikedBy = true
                } label: {
                    Text(CountFormatter.abbreviated(likeCount))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(textSecondary)
                        .frame(minWidth: 10, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                // 0件のときは押しても見せるものが無いので反応させない
                .opacity(likeCount > 0 ? 1 : 0)
                .disabled(likeCount == 0)
            }

            // Comment button
            Button {
                showingComments = true
            } label: {
                HStack(spacing: 2) {
                    // 丸みのあるiMessage風の吹き出し（bubble.rightは角張って見える）
                    Image(systemName: "message")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(textSecondary)
                    Text(CountFormatter.abbreviated(commentCount))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(textSecondary)
                        .frame(minWidth: 10, alignment: .leading)
                        .opacity(commentCount > 0 ? 1 : 0)
                }
            }
            .buttonStyle(PlainButtonStyle())

            Spacer()
        }
        .padding(.horizontal, 8)
    }

    var body: some View {
        let hasImage = PostPinUtilities.hasImageContent(post)
        let isPhotoOnly = PostPinUtilities.isPhotoOnly(post)

        ZStack(alignment: .topTrailing) {
                // Main content
                VStack(alignment: .leading, spacing: 2) {
                // MARK: - Content Area (Photo and/or Text)
                // Photo content
            if let imageData = post.imageData {
                let inset: CGFloat = 3
                let imageWidth = cardWidth - inset * 2
                let imageHeight = imageWidth * 0.75 // プレースホルダー用 4:3

                if let uiImage = UIImage(data: imageData) {
                    // 任意アスペクト比: 実画像の縦横比で表示する（極端な比率のみ
                    // 0.5〜1.35にクランプ。カメラ写真は縦3:4=1.33が上限なので通常は
                    // 切り抜きなしで全体が表示される）
                    let ratio = min(max(uiImage.size.height / max(uiImage.size.width, 1), 0.5), 1.35)
                    Image(uiImage: uiImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: imageWidth, height: imageWidth * ratio)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.horizontal, inset)
                        .padding(.top, 3)
                        .padding(.bottom, isPhotoOnly ? 3 : 0)
                        .id("\(post.id)-image") // 明示的なIDで画像の再利用を防止
                        // 写真タップで全画面表示(これが無いとfullScreenCoverが到達不能な死にコードだった)
                        .onTapGesture { showingImageViewer = true }
                } else {
                    // 画像データが壊れている場合のプレースホルダー
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: imageWidth, height: imageHeight)
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundColor(textSecondary)
                                .font(.system(size: 30))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.horizontal, inset)
                        .padding(.top, 3)
                        .padding(.bottom, isPhotoOnly ? 3 : 0)
                }

            } else if let imageUrl = post.imageUrl {
                let inset: CGFloat = 3
                let imageWidth = cardWidth - inset * 2
                let imageHeight = imageWidth * 0.75 // 4:3のアスペクト比で横長に
                AsyncImage(url: URL(string: imageUrl)) { phase in
                    switch phase {
                    case .success(let image):
                        // 任意アスペクト比: .fit + 幅固定で実画像の縦横比のまま表示
                        // （投稿はカメラ撮影のみなので比率は横4:3〜縦3:4の範囲に収まる）
                        image
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: imageWidth)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    case .failure:
                        // 失敗したら永遠にスピナーを回さずアイコンで明示する
                        Rectangle()
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: imageWidth, height: imageHeight)
                            .overlay(
                                Image(systemName: "photo.badge.exclamationmark")
                                    .foregroundColor(textSecondary)
                                    .font(.system(size: 24))
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    case .empty, _:
                        Rectangle()
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: imageWidth, height: imageHeight)
                            .overlay(ProgressView().scaleEffect(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .id("\(post.id)-async-image") // AsyncImageに明示的なIDを付与してキャッシュ混乱を防止
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onTapGesture { showingImageViewer = true }
                .padding(.horizontal, inset)
                .padding(.top, 3)
                .padding(.bottom, isPhotoOnly ? 3 : 0)

            }

            // MARK: - Header with Avatar and ID (After photo) - Hidden for anonymous posts
            if !post.isAnonymous {
                HStack(spacing: 4) {
                    // Avatar
                    Circle()
                        .fill(Color.white.opacity(0.1)) // More transparent avatar background
                        .frame(width: 18, height: 18)
                        .overlay(
                            Group {
                                // 匿名投稿の場合はiMessageスタイルの吹き出しアイコンを表示
                                if post.isAnonymous {
                                    Image(systemName: "message.fill")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(textPrimary)
                                } else if let avatarUrl = post.authorAvatarUrl,
                                   let url = URL(string: avatarUrl) {
                                    AsyncImage(url: url) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 24, height: 24)
                                                .clipped()
                                        case .failure:
                                            Text(post.authorName.prefix(1).uppercased())
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(textPrimary)
                                        case .empty:
                                            ProgressView()
                                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                                .scaleEffect(0.5)
                                        @unknown default:
                                            Text(post.authorName.prefix(1).uppercased())
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(textPrimary)
                                        }
                                    }
                                    .frame(width: 24, height: 24)
                                    .clipShape(Circle())
                                } else {
                                    Text(post.authorName.prefix(1).uppercased())
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(textPrimary)
                                }
                            }
                        )
                        // フォロー中ユーザーはアバターに細い青グラデのリング
                        .overlay {
                            if isFriend {
                                Circle()
                                    .stroke(Self.friendRing, lineWidth: 1.6)
                                    .frame(width: 22.5, height: 22.5)
                            }
                        }
                        .onTapGesture {
                            showingUserProfile = true
                        }

                    // Display name + @userid
                    VStack(alignment: .leading, spacing: 1) {
                        Text(post.authorName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let userid = post.authorUserId, !userid.isEmpty {
                            Text("@\(userid)")
                                .font(.system(size: 8))
                                .foregroundColor(textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .onTapGesture {
                        showingUserProfile = true
                    }

                    Spacer()

                    // Options button - delete for own posts, report for others
                    Button {
                        showingPostOptions = true
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(textPrimary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, 8)
                .padding(.top, hasImage ? 2 : 4)
                .padding(.bottom, 1)
            }

            // MARK: - Text Content (After header)
            if !post.text.isEmpty {
                // 上下対称のパディングで本文をバブルの垂直中央に置く
                // （旧: 上2〜4/下8の非対称で、テキスト投稿が少し上に寄って見えた）
                captionText(post.text)
                    .padding(.top, hasImage ? 2 : 8)
                    .padding(.bottom, 8)
            }

            // MARK: - Action Bar (Like + Comment) - Hidden for anonymous posts
            if !post.isAnonymous {
                actionBar
                    .padding(.top, post.text.isEmpty ? 2 : 0)
                    .padding(.bottom, 6)
            }

            }  // Close VStack
            // 高さは指定せずコンテンツに合わせて自動サイズにする。以前は
            // 手計算の cardHeight を固定指定していたため、実際のレイアウトと
            // 計算がズレるとアバター・IDの行がガラス枠の外へはみ出していた
            // （テスター報告: 写真投稿でアイコンとIDがはみ出る）。
            // 下の12ptは吹き出しの三角（tailHeight）の描画領域。
            .frame(width: cardWidth, alignment: .top)
            .padding(.bottom, bottomPadding + 12)
            // パフォーマンス検証: Liquid Glass はピン1枚ごとに背景サンプリングが
            // 走り、密集地帯でGPU負荷→発熱の原因になったため単色背景に変更
            .background(
                PostCardBubbleShape(cornerRadius: cardCornerRadius, tailWidth: 25, tailHeight: 12)
                    .fill(bubbleFill)
            )
            .overlay(
                PostCardBubbleShape(cornerRadius: cardCornerRadius, tailWidth: 25, tailHeight: 12)
                    .stroke(bubbleStroke, lineWidth: 1)
            )
        }  // Close ZStack
        .contextMenu {
            if let currentId = authManager.currentUser?.id,
               post.authorId.lowercased() == currentId.lowercased() {
                Button(role: .destructive) {
                    showingDeleteAlert = true
                } label: {
                    Label("Delete Post", systemImage: "trash")
                }
            } else {
                Button(role: .destructive) {
                    showingReport = true
                } label: {
                    Label("Report Post", systemImage: "flag")
                }
            }
        }
        .task {
            // loadedPostIds側で重複ロードは弾かれるため、ピンごとの呼び出しでも
            // 表示済み投稿の再クエリは発生しない
            await likeService.loadLikes(for: [post], userId: authManager.currentUser?.id)
            await commentService.loadCommentCounts(for: [post])
        }
        .sheet(isPresented: $showingComments) {
            CommentView(post: post)
                .environmentObject(CommentService.shared)
                .environmentObject(authManager)
                .environmentObject(BlockService.shared)
                // Map annotation内はルートのenvironmentObjectが届かないため、
                // CommentView内のReportViewが要求するReportServiceも明示注入
                // （欠けると通報画面を開いた瞬間にクラッシュする）
                .environmentObject(ReportService.shared)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(MinimalDesign.Colors.background)
        }
        // 閉じ切ってからプロフィールを出す。時間で待つとシートの消える速度に
        // 依存して二重表示になりSwiftUIに握り潰されることがあるため、
        // onDismissで確実に順序を作る
        .sheet(isPresented: $showingLikedBy, onDismiss: {
            if likedBySelectedUserId != nil {
                showingLikerProfile = true
            }
        }) {
            LikedByView(
                postId: post.id,
                selectedUserIdForProfile: $likedBySelectedUserId,
                isPresented: $showingLikedBy
            )
            // annotation内はルート環境が届かないので明示注入
            .environmentObject(authManager)
            .environmentObject(BlockService.shared)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(MinimalDesign.Colors.background)
        }
        .fullScreenCover(isPresented: $showingLikerProfile) {
            if let userId = likedBySelectedUserId {
                UserProfileView(
                    userName: "User",
                    userId: userId,
                    isPresented: $showingLikerProfile,
                    onNavigateToPost: { post in
                        showingLikerProfile = false
                        onNavigateToPost?(post)
                    }
                )
            }
        }
        .onChange(of: showingLikerProfile) { _, isShowing in
            if !isShowing { likedBySelectedUserId = nil }
        }
        .fullScreenCover(isPresented: $showingUserProfile) {
            let _ = SecureLogger.shared.info("PostPin: Opening profile - authorName: \(post.authorName), authorId: \(post.authorId)")
            UserProfileView(
                userName: post.authorName,
                userId: post.authorId,
                isPresented: $showingUserProfile,
                onNavigateToPost: { tappedPost in
                    showingUserProfile = false
                    onNavigateToPost?(tappedPost)
                }
            )
        }
        .fullScreenCover(isPresented: $showingImageViewer) {
            if let data = post.imageData, let ui = UIImage(data: data) {
                PhotoViewerView(image: ui) { showingImageViewer = false }
            } else if let urlString = post.imageUrl, let url = URL(string: urlString) {
                PhotoViewerView(imageUrl: url) { showingImageViewer = false }
            }
        }
        .alert("Delete Post", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    await PostManager.shared.deletePost(post.id)
                }
            }
        } message: {
            Text("Are you sure you want to delete this post? This action cannot be undone.")
        }
        .sheet(isPresented: $showingReport) {
            ReportView(targetType: "post", targetId: post.id.uuidString)
                // annotation内はルート環境が届かない: ReportServiceを明示注入
                .environmentObject(ReportService.shared)
        }
        .confirmationDialog("Post Options", isPresented: $showingPostOptions) {
            if let currentId = authManager.currentUser?.id,
               post.authorId.lowercased() == currentId.lowercased() {
                Button("Delete Post", role: .destructive) {
                    showingDeleteAlert = true
                }
            } else {
                Button("Report Post", role: .destructive) {
                    showingReport = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        // Close the view modifiers chain
    } // End of body
} // End of PostPin struct
