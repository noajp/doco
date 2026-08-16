//======================================================================
// MARK: - NotificationSettingsView.swift
// Purpose: Per-user push notification on/off switches
// Path: DoCo/Views/Settings/NotificationSettingsView.swift
//======================================================================

import SwiftUI
import Combine
import UserNotifications
import Supabase

//###############################################################################
// MARK: - View Model
//###############################################################################

@MainActor
final class NotificationPreferencesViewModel: ObservableObject {
    @Published var pushEnabled = true
    @Published var pushFollows = true
    @Published var pushPosts = true
    @Published var pushLikes = true
    @Published var pushComments = true

    @Published var isLoading = true
    /// iOS本体側で通知が拒否されている場合は、アプリ内トグルより先にそちらの解除が必要
    @Published var systemAuthorized = true

    private let logger = SecureLogger.shared
    /// 読み込み中の書き戻しを防ぐフラグ(初期値の反映でsaveが走らないように)
    private var isApplyingLoadedValues = false

    struct Row: Codable {
        let push_enabled: Bool
        let push_follows: Bool
        let push_posts: Bool
        let push_likes: Bool
        let push_comments: Bool
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        systemAuthorized = settings.authorizationStatus == .authorized ||
                           settings.authorizationStatus == .provisional

        do {
            let session = try await supabase.auth.session
            let response = try await supabase
                .from("notification_preferences")
                .select("push_enabled,push_follows,push_posts,push_likes,push_comments")
                .eq("user_id", value: session.user.id.uuidString.lowercased())
                .limit(1)
                .execute()

            let rows = try JSONDecoder().decode([Row].self, from: response.data)
            isApplyingLoadedValues = true
            if let row = rows.first {
                pushEnabled = row.push_enabled
                pushFollows = row.push_follows
                pushPosts = row.push_posts
                pushLikes = row.push_likes
                pushComments = row.push_comments
            }
            // 行が無い場合は既定(全てオン)のまま。保存時に作成される
            isApplyingLoadedValues = false
        } catch {
            isApplyingLoadedValues = false
            logger.error("Failed to load notification preferences: \(error.localizedDescription)")
        }
    }

    func save() async {
        guard !isApplyingLoadedValues else { return }
        do {
            // user_idはRLS(user_id = auth.uid())とズレないようセッションから取る
            let session = try await supabase.auth.session
            let payload: [String: AnyJSON] = [
                "user_id": .string(session.user.id.uuidString.lowercased()),
                "push_enabled": .bool(pushEnabled),
                "push_follows": .bool(pushFollows),
                "push_posts": .bool(pushPosts),
                "push_likes": .bool(pushLikes),
                "push_comments": .bool(pushComments),
                "updated_at": .string(ISO8601DateFormatter().string(from: Date()))
            ]
            try await supabase
                .from("notification_preferences")
                .upsert(payload, onConflict: "user_id")
                .execute()
            logger.info("Notification preferences saved")
        } catch {
            logger.error("Failed to save notification preferences: \(error.localizedDescription)")
        }
    }
}

//###############################################################################
// MARK: - View
//###############################################################################

struct NotificationSettingsView: View {
    @StateObject private var viewModel = NotificationPreferencesViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: MinimalDesign.Spacing.lg) {
                // iOS本体で拒否されている場合の導線
                if !viewModel.systemAuthorized {
                    systemDisabledBanner
                }

                SectionHeader(title: "Push Notifications")
                VStack(alignment: .leading, spacing: 0) {
                    toggleRow(
                        icon: "bell.circle",
                        title: "Allow Notifications",
                        isOn: $viewModel.pushEnabled
                    )
                }

                SectionHeader(title: "What to notify me about")
                VStack(alignment: .leading, spacing: 0) {
                    toggleRow(icon: "person.badge.plus", title: "New Followers", isOn: $viewModel.pushFollows)
                    Divider().padding(.leading, 48)
                    toggleRow(icon: "mappin.and.ellipse", title: "Posts from People You Follow", isOn: $viewModel.pushPosts)
                    Divider().padding(.leading, 48)
                    toggleRow(icon: "heart", title: "Likes", isOn: $viewModel.pushLikes)
                    Divider().padding(.leading, 48)
                    toggleRow(icon: "message", title: "Comments", isOn: $viewModel.pushComments)
                }
                // マスターがオフなら個別設定は操作できない
                .disabled(!viewModel.pushEnabled)
                .opacity(viewModel.pushEnabled ? 1 : 0.4)

                Text("Turning these off stops push notifications on your device. Your activity still appears in the in-app notification list.")
                    .font(.system(size: 12))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)

                Spacer(minLength: 40)
            }
            .padding(.top, 8)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { dismiss() }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
        }
        .task {
            await viewModel.load()
        }
    }

    private var systemDisabledBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notifications are turned off for DoCo in iOS Settings.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(MinimalDesign.Colors.text)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(MinimalDesign.Colors.secondaryBackground)
        .cornerRadius(12)
        .padding(.horizontal, 16)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(MinimalDesign.Colors.text)
                .frame(width: 24)

            Toggle(isOn: isOn) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(MinimalDesign.Colors.text)
            }
            .tint(.white)
            .onChange(of: isOn.wrappedValue) { _, _ in
                Task { await viewModel.save() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
