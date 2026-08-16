//======================================================================
// MARK: - NotificationListView.swift
// Purpose: Display notifications (follows)
// Path: DoCo/Views/Notifications/NotificationListView.swift
//======================================================================

import SwiftUI
import Combine

struct NotificationListView: View {
    @StateObject private var viewModel = NotificationViewModel()
    @EnvironmentObject var notificationService: NotificationService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            // Background
            Color(red: 0x12 / 255.0, green: 0x12 / 255.0, blue: 0x12 / 255.0)
                .ignoresSafeArea()

            // Content
            if viewModel.isLoading {
                VStack {
                    Spacer()
                    ProgressView()
                        .tint(.white)
                    Text("Loading notifications...")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                        .padding(.top, 8)
                    Spacer()
                }
            } else if viewModel.notifications.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "bell.slash")
                        .font(.system(size: 48))
                        .foregroundColor(.white.opacity(0.5))

                    Text("No Notifications")
                        .font(.title3)
                        .fontWeight(.medium)
                        .foregroundColor(.white)

                    Text("When someone follows you, you'll see it here.")
                        .font(.body)
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // Follow requests appear inline below with Accept/Reject buttons
                        // (no separate "Follow Requests" entry — it was a duplicate).
                        ForEach(viewModel.notifications) { notification in
                            NotificationRowView(notification: notification, viewModel: viewModel)

                            if notification.id != viewModel.notifications.last?.id {
                                Divider()
                                    .background(Color.white.opacity(0.2))
                                    .padding(.leading, 70)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            Task {
                await viewModel.loadNotifications()
                await notificationService.markAllAsRead()
                await viewModel.loadNotifications()
            }
        }
        .refreshable {
            await viewModel.loadNotifications()
        }
        .onDisappear {
            Task {
                await notificationService.loadUnreadCount()
            }
        }
    }
}

// MARK: - Notification Row
struct NotificationRowView: View {
    let notification: AppNotification
    @ObservedObject var viewModel: NotificationViewModel
    @EnvironmentObject var followManager: FollowManager
    @State private var isLoading = false
    @State private var hasChecked = false
    @State private var showingProfile = false

    /// A follow_request still awaiting approval -> show Accept/Reject. Derived from the
    /// view model (not local @State) so it survives LazyVStack row recycling on scroll;
    /// accepting/rejecting updates the view model, which re-renders this row.
    private var isPendingRequest: Bool {
        notification.type == .follow_request
            && viewModel.pendingRequesterIds.contains(notification.actorId.lowercased())
    }

    /// Accept/Reject request in flight — from the view model so it survives row recycling.
    private var isRequestLoading: Bool {
        viewModel.inFlightRequestIds.contains(notification.id)
    }

    private var isFollowNotification: Bool {
        notification.type == .follow || notification.type == .follow_request || notification.type == .follow_accepted
    }

    // Drive the button from the shared @Published follow cache so it always reflects
    // the real state. A local @State copy could go stale (e.g. after the list reloads)
    // and leave the button showing "Follow" even after a successful follow.
    private var followState: FollowState {
        followManager.followStatusCache[notification.actorId.lowercased()] ?? .none
    }

    /// Button appearance per follow state (explicit switch over the nested ternaries).
    private var followButtonStyle: (text: String, foreground: Color, background: Color, stroke: Color) {
        switch followState {
        case .following:
            return ("Following", .white, .black, Color.white.opacity(0.3))
        case .pending:
            return ("Requested", .white, .black, Color.white.opacity(0.3))
        case .none:
            return ("Follow", .black, .white, .clear)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Avatar (tappable → profile)
            Button(action: { showingProfile = true }) {
                if let avatarUrl = notification.actorAvatarUrl,
                   let url = URL(string: avatarUrl) {
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        avatarPlaceholder
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                } else {
                    avatarPlaceholder
                }
            }
            .buttonStyle(PlainButtonStyle())

            // Content (tappable → profile)
            Button(action: { showingProfile = true }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(notification.message)
                        .font(.system(size: 15))
                        .foregroundColor(.white)
                        .lineLimit(2)

                    Text(notification.timeAgo)
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .buttonStyle(PlainButtonStyle())

            Spacer()

            // A still-pending follow request -> Accept / Reject. Otherwise (including right
            // after accepting) a follow-back button, so the user can make it mutual.
            if isPendingRequest {
                if isRequestLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.7)
                        .frame(width: 90, height: 28)
                } else {
                    HStack(spacing: 8) {
                        Button(action: { handleRequest(accept: true) }) {
                            Text("Accept")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 14)
                                .frame(height: 28)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                        }
                        .buttonStyle(PlainButtonStyle())

                        Button(action: { handleRequest(accept: false) }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.white.opacity(0.15)))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            } else if isFollowNotification {
                Button(action: { toggleFollow() }) {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.7)
                            .frame(width: 90, height: 28)
                    } else {
                        let style = followButtonStyle
                        Text(style.text)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(style.foreground)
                            .frame(width: 90, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(style.background)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(style.stroke, lineWidth: 1)
                                    )
                            )
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(isLoading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .fullScreenCover(isPresented: $showingProfile) {
            UserProfileView(
                userName: notification.actorName,
                userId: notification.actorId,
                isPresented: $showingProfile
            )
        }
        .background(notification.isRead ? Color.clear : Color.white.opacity(0.05))
        .onAppear {
            if isFollowNotification && !hasChecked {
                hasChecked = true
                Task {
                    // Force a fresh DB fetch (not cache-first) so the button reflects the
                    // real relationship even when the cache is stale — e.g. the actor was
                    // blocked then unblocked, which removed any prior follow. Cache-first
                    // would keep showing "Following" here.
                    _ = await followManager.refreshFollowState(userId: notification.actorId)
                }
            }
        }
    }

    private var avatarPlaceholder: some View {
        Circle()
            .fill(Color.white.opacity(0.15))
            .frame(width: 44, height: 44)
            .overlay(
                Image(systemName: notification.iconName)
                    .font(.system(size: 18))
                    .foregroundColor(.white)
            )
    }

    private func toggleFollow() {
        isLoading = true
        Task {
            // toggleFollow updates followManager.followStatusCache (@Published), which
            // the `isFollowing` computed property reads — the button re-renders itself.
            _ = await followManager.toggleFollow(userId: notification.actorId)
            isLoading = false
        }
    }

    /// Approve or deny an incoming follow request directly from the notification row.
    /// On accept the row switches to a follow-back button (Accept only makes them follow
    /// you; following back for a mutual follow is a separate action).
    private func handleRequest(accept: Bool) {
        Task {
            // Outcome AND loading state are hoisted to the view model (pendingRequesterIds
            // / inFlightRequestIds), so both survive LazyVStack row recycling — no local
            // isLoading here, which would reset on recycle and allow a double-submit.
            _ = await viewModel.respondToFollowRequest(notification, accept: accept)
        }
    }
}

// MARK: - Notification Model
struct AppNotification: Identifiable {
    let id: String
    let type: NotificationType
    let actorName: String
    let actorId: String
    let actorAvatarUrl: String?
    let postId: String?
    let createdAt: Date
    let isRead: Bool

