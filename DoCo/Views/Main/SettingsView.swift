//======================================================================
// MARK: - SettingsView.swift
// Purpose: App settings and preferences interface
// Path: DoCo/Views/SettingsView.swift
//======================================================================
import SwiftUI

struct SettingsView: View {
    @Binding var isPresented: Bool
    @Binding var showingAuth: Bool
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: MinimalDesign.Spacing.lg) {
                // Account Section
                if authManager.isAuthenticated {
                    SectionHeader(title: "Account")
                    VStack(alignment: .leading, spacing: 0) {
                        NavigationLink(destination: AccountSettingsView()) {
                            SettingsRow(icon: "person.circle", title: "Account Settings")
                        }
                    }
                }

                // Notifications Section
                if authManager.isAuthenticated {
                    SectionHeader(title: "Notifications")
                    VStack(alignment: .leading, spacing: 0) {
                        NavigationLink(destination: NotificationSettingsView()) {
                            SettingsRow(icon: "bell.circle", title: "Notification Settings")
                        }
                    }
                }

                // Privacy & Safety Section
                SectionHeader(title: "Privacy & Safety")
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink(destination: PrivacySettingsView()) {
                        SettingsRow(icon: "lock.circle", title: "Privacy Settings")
                    }
                    Divider().padding(.leading, 48)

                    NavigationLink(destination: BlockedUsersView()) {
                        SettingsRow(icon: "person.crop.circle.badge.xmark", title: "Blocked Users")
                    }
                }

                // Legal Section
                SectionHeader(title: "Legal")
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink(destination: TermsOfServiceView()) {
                        SettingsRow(icon: "doc.text", title: "Terms of Service")
                    }
                    Divider().padding(.leading, 48)

                    NavigationLink(destination: PrivacyPolicyView()) {
                        SettingsRow(icon: "hand.raised.circle", title: "Privacy Policy")
                    }
                    Divider().padding(.leading, 48)

                    NavigationLink(destination: CommunityGuidelinesView()) {
                        SettingsRow(icon: "person.2", title: "Community Guidelines")
                    }
                    Divider().padding(.leading, 48)

                    NavigationLink(destination: ContentModerationPolicyView()) {
                        SettingsRow(icon: "shield.checkered", title: "Content Moderation Policy")
                    }
                }

                // Support Section
                SectionHeader(title: "Support")
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink(destination: ContactSupportView()) {
                        SettingsRow(icon: "envelope", title: "Contact Support")
                    }
                }

                // About Section
                SectionHeader(title: "About")
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink(destination: AboutView()) {
                        SettingsRow(icon: "info.circle", title: "About DoCo")
                    }
                }

                // Sign In / Sign Out
                if authManager.isAuthenticated {
                    Button(action: {
                        Task { @MainActor in
                            await authManager.signOut()
                            isPresented = false
                        }
                    }) {
                        Text("Sign Out")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.accentRed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, MinimalDesign.Spacing.md)
                            .background(Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(MinimalDesign.Colors.accentRed, lineWidth: 1)
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.top, MinimalDesign.Spacing.lg)
                } else {
                    Button(action: {
                        isPresented = false
                        // 少し遅延させて設定画面が閉じた後に認証画面を表示
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showingAuth = true
                        }
                    }) {
                        Text("Sign In")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, MinimalDesign.Spacing.md)
                            .background(MinimalDesign.Colors.accentRed)
                            .cornerRadius(8)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.top, MinimalDesign.Spacing.lg)
                }
            }
            .padding(.horizontal, MinimalDesign.Spacing.md)
            .padding(.top, MinimalDesign.Spacing.md)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        // システム標準の戻るボタンはiOS 26だと大きいため、
        // プロフィール右上のピルと同サイズ感の小さな＜に置き換える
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
    }
}

// MARK: - Section Header
struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(MinimalDesign.Colors.textSecondary)
            .textCase(.uppercase)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MinimalDesign.Spacing.md)
            .padding(.top, MinimalDesign.Spacing.md)
    }
}

// MARK: - Settings Row
struct SettingsRow: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: MinimalDesign.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(MinimalDesign.Colors.text)
                .frame(width: 24)

            Text(title)
                .font(.system(size: 16))
                .foregroundColor(MinimalDesign.Colors.text)

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 14))
                .foregroundColor(MinimalDesign.Colors.textTertiary)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, MinimalDesign.Spacing.md)
        .background(MinimalDesign.Colors.background)
    }
}
