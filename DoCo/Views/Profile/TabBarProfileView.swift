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

    @StateObject private var viewModel: MyPageViewModel
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var followManager: FollowManager
    @EnvironmentObject var likeService: LikeService
    // @EnvironmentObject var commentService: CommentService
    @EnvironmentObject var blockService: BlockService
    @EnvironmentObject var notificationService: NotificationService
    @State private var selectedPost: Post?
    @State private var showingEditProfile = false
    @State private var showingSettings = false
    @State private var showingAuth = false
    @State private var isFollowing = false
    @State private var isLoadingFollow = false
    @State private var isLoadingProfile = true
    @State private var showingProfileOptions = false
    @State private var showingBlockAlert = false
    @State private var showingReport = false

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

    init(userId: String? = nil, selectedUserIdForProfile: Binding<String?> = .constant(nil)) {
        self.userId = userId
        self._selectedUserIdForProfile = selectedUserIdForProfile

        // IMPORTANT: Prevent auto-loading when viewing another user's profile
        // If userId is provided, we'll manually load that user's data
        let shouldAutoLoad = (userId == nil)
        _viewModel = StateObject(wrappedValue: MyPageViewModel(shouldAutoLoad: shouldAutoLoad))
    }

    var body: some View {
        ZStack {
            // Background layer (solid black #121212)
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
                        postsCount: photoPosts.count,
                        followersCount: viewModel.followersCount,
                        followingCount: viewModel.followingCount,
                        isOwnProfile: isOwnProfile,
                        isFollowing: isFollowing,
                        isLoadingFollow: isLoadingFollow,
                        selectedUserIdForProfile: $selectedUserIdForProfile,
                        onEditProfile: {
                            showingEditProfile = true
                        },
                        onFollowToggle: {
                            Task {
                                await toggleFollow()
                            }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 20)

                    Divider()
                        .background(Color.white.opacity(0.2))

                    // Photo Grid
                    if photoPosts.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 48))
                                .foregroundColor(.white.opacity(0.5))

                            Text("No Photos Yet")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))

                            Text("Share photos to see them here")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    } else {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(photoPosts) { post in
                                PhotoGridItem(post: post)
                                    .onTapGesture {
                                        selectedPost = post
                                    }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .opacity(isLoadingProfile ? 0 : 1)
        }
        .onAppear {
            Task {
                await loadProfile()
            }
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
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isOwnProfile {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        // Notification Bell
                        NavigationLink(destination: NotificationListView()) {
                            Image(systemName: "bell")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.white)
                                .overlay(alignment: .topTrailing) {
                                    if notificationService.unreadCount > 0 {
                                        Circle()
                                            .fill(.red)
                                            .frame(width: 8, height: 8)
                                            .offset(x: 3, y: -3)
                                    }
                                }
                        }

                        // Settings Menu
                        NavigationLink(destination: SettingsView(isPresented: $showingSettings, showingAuth: $showingAuth)) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 16, weight: .medium))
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
                            .font(.system(size: 16, weight: .medium))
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
            Text("Are you sure you want to block this user? You will no longer see their posts or comments, and they will not be able to see yours.")
        }
        .sheet(isPresented: $showingReport) {
            if let targetId = userId {
                ReportView(targetType: "user", targetId: targetId)
            }
        }
        .navigationDestination(isPresented: $showingEditProfile) {
            ProfileEditView()
        }
        .navigationDestination(item: $selectedPost) { post in
            PostDetailSheet(post: post)
                .environmentObject(likeService)
                // .environmentObject(commentService)
                .environmentObject(authManager)
        }
    }

    // Filter posts to only show those with images
    private var photoPosts: [Post] {
        viewModel.userPosts.filter { post in
            post.imageUrl != nil || post.imageData != nil
        }
    }

    // Check if this is the current user's own profile
    private var isOwnProfile: Bool {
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
                isFollowing = await followManager.isFollowing(userId: targetUserId)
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
            // Re-check follow status to ensure UI is in sync
            isFollowing = await followManager.isFollowing(userId: targetUserId)
        }

        isLoadingFollow = false
    }
}

// MARK: - Profile Header View
struct ProfileHeaderView: View {
    let userProfile: UserProfile?
    let userId: String?
    let postsCount: Int
    let followersCount: Int
    let followingCount: Int
    let isOwnProfile: Bool
    let isFollowing: Bool
    let isLoadingFollow: Bool
    @Binding var selectedUserIdForProfile: String?
    let onEditProfile: () -> Void
    let onFollowToggle: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                // Profile Avatar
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
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                    )

                // Stats
                StatView(count: postsCount, label: "Posts")

                if let profileUserId = userId ?? userProfile?.id {
                    NavigationLink(destination: FollowListView(userId: profileUserId, listType: .followers, selectedUserIdForProfile: $selectedUserIdForProfile)) {
                        StatView(count: followersCount, label: "Followers")
                    }
                    .buttonStyle(PlainButtonStyle())

                    NavigationLink(destination: FollowListView(userId: profileUserId, listType: .following, selectedUserIdForProfile: $selectedUserIdForProfile)) {
                        StatView(count: followingCount, label: "Following")
                    }
                    .buttonStyle(PlainButtonStyle())
                } else {
                    StatView(count: followersCount, label: "Followers")
                    StatView(count: followingCount, label: "Following")
                }

                Spacer()
            }

            // Edit Profile or Follow Button
            if isOwnProfile {
                Button(action: onEditProfile) {
                    Text("Edit Profile")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Color(red: 0x12 / 255.0, green: 0x12 / 255.0, blue: 0x12 / 255.0))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.white.opacity(0.5), lineWidth: 1)
                        )
                }
            } else {
                Button(action: onFollowToggle) {
                    HStack(spacing: 4) {
                        if isLoadingFollow {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle())
                                .scaleEffect(0.7)
                        } else {
                            Text(isFollowing ? "Following" : "Follow")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(isFollowing ? Color(red: 0x12 / 255.0, green: 0x12 / 255.0, blue: 0x12 / 255.0) : Color(red: 0.0, green: 0.55, blue: 0.75))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.5), lineWidth: 1)
                    )
                }
                .disabled(isLoadingFollow)
            }

            // Display Name and Bio
            VStack(alignment: .leading, spacing: 4) {
                if let displayName = userProfile?.displayName {
                    Text(displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }

                if let userid = userProfile?.userid {
                    Text("@\(userid)")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.white.opacity(0.6))
                }

                if let bio = userProfile?.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(3)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
    @EnvironmentObject var likeService: LikeService
    // @EnvironmentObject var commentService: CommentService
    @EnvironmentObject var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    // @State private var showingComments = false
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

                    // Action buttons (like, comment)
                    HStack(spacing: 16) {
                        Spacer()

                        // Like button
                        Button(action: {
                            handleLike()
                        }) {
                            Image(systemName: likeService.isLiked(post.id) ? "heart.fill" : "heart")
                                .font(.system(size: 20, weight: .regular))
                                .foregroundColor(likeService.isLiked(post.id) ? .red : .white)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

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

            // commentService.loadComments(for: post.id)
            Task {
                await likeService.loadLikes(for: post.id, userId: authManager.currentUser?.id)
            }
        }
    }

    private func handleLike() {
        guard let userId = authManager.currentUser?.id else { return }
        let newState = likeService.toggleLike(for: post, userId: userId)
        if newState {
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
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
