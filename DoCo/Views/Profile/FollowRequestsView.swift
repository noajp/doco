//======================================================================
// MARK: - FollowRequestsView.swift
// Purpose: Display and manage pending follow requests for private accounts
// Path: DoCo/Views/Profile/FollowRequestsView.swift
//======================================================================

import SwiftUI

struct FollowRequestsView: View {
    @State private var requests: [UserProfile] = []
    @State private var isLoading = true
    @State private var processedIds: Set<String> = []

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            if isLoading {
                ProgressView()
                    .tint(.white)
            } else if requests.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "person.badge.clock")
                        .font(.system(size: 40))
                        .foregroundColor(.white.opacity(0.4))
                    Text("No pending requests")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(requests, id: \.id) { user in
                            if !processedIds.contains(user.id) {
                                FollowRequestRow(
                                    user: user,
                                    onAccept: {
                                        Task {
                                            let success = await SupabaseService.shared.acceptFollowRequest(fromUserId: user.id)
                                            if success {
                                                withAnimation { processedIds.insert(user.id) }
                                            }
                                        }
                                    },
                                    onReject: {
                                        Task {
                                            let success = await SupabaseService.shared.rejectFollowRequest(fromUserId: user.id)
                                            if success {
                                                withAnimation { processedIds.insert(user.id) }
                                            }
                                        }
                                    }
                                )
                                Divider()
                                    .background(Color.white.opacity(0.1))
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Follow Requests")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            requests = await SupabaseService.shared.getPendingFollowRequests()
            isLoading = false
        }
    }
}

// MARK: - Follow Request Row

private struct FollowRequestRow: View {
    let user: UserProfile
    let onAccept: () -> Void
    let onReject: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Avatar
            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 44, height: 44)
                .overlay(
                    Group {
                        if let avatarUrl = user.avatarUrl, let url = URL(string: avatarUrl) {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                } else {
                                    initialText
                                }
                            }
                        } else {
                            initialText
                        }
                    }
                )

            // Name
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName ?? "User")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                if let userid = user.userid, !userid.isEmpty {
                    Text("@\(userid)")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                }
            }

            Spacer()

            // Accept button
            Button(action: onAccept) {
                Text("Accept")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(Color.white)
                    .clipShape(Capsule())
            }

            // Reject button
            Button(action: onReject) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.6))
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var initialText: some View {
        Text(String((user.displayName ?? "?").prefix(1)).uppercased())
            .font(.system(size: 18, weight: .bold))
            .foregroundColor(.white)
    }
}
