//======================================================================
// MARK: - TabBarProfileView.swift
// Function: Tab Bar Profile View
// Overview: Instagram-style profile with stats, photo grid, and follow functionality
// Processing: Load profile → Display stats → Render post grid → Handle follow/edit actions
//======================================================================

import SwiftUI
import Supabase
import CoreLocation

//###########################################################################
// MARK: - Tab Bar Profile View
// Function: TabBarProfileView
// Overview: Main profile view accessible from tab bar with own/other user support
// Processing: Initialize ViewModel → Load user data → Display profile header → Show post grid → Handle interactions
//###########################################################################

struct TabBarProfileView: View {
    let userId: String? // If nil, shows current user's profile
    @Binding var selectedUserIdForProfile: String?
    var onNavigateToPost: ((Post) -> Void)?
    /// タブバーのプロフィールオーバーレイから表示された場合の「閉じる」動作。
    /// 指定時はナビバー左に戻るボタン(ToolbarItem)を表示する
    var onBack: (() -> Void)?

    @StateObject private var viewModel: MyPageViewModel
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var followManager: FollowManager
    @EnvironmentObject var blockService: BlockService
    @EnvironmentObject var notificationService: NotificationService
    @State private var showingEditProfile = false
    @State private var showingSettings = false
    @State private var showingAuth = false
    @State private var isFollowing = false
    @State private var isPendingFollow = false
    @State private var isLoadingFollow = false
    @State private var isLoadingProfile = true
    @State private var showingProfileOptions = false
    @State private var showingBlockAlert = false
    @State private var showingReport = false
    @State private var postToDelete: Post?
    @State private var showingDeletePostAlert = false

    @State private var selectedContentTab: ProfileContentTab = .photos
    @State private var showingMyMap = false
    @State private var showingTrips = false
    /// 期限切れの自分の投稿をタップしたとき、マイマップでその投稿を開く
    @State private var myMapFocus: Post?

    // Grid layout configuration
    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    //###########################################################################
    // MARK: - Initialization
    // Function: init
    // Overview: Initialize profile view for own or other user
    // Processing: Set userId → Configure ViewModel auto-load based on context
    //###########################################################################

    init(userId: String? = nil, selectedUserIdForProfile: Binding<String?> = .constant(nil), onNavigateToPost: ((Post) -> Void)? = nil, onBack: (() -> Void)? = nil) {
        self.userId = userId
        self._selectedUserIdForProfile = selectedUserIdForProfile
        self.onNavigateToPost = onNavigateToPost
        self.onBack = onBack

        // IMPORTANT: Prevent auto-loading when viewing another user's profile
        // If userId is provided, we'll manually load that user's data
        let shouldAutoLoad = (userId == nil)
        _viewModel = StateObject(wrappedValue: MyPageViewModel(shouldAutoLoad: shouldAutoLoad))
    }

