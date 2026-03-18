//======================================================================
// MARK: - PostDetailView.swift
// Purpose: Instagram-style post detail view with like, comment, and delete
// Path: DoCo/Views/Posts/PostDetailView.swift
//======================================================================

import SwiftUI
import CoreLocation

struct PostDetailView: View {
    let post: Post
    @Binding var isPresented: Bool
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var likeService: LikeService
    @EnvironmentObject var commentService: CommentService
    @State private var showingDeleteAlert = false
    @State private var showingOptions = false
    @State private var showingComments = false
    @State private var showingReport = false
    @State private var cachedImage: UIImage?

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            ScrollView {
                    VStack(spacing: 0) {
                        // Header with user info and location
                        headerView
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
                                    Rectangle()
                                        .fill(Color.gray.opacity(0.3))
                                        .frame(maxWidth: .infinity)
                                        .overlay(
                                            Image(systemName: "photo")
                                                .font(.system(size: 48))
                                                .foregroundColor(.white.opacity(0.5))
                                        )
                                case .empty:
                                    Rectangle()
                                        .fill(Color.gray.opacity(0.3))
                                        .frame(maxWidth: .infinity)
                                        .overlay(ProgressView())
                                @unknown default:
                                    EmptyView()
                                }
                            }
                        }

                        // Action buttons (like, comment)
                        actionButtonsView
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
                            Text(timeAgoText(from: post.createdAt))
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
        .sheet(isPresented: $showingComments) {
            CommentView(post: post)
                .environmentObject(commentService)
                .environmentObject(authManager)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingReport) {
            ReportView(targetType: "post", targetId: post.id.uuidString)
        }
        .confirmationDialog("Post Options", isPresented: $showingOptions) {
            if post.authorId.lowercased() == authManager.currentUser?.id.lowercased() {
                Button("Delete Post", role: .destructive) {
                    showingDeleteAlert = true
                }
            } else {
                Button("Report Post", role: .destructive) {
                    showingReport = true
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
    }

    // MARK: - Header View
    private var headerView: some View {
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
                        navigateToLocation()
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
    }

    // MARK: - Action Buttons
    private var actionButtonsView: some View {
        HStack(spacing: 16) {
            // Like button
            Button(action: {
                handleLike()
            }) {
                Image(systemName: likeService.isLiked(post.id) ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundColor(likeService.isLiked(post.id) ? .red : .white)
            }

            // Comment button
            Button(action: {
                showingComments = true
            }) {
                Image(systemName: "bubble.right")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundColor(.white)
            }

            Spacer()
        }
    }

    // MARK: - Actions
    private func navigateToLocation() {
        // Post notification to move map to this location
        NotificationCenter.default.post(
            name: NSNotification.Name("NavigateToLocation"),
            object: nil,
            userInfo: [
                "latitude": post.location.latitude,
                "longitude": post.location.longitude
            ]
        )

        // Close the detail view
        isPresented = false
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
            isPresented = false
        }
    }

    private func timeAgoText(from date: Date) -> String {
        return TimeFormatter.timeAgoString(from: date)
    }
}
