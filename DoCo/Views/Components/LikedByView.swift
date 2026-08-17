//======================================================================
// MARK: - LikedByView.swift
// Purpose: List the users who liked a post
// Path: DoCo/Views/Components/LikedByView.swift
//======================================================================

import SwiftUI

struct LikedByView: View {
    let postId: UUID
    /// タップされたユーザー。呼び出し側がプロフィールを開く
    @Binding var selectedUserIdForProfile: String?
    @Binding var isPresented: Bool

    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var blockService: BlockService

    @State private var likers: [UserProfile] = []
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            // ヘッダー(閉じるはプルダウンに任せるので✕は置かない)
            Text("Likes")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .padding(.top, 18)
                .padding(.bottom, 12)

            Divider().overlay(Color.white.opacity(0.15))

            if isLoading {
                Spacer()
                ProgressView().tint(.white)
                Spacer()
            } else if visibleLikers.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "heart")
                        .font(.system(size: 36))
                        .foregroundColor(.white.opacity(0.3))
                    Text("No likes yet")
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.6))
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleLikers) { user in
                            Button {
                                selectedUserIdForProfile = user.id
                                isPresented = false
                            } label: {
                                likerRow(user)
                            }
                            .buttonStyle(PlainButtonStyle())

                            if user.id != visibleLikers.last?.id {
                                Divider()
                                    .background(Color.white.opacity(0.1))
                                    .padding(.leading, 70)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .background(MinimalDesign.Colors.background)
        .task {
            likers = await SupabaseService.shared.fetchLikers(postId: postId)
            isLoading = false
        }
    }

    /// ブロック中のユーザーは出さない(投稿・コメントと同じ方針)
    private var visibleLikers: [UserProfile] {
        likers.filter { !blockService.isBlocked(userId: $0.id) }
    }

    private func likerRow(_ user: UserProfile) -> some View {
        HStack(spacing: 12) {
            avatar(for: user)
                .frame(width: 44, height: 44)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(user.displayName ?? "Unknown User")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)

                if let userid = user.userid {
                    Text("@\(userid)")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func avatar(for user: UserProfile) -> some View {
        if let urlString = user.avatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    initialPlaceholder(for: user)
                }
            }
        } else {
            initialPlaceholder(for: user)
        }
    }

    private func initialPlaceholder(for user: UserProfile) -> some View {
        Circle()
            .fill(MinimalDesign.Colors.secondaryBackground)
            .overlay(
                Text((user.displayName ?? user.userid ?? "U").prefix(1).uppercased())
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
            )
    }
}