    /// 投稿タップの入口。自分/他人どちらのプロフィールでも、閉じてマップの
    /// その場所へ飛ばす(投稿カードはピンとしてマップ上に出る)。
    ///
    /// コールバックが渡されていない呼び出し元(FollowListView経由の
    /// UserProfileNavigationView、ProfilePopupView など)ではタップが
    /// 無反応になっていたため、通知でMainTabViewに委譲する経路を用意した。
    /// これで新しい表示経路が増えても配線漏れで死なない。
    private func open(_ post: Post) {
        // 期限切れの投稿は公開マップにピンが無いので、マップへ飛ばしても
        // 何も無い場所に着く。自分の投稿ならマイマップで開く。
        if isOwnProfile && post.isExpired {
            myMapFocus = post
            return
        }
        if let onNavigateToPost {
            onNavigateToPost(post)
        } else {
            NotificationCenter.default.post(
                name: .navigateToPostOnMap,
                object: nil,
                userInfo: [Notification.navigateToPostKey: post]
            )
        }
    }

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            // Loading indicator
            if isLoadingProfile {
                VStack(spacing: 16) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: MinimalDesign.Colors.text))
                        .scaleEffect(1.5)
                    Text("Loading profile...")
                        .foregroundColor(MinimalDesign.Colors.text)
                }
            }

            // Content layer
            ScrollView {
                VStack(spacing: 0) {
                    // Profile Header
                    ProfileHeaderView(
                        userProfile: viewModel.userProfile,
                        userId: userId ?? authManager.currentUser?.id,
                        postsCount: viewModel.userPosts.count,
                        followersCount: viewModel.followersCount,
                        followingCount: viewModel.followingCount,
                        isOwnProfile: isOwnProfile,
                        isFollowing: isFollowing,
                        isPendingFollow: isPendingFollow,
                        isBlocked: userId.map { blockService.isBlocked(userId: $0) } ?? false,
                        isLoadingFollow: isLoadingFollow,
                        selectedUserIdForProfile: $selectedUserIdForProfile,
                        onFollowToggle: {
                            Task {
                                await toggleFollow()
                            }
                        },
                        onUnblock: {
                            Task {
                                if let uid = userId {
                                    let success = await blockService.unblockUser(userId: uid)
                                    if success {
                                        await loadProfile()
                                    }
                                }
                            }
                        }
                    )

                    // 非公開アカウント＋未フォローの場合は投稿を表示しない
                    if !isOwnProfile && viewModel.userProfile?.isPrivate == true && !isFollowing {
                        VStack(spacing: 16) {
                            Spacer()
                                .frame(height: 40)
                            Image(systemName: "lock.fill")
                                .font(.system(size: 40))
                                .foregroundColor(.white.opacity(0.4))
                            Text("This account is private")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white.opacity(0.8))
                            Text("Follow this account to see their posts.")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.5))
                                .multilineTextAlignment(.center)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    } else {

                    if isOwnProfile {
                        MyMapEntryRow(posts: viewModel.userPosts) {
                            showingMyMap = true
                        }
                        TripsEntryRow { showingTrips = true }
                    }

                    // Content Tab Selector
                    ProfileContentTabBar(selectedTab: $selectedContentTab)

                    Divider()
                        .background(Color.white.opacity(0.2))

                    // Content based on selected tab
                    switch selectedContentTab {
                    case .photos:
                        if photoPosts.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 48))
                                    .foregroundColor(.white.opacity(0.5))

                                Text("No Photos Yet")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: columns, spacing: 2) {
                                ForEach(photoPosts) { post in
                                    Button {
                                        open(post)
                                    } label: {
                                        PhotoGridItem(post: post, showsExpiry: isOwnProfile)
                                    }
                                        .buttonStyle(PlainButtonStyle())
                                        .contextMenu {
                                            if isOwnProfile {
                                                Button("Delete Post", role: .destructive) {
                                                    postToDelete = post
                                                    showingDeletePostAlert = true
                                                }
                                            }
                                        }
                                }
                            }
                            .padding(.top, 2)
                        }

                    case .texts:
                        if textPosts.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "text.bubble")
                                    .font(.system(size: 48))
                                    .foregroundColor(.white.opacity(0.5))

                                Text("No Text Posts Yet")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(textPosts) { post in
                                    Button {
                                        open(post)
                                    } label: {
                                        TextPostRow(post: post, showsExpiry: isOwnProfile)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                        .buttonStyle(PlainButtonStyle())
                                        .contextMenu {
                                            if isOwnProfile {
                                                Button("Delete Post", role: .destructive) {
                                                    postToDelete = post
                                                    showingDeletePostAlert = true
                                                }
                                            }
                                        }

                                    Divider()
                                        .background(Color.white.opacity(0.15))
                                }
                            }
                        }
                    }
                }

                    } // Close else (public or following)
            }
            .opacity(isLoadingProfile ? 0 : 1)
        }
        .onAppear {
            Task {
                await loadProfile()
            }
            // Refresh the unread badge whenever the profile (which hosts the bell) appears,
            // so a new follow/request shows the red dot without needing an app relaunch.
            Task { await notificationService.loadUnreadCount() }
        }
        .onChange(of: authManager.isAuthenticated) { _, isAuthenticated in
            // Clear data when user signs out
            if !isAuthenticated {
                viewModel.clearUserData()
            }
        }
        .onChange(of: showingEditProfile) { _, isShowing in
            // Reload profile when returning from edit screen
            if !isShowing {
                Task {
                    await loadProfile()
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showingTrips) {
            TripsListView()
        }
        .navigationDestination(isPresented: $showingMyMap) {
            MyMapView(posts: viewModel.userPosts)
        }
        .navigationDestination(item: $myMapFocus) { post in
            MyMapView(posts: viewModel.userPosts, focus: post)
        }
        .toolbar {
            // タブバー経由の表示時のみ「閉じる」戻るボタンを出す。
            // ToolbarItemなので右上ピルと位置・サイズ・素材が揃い、
            // 画面プッシュ時にはシステムが自動で隠す
            if let onBack {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
            }
            if isOwnProfile {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        // Notification Bell
                        NavigationLink(destination: NotificationListView()) {
                            Image(systemName: "bell")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                                .overlay(alignment: .topTrailing) {
                                    if notificationService.unreadCount > 0 {
                                        Circle()
                                            .fill(.red)
                                            .frame(width: 6, height: 6)
                                            .offset(x: 2, y: -2)
                                    }
                                }
                        }

                        // Edit Profile
                        Button(action: { showingEditProfile = true }) {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                        }

                        // Settings Menu
                        NavigationLink(destination: SettingsView(isPresented: $showingSettings, showingAuth: $showingAuth)) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                        }
                    }
                }
            } else {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        showingProfileOptions = true
                    }) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .confirmationDialog("User Options", isPresented: $showingProfileOptions) {
            Button("Block User", role: .destructive) {
                showingBlockAlert = true
            }
            Button("Report User", role: .destructive) {
                showingReport = true
            }
            Button("Cancel", role: .cancel) { }
        }
        .alert("Block User", isPresented: $showingBlockAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Block", role: .destructive) {
                guard let targetId = userId else { return }
                Task {
                    let success = await blockService.blockUser(userId: targetId)
                    if success {
                        // Navigate back after blocking
                        selectedUserIdForProfile = nil
                    }
                }
            }
        } message: {
            Text("Are you sure you want to block this user? You will no longer see their posts, and they will not be able to see yours.")
        }
        .sheet(isPresented: $showingReport) {
            if let targetId = userId {
                ReportView(targetType: "user", targetId: targetId)
            }
        }
        .sheet(isPresented: $showingEditProfile, onDismiss: {
            // EditProfileViewは自前のMyPageViewModelを持つため、そこで更新した
            // アバター/ヘッダーはこの画面のviewModelに反映されない。閉じたら
            // 再取得して「設定したのに古い画像のまま」を防ぐ。
            Task { await viewModel.loadUserData() }
        }) {
            EditProfileView()
        }
        .alert("Delete Post", isPresented: $showingDeletePostAlert) {
            Button("Cancel", role: .cancel) {
                postToDelete = nil
            }
            Button("Delete", role: .destructive) {
                if let post = postToDelete {
                    Task {
                        await viewModel.deletePost(post)
                        postToDelete = nil
                    }
                }
            }
        } message: {
            Text("Are you sure you want to delete this post?")
        }
    }

    // Filter posts to only show those with images
    private var photoPosts: [Post] {
        viewModel.userPosts.filter { post in
            post.imageUrl != nil || post.imageData != nil
        }
    }

    // Filter posts to only show text-only posts
    private var textPosts: [Post] {
        viewModel.userPosts.filter { post in
            post.imageUrl == nil && post.imageData == nil && !post.text.isEmpty
        }
    }

    // Check if this is the current user's own profile
    private var isOwnProfile: Bool {
        // userIdがnil = タブバーから開いた自分のプロフィール。
        // 先にcurrentUserをguardすると、サインアウト直後などcurrentUserが
        // nilになった瞬間に自分の画面が「他人」と判定され、
        // 自分自身にフォロー/ブロックのUIが出てしまう
        if userId == nil { return true }
        guard let currentUserId = authManager.currentUser?.id else {
            return false
        }
        return userId == nil || userId?.lowercased() == currentUserId.lowercased()
    }

    //###########################################################################
    // MARK: - Profile Loading
    // Function: loadProfile
    // Overview: Load profile data for current or specified user
    // Processing: Check userId → Load own/other user data → Check follow status → Update loading state
    //###########################################################################

    private func loadProfile() async {
        SecureLogger.shared.info("TabBarProfileView loadProfile: userId=\(userId ?? "nil")")
        isLoadingProfile = true

        // If userId is provided, load that user's data
        if let targetUserId = userId {
            SecureLogger.shared.info("Loading other user profile: \(targetUserId)")
            await loadOtherUserProfile(userId: targetUserId)
            SecureLogger.shared.info("After loadOtherUserProfile: profile=\(viewModel.userProfile?.displayName ?? "nil"), posts=\(viewModel.userPosts.count)")

            // Check follow status if viewing someone else's profile
            if !isOwnProfile {
                // One authoritative fetch drives both flags so they can't disagree, and a
                // forced refresh (not cache-first) self-heals stale state left by a
                // block/unblock or a change made on another screen.
                let state = await followManager.refreshFollowState(userId: targetUserId)
                isFollowing = (state == .following)
                isPendingFollow = (state == .pending)
            }
        } else {
            // Otherwise load current user's data
            SecureLogger.shared.info("Loading current user data")
            await viewModel.loadUserData()
        }

        SecureLogger.shared.info("loadProfile complete: isLoadingProfile=false")
        isLoadingProfile = false
    }

    //###########################################################################
    // MARK: - Other User Profile Loading
    // Function: loadOtherUserProfile
    // Overview: Load another user's profile via ViewModel (MVVM compliant)
    // Processing: Delegate to MyPageViewModel.loadOtherUserProfile()
    //###########################################################################

    private func loadOtherUserProfile(userId: String) async {
        SecureLogger.shared.debug("TabBarProfileView: loadOtherUserProfile called")
        // Delegate to ViewModel - proper MVVM architecture
        await viewModel.loadOtherUserProfile(userId: userId)
        SecureLogger.shared.debug("TabBarProfileView: After load - posts count: \(viewModel.userPosts.count)")
    }

    //###########################################################################
    // MARK: - Follow Actions
    // Function: toggleFollow
    // Overview: Toggle follow/unfollow status for viewed user
    // Processing: Check if viewing other user → Call ViewModel follow/unfollow → Update UI state
    //###########################################################################

    private func toggleFollow() async {
        guard let targetUserId = userId, !isOwnProfile else { return }

        isLoadingFollow = true

        let success = await followManager.toggleFollow(userId: targetUserId)

        if success {
            let state = await followManager.refreshFollowState(userId: targetUserId)
            isFollowing = (state == .following)
            isPendingFollow = (state == .pending)
            // Refresh follower/following counts from DB
            await viewModel.refreshCounts(userId: targetUserId)
        }

        isLoadingFollow = false
    }
}