    var message: String {
        switch type {
        case .follow:
            return "\(actorName) started following you"
        case .follow_request:
            return "\(actorName) requested to follow you"
        case .follow_accepted:
            return "\(actorName) accepted your follow request"
        case .like:
            return "\(actorName) liked your post"
        case .comment:
            return "\(actorName) commented on your post"
        case .new_post:
            return "\(actorName) shared a new post"
        }
    }

    var iconName: String {
        switch type {
        case .follow, .follow_accepted:
            return "person.fill.badge.plus"
        case .follow_request:
            return "person.badge.clock"
        case .like:
            return "heart.fill"
        case .comment:
            return "message.fill"
        case .new_post:
            return "mappin.circle.fill"
        }
    }

    var timeAgo: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: createdAt, relativeTo: Date())
    }
}

enum NotificationType: String, Codable {
    case follow
    case follow_request
    case follow_accepted
    case like
    case comment
    /// フォロー中ユーザーの新規投稿(DBのnotify_followers_on_postトリガーが作る)。
    /// ここに無いとSupabaseServiceのフォールバックで.followとして表示されてしまう
    case new_post
}

// MARK: - ViewModel
@MainActor
class NotificationViewModel: ObservableObject {
    @Published var notifications: [AppNotification] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    /// IDs (lowercased) of users with a still-pending follow request to me. Used to show
    /// Accept/Reject (instead of a follow-back button) on follow_request notification rows.
    @Published var pendingRequesterIds: Set<String> = []
    /// Notification ids whose Accept/Reject request is in flight. Hoisted here (not local
    /// row @State) so the spinner/disabled state survives LazyVStack recycling and the
    /// user can't double-submit by scrolling away and back mid-request.
    @Published var inFlightRequestIds: Set<String> = []

    func loadNotifications() async {
        isLoading = true
        errorMessage = nil

        // Fetch notifications and pending requests in parallel (independent queries).
        async let notificationsTask = SupabaseService.shared.getNotifications()
        async let pendingTask = SupabaseService.shared.getPendingFollowRequests()
        let (fetchedNotifications, pendingRequests) = await (notificationsTask, pendingTask)

        notifications = fetchedNotifications
        // Mark which notification rows are still-pending requests (show Accept/Reject).
        pendingRequesterIds = Set(pendingRequests.map { $0.id.lowercased() })

        isLoading = false
    }

    /// Accept or reject a follow request from a notification row. Updates shared state so
    /// the result survives LazyVStack row recycling: the requester is removed from
    /// pendingRequesterIds (the row stops showing Accept/Reject — for accept it falls back
    /// to a follow-back button), and on reject the notification (which the server deletes)
    /// is dropped from the list.
    func respondToFollowRequest(_ notification: AppNotification, accept: Bool) async -> Bool {
        guard !inFlightRequestIds.contains(notification.id) else { return false } // ignore double-tap
        inFlightRequestIds.insert(notification.id)
        defer { inFlightRequestIds.remove(notification.id) }

        let ok = accept
            ? await SupabaseService.shared.acceptFollowRequest(fromUserId: notification.actorId)
            : await SupabaseService.shared.rejectFollowRequest(fromUserId: notification.actorId)
        guard ok else { return false }

        pendingRequesterIds.remove(notification.actorId.lowercased())
        if !accept {
            notifications.removeAll { $0.id == notification.id }
        }
        return true
    }
}

#Preview {
    NavigationStack {
        NotificationListView()
    }
}
