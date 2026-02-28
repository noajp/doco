//======================================================================
// MARK: - BlockedUsersView.swift
// Purpose: Display and manage blocked users list
// Path: DoCo/Views/Settings/BlockedUsersView.swift
//======================================================================

import SwiftUI

//###########################################################################
// MARK: - Blocked Users View
// Function: BlockedUsersView
// Overview: Settings screen showing blocked users with unblock option
// Processing: Load blocked users → Display list → Handle unblock action
//###########################################################################

struct BlockedUsersView: View {
    @EnvironmentObject var blockService: BlockService
    @State private var blockedUsers: [BlockedUserInfo] = []
    @State private var isLoading = true
    @State private var userToUnblock: BlockedUserInfo?

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            if isLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
            } else if blockedUsers.isEmpty {
                emptyStateView
            } else {
                blockedUsersList
            }
        }
        .navigationTitle("Blocked Users")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            Task {
                blockedUsers = await blockService.getBlockedUsers()
                isLoading = false
            }
        }
        .alert("Unblock User", isPresented: .init(
            get: { userToUnblock != nil },
            set: { if !$0 { userToUnblock = nil } }
        )) {
            Button("Cancel", role: .cancel) {
                userToUnblock = nil
            }
            Button("Unblock", role: .destructive) {
                if let user = userToUnblock {
                    Task {
                        let success = await blockService.unblockUser(userId: user.userId)
                        if success {
                            blockedUsers.removeAll { $0.userId == user.userId }
                        }
                        userToUnblock = nil
                    }
                }
            }
        } message: {
            if let user = userToUnblock {
                Text("Are you sure you want to unblock \(user.displayName)? They will be able to see your posts and interact with you again.")
            }
        }
    }

    // MARK: - Empty State
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 48))
                .foregroundColor(.white.opacity(0.5))

            Text("No Blocked Users")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white.opacity(0.8))

            Text("Users you block will appear here.")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.5))
        }
    }

    // MARK: - Blocked Users List
    private var blockedUsersList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(blockedUsers) { user in
                    blockedUserRow(user: user)

                    Divider()
                        .background(Color.white.opacity(0.1))
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: - User Row
    private func blockedUserRow(user: BlockedUserInfo) -> some View {
        HStack(spacing: 12) {
            // Avatar
            Circle()
                .fill(MinimalDesign.Colors.secondaryBackground)
                .frame(width: 44, height: 44)
                .overlay(
                    Group {
                        if let avatarUrl = user.avatarUrl,
                           let url = URL(string: avatarUrl) {
                            AsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .clipShape(Circle())
                            } placeholder: {
                                Text(String(user.displayName.prefix(1)).uppercased())
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        } else {
                            Text(String(user.displayName.prefix(1)).uppercased())
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    }
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white)

                Text("Blocked")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.5))
            }

            Spacer()

            Button(action: {
                userToUnblock = user
            }) {
                Text("Unblock")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(MinimalDesign.Colors.secondaryBackground)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                    )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