// MARK: - Content Tab Enum
enum ProfileContentTab: String, CaseIterable {
    case photos
    case texts
}

// MARK: - Content Tab Bar
struct ProfileContentTabBar: View {
    @Binding var selectedTab: ProfileContentTab

    var body: some View {
        HStack(spacing: 0) {
            Button(action: { selectedTab = .photos }) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 18))
                    .foregroundColor(selectedTab == .photos ? .white : .white.opacity(0.4))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }

            Button(action: { selectedTab = .texts }) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 18))
                    .foregroundColor(selectedTab == .texts ? .white : .white.opacity(0.4))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.white)
                    .frame(width: geo.size.width / 2, height: 1)
                    .offset(x: selectedTab == .photos ? 0 : geo.size.width / 2)
                    .animation(.easeInOut(duration: 0.2), value: selectedTab)
            }
            .frame(height: 1)
        }
    }
}

// MARK: - Text Post Row (Apple Music Playlist Style)
struct TextPostRow: View {
    let post: Post
    /// 自分のプロフィールでのみ、マップ公開中か自分だけかを出す
    var showsExpiry: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsExpiry {
                ExpiryBadge(post: post)
            }

            Text(post.text)
                .font(.system(size: 15))
                .foregroundColor(.white)
                .lineLimit(3)

            HStack(spacing: 12) {
                if let locationName = post.locationName {
                    HStack(spacing: 3) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10))
                        Text(locationName)
                    }
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.5))
                }

                Text(TimeFormatter.timeAgoString(from: post.createdAt))
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Profile Header View (Apple Music Style)
struct ProfileHeaderView: View {
    let userProfile: UserProfile?
    let userId: String?
    let postsCount: Int
    let followersCount: Int
    let followingCount: Int
    let isOwnProfile: Bool
    let isFollowing: Bool
    let isPendingFollow: Bool
    let isBlocked: Bool
    let isLoadingFollow: Bool
    @Binding var selectedUserIdForProfile: String?
    let onFollowToggle: () -> Void
    var onUnblock: (() -> Void)? = nil

    private let headerHeight: CGFloat = 120

    var body: some View {
        VStack(spacing: 0) {
            // Header Image (Twitter style)
            GeometryReader { geo in
                let minY = geo.frame(in: .global).minY
                let stretchHeight = max(headerHeight, headerHeight + minY)

                ZStack(alignment: .bottom) {
                    // ヘッダーは headerImageUrl のみを使う。以前は avatarUrl への
                    // フォールバックがあったが、プロフィール再取得前の一瞬や
                    // ヘッダー未設定時に「アイコンと同じ画像がヘッダーに出る」
                    // ように見えるバグ報告の原因になった（TestFlightで報告）。
                    if let heroUrl = userProfile?.headerImageUrl,
                       let url = URL(string: heroUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: geo.size.width, height: stretchHeight)
                                    .clipped()
                            case .failure, .empty:
                                headerPlaceholder(width: geo.size.width, height: stretchHeight)
                            @unknown default:
                                headerPlaceholder(width: geo.size.width, height: stretchHeight)
                            }
                        }
                    } else {
                        headerPlaceholder(width: geo.size.width, height: stretchHeight)
                    }
                }
                .offset(y: minY > 0 ? -minY : 0)
                .frame(height: stretchHeight)
            }
            .frame(height: headerHeight)

            // Avatar (overlapping header bottom, Twitter style)
            // Avatar (overlapping header)
            HStack {
                Circle()
                    .fill(MinimalDesign.Colors.secondaryBackground)
                    .frame(width: 80, height: 80)
                    .overlay(
                        Group {
                            if let avatarUrl = userProfile?.avatarUrl,
                               let url = URL(string: avatarUrl) {
                                AsyncImage(url: url) { image in
                                    image
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .clipShape(Circle())
                                } placeholder: {
                                    ProgressView()
                                }
                            } else {
                                Text(userProfile?.displayName?.prefix(1).uppercased() ?? "?")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                    )
                    .overlay(
                        Circle()
                            .stroke(MinimalDesign.Colors.background, lineWidth: 3)
                    )
                Spacer()

                // Follow/Blocking button (in avatar row, only for other users)
                if !isOwnProfile {
                    if isBlocked {
                        Button(action: { onUnblock?() }) {
                            Text("Blocking")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 110)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(Color.red)
                                )
                        }
                        .buttonStyle(.plain)
                        .offset(y: 20)
                    } else {
                        Button(action: onFollowToggle) {
                            HStack(spacing: 4) {
                                if isLoadingFollow {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle())
                                        .scaleEffect(0.7)
                                } else {
                                    Text(isFollowing ? "Following" : (isPendingFollow ? "Requested" : "Follow"))
                                        .font(.system(size: 13, weight: .semibold))
                                }
                            }
                            .foregroundColor((isFollowing || isPendingFollow) ? .white : .black)
                            .frame(width: 110)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill((isFollowing || isPendingFollow) ? Color.black : Color.white)
                                    .overlay(
                                        Capsule()
                                            .stroke((isFollowing || isPendingFollow) ? Color.white.opacity(0.3) : Color.clear, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingFollow)
                        .offset(y: 20)
                    }
                }
            }
            .padding(.horizontal, 16)
            .offset(y: -40)
            .padding(.bottom, -40)

            // Name + Stats (same row)
            HStack(alignment: .top) {
                // Left: Name + @username
                VStack(alignment: .leading, spacing: 2) {
                    if let displayName = userProfile?.displayName {
                        HStack(spacing: 4) {
                            Text(displayName)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)
                            if userProfile?.isPrivate == true {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.6))
                            }
                        }
                    }
                    if let userid = userProfile?.userid, !userid.isEmpty {
                        Text("@\(userid)")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }

                Spacer()

                // Right: Stats
                HStack(spacing: 14) {
                    StatView(count: postsCount, label: "posts")

                    if let profileUserId = userId ?? userProfile?.id {
                        NavigationLink(destination: FollowListView(userId: profileUserId, listType: .followers, selectedUserIdForProfile: $selectedUserIdForProfile)) {
                            StatView(count: followersCount, label: "followers")
                        }
                        .buttonStyle(PlainButtonStyle())

                        NavigationLink(destination: FollowListView(userId: profileUserId, listType: .following, selectedUserIdForProfile: $selectedUserIdForProfile)) {
                            StatView(count: followingCount, label: "following")
                        }
                        .buttonStyle(PlainButtonStyle())
                    } else {
                        StatView(count: followersCount, label: "followers")
                        StatView(count: followingCount, label: "following")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)

            // Bio
            if let bio = userProfile?.bio, !bio.isEmpty {
                Text(bio)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }



            // Bottom spacing
            Spacer()
                .frame(height: 16)
        }
    }

    private func headerPlaceholder(width: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color(red: 0.15, green: 0.15, blue: 0.2),
                        Color(red: 0.08, green: 0.08, blue: 0.12)
                    ]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: width, height: height)
            .overlay(
                Image(systemName: "person.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.white.opacity(0.15))
            )
    }
}

// MARK: - Profile Button Glass Modifier
struct ProfileButtonGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Stat View
struct StatView: View {
    let count: Int
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)

            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.7))
        }
    }
}

// MARK: - Photo Grid Item
struct PhotoGridItem: View {
    let post: Post
    /// 自分のプロフィールでのみ、期限切れ（自分だけに表示）を示す
    var showsExpiry: Bool = false

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let imageUrl = post.imageUrl, let url = URL(string: imageUrl) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geometry.size.width, height: geometry.size.width)
                                .clipped()
                        case .failure(_):
                            placeholderView(size: geometry.size.width)
                        case .empty:
                            ProgressView()
                                .frame(width: geometry.size.width, height: geometry.size.width)
                        @unknown default:
                            placeholderView(size: geometry.size.width)
                        }
                    }
                } else if let imageData = post.imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geometry.size.width, height: geometry.size.width)
                        .clipped()
                } else {
                    placeholderView(size: geometry.size.width)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(alignment: .topTrailing) {
            if showsExpiry && post.isExpired {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(5)
                    .background(Circle().fill(Color.black.opacity(0.5)))
                    .padding(5)
                    .accessibilityLabel("Only you can see this post")
            }
        }
    }

    //###########################################################################
    // MARK: - UI Helper Views
    // Function: placeholderView
    // Overview: Display placeholder for posts without images
    // Processing: Create colored rectangle with icon
    //###########################################################################

    private func placeholderView(size: CGFloat) -> some View {
        Rectangle()
            .fill(MinimalDesign.Colors.secondaryBackground)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "photo")
                    .font(.system(size: 24))
                    .foregroundColor(MinimalDesign.Colors.tertiary)
            )
    }
}

// MARK: - Post Detail Sheet
struct PostDetailSheet: View {
    let post: Post
    @EnvironmentObject var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    @State private var cachedImage: UIImage?
    @State private var showingOptions = false
    @State private var showingDeleteAlert = false
    @State private var showingPostReport = false

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    // Header with user info and ID
                    HStack(spacing: 12) {
                        // Avatar
                        Circle()
                            .fill(Color.white.opacity(0.15))
                            .frame(width: 40, height: 40)
                            .overlay(
                                Group {
                                    if post.isAnonymous {
                                        Image(systemName: "message.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundColor(.white)
                                    } else if let avatarUrl = post.authorAvatarUrl,
                                              let url = URL(string: avatarUrl) {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                                    .frame(width: 40, height: 40)
                                                    .clipShape(Circle())
                                            case .failure, .empty, _:
                                                Text(String(post.authorName.prefix(1)).uppercased())
                                                    .font(.system(size: 18, weight: .bold))
                                                    .foregroundColor(.white)
                                            }
                                        }
                                    } else {
                                        Text(String(post.authorName.prefix(1)).uppercased())
                                            .font(.system(size: 18, weight: .bold))
                                            .foregroundColor(.white)
                                    }
                                }
                            )

                        VStack(alignment: .leading, spacing: 4) {
                            // ID without @ symbol - larger and higher
                            if let userid = post.authorUserId {
                                Text(userid)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                            } else {
                                Text(String(post.authorId.prefix(8)))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                            }

                            // Location below ID
                            if let locationName = post.locationName {
                                Button(action: {
                                    // Post notification to move map to this location
                                    NotificationCenter.default.post(
                                        name: NSNotification.Name("NavigateToLocation"),
                                        object: nil,
                                        userInfo: [
                                            "latitude": post.location.latitude,
                                            "longitude": post.location.longitude
                                        ]
                                    )
                                    // Close the sheet
                                    dismiss()
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "location.fill")
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.6))
                                        Text(locationName)
                                            .font(.system(size: 13))
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    // Post image - cached to prevent reloading
                    if let cachedImage = cachedImage {
                        Image(uiImage: cachedImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity)
                    } else if let imageData = post.imageData,
                              let uiImage = UIImage(data: imageData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .onAppear {
                                cachedImage = uiImage
                            }
                    } else if let imageUrl = post.imageUrl,
                              let url = URL(string: imageUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: .infinity)
                            case .failure:
                                // Dark gray placeholder for failed image load
                                Rectangle()
                                    .fill(Color(white: 0.15))
                                    .aspectRatio(1, contentMode: .fit)
                                    .frame(maxWidth: .infinity)
                                    .overlay(
                                        VStack(spacing: 8) {
                                            Image(systemName: "photo")
                                                .font(.system(size: 48))
                                                .foregroundColor(.white.opacity(0.4))
                                            Text("Image unavailable")
                                                .font(.system(size: 14))
                                                .foregroundColor(.white.opacity(0.4))
                                        }
                                    )
                            case .empty:
                                // Dark gray placeholder during loading
                                Rectangle()
                                    .fill(Color(white: 0.15))
                                    .aspectRatio(1, contentMode: .fit)
                                    .frame(maxWidth: .infinity)
                                    .overlay(
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: .white.opacity(0.6)))
                                    )
                            @unknown default:
                                Rectangle()
                                    .fill(Color(white: 0.15))
                                    .aspectRatio(1, contentMode: .fit)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    } else {
                        // No image at all - show dark gray placeholder
                        Rectangle()
                            .fill(Color(white: 0.15))
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .overlay(
                                VStack(spacing: 8) {
                                    Image(systemName: "text.bubble")
                                        .font(.system(size: 48))
                                        .foregroundColor(.white.opacity(0.4))
                                    Text("Text post")
                                        .font(.system(size: 14))
                                        .foregroundColor(.white.opacity(0.4))
                                }
                            )
                    }

                    // Caption
                    if !post.text.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Text(post.text)
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }

                    // Time
                    HStack {
                        Text(TimeFormatter.timeAgoString(from: post.createdAt))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.5))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)

                    Spacer()
                }
            }
        }
        .navigationTitle("Post")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    showingOptions = true
                }) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
        }
        .sheet(isPresented: $showingPostReport) {
            ReportView(targetType: "post", targetId: post.id.uuidString)
        }
        .confirmationDialog("Post Options", isPresented: $showingOptions) {
            if !post.isAnonymous,
               let currentUserId = authManager.currentUser?.id,
               post.authorId.lowercased() == currentUserId.lowercased() {
                Button("Delete Post", role: .destructive) {
                    showingDeleteAlert = true
                }
            } else {
                Button("Report Post", role: .destructive) {
                    showingPostReport = true
                }
            }
            Button("Cancel", role: .cancel) { }
        }
        .alert("Delete Post", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                Task {
                    await deletePost()
                }
            }
        } message: {
            Text("Are you sure you want to delete this post?")
        }
        .onAppear {
            // Cache image on appear if available
            if cachedImage == nil {
                if let imageData = post.imageData, let uiImage = UIImage(data: imageData) {
                    cachedImage = uiImage
                }
            }

        }
    }

    private func deletePost() async {
        let success = await PostManager.shared.deletePost(post.id)
        if success {
            dismiss()
        }
    }
}

#Preview {
    NavigationStack {
        TabBarProfileView()
    }
}

// MARK: - Post navigation broadcast
extension Notification.Name {
    /// プロフィール内の投稿タップ。MainTabViewが受けてオーバーレイを畳み、
    /// マップをその投稿の場所へ寄せる
    static let navigateToPostOnMap = Notification.Name("DoCo.navigateToPostOnMap")
}

extension Notification {
    static let navigateToPostKey = "post"
}
