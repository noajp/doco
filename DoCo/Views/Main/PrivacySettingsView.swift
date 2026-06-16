//======================================================================
// MARK: - PrivacySettingsView.swift
// Purpose: Privacy settings screen (Location managed by iOS)
// Path: DoCo/Views/Main/PrivacySettingsView.swift
//======================================================================

import SwiftUI
import CoreLocation
import Supabase

struct PrivacySettingsView: View {
    @State private var locationAuthStatus: CLAuthorizationStatus = CLLocationManager().authorizationStatus
    @State private var isPrivateAccount = false
    @State private var isLoadingPrivacy = true
    @EnvironmentObject var authManager: AuthManager

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    // Account Privacy Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Account")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.secondary)

                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: $isPrivateAccount) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Private Account")
                                        .font(.system(size: 16))
                                        .foregroundColor(MinimalDesign.Colors.primary)
                                    Text("Only your followers can see your posts")
                                        .font(.system(size: 13))
                                        .foregroundColor(MinimalDesign.Colors.secondary)
                                }
                            }
                            .tint(MinimalDesign.Colors.accent)
                            .disabled(isLoadingPrivacy)
                            .onChange(of: isPrivateAccount) { _, newValue in
                                Task { await updatePrivacy(newValue) }
                            }
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(12)
                    }

                    // Location Privacy Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text(LocalizedStrings.locationSectionTitle)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.secondary)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(LocalizedStrings.locationManagedBySystem)
                                .font(.system(size: 16))
                                .foregroundColor(MinimalDesign.Colors.primary)

                            Text(LocalizedStrings.locationSettingsInstruction)
                                .font(.system(size: 13))
                                .foregroundColor(MinimalDesign.Colors.secondary)

                            // Current status indicator
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(isLocationAuthorized ? Color.green : Color.gray)
                                    .frame(width: 8, height: 8)

                                Text(isLocationAuthorized ? localizedStatusEnabled : localizedStatusDisabled)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(isLocationAuthorized ? .green : .gray)
                            }
                            .padding(.top, 4)

                            Button(action: {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }) {
                                Text(LocalizedStrings.openSettings)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(MinimalDesign.Colors.accentRed)
                                    .cornerRadius(8)
                            }
                            .padding(.top, 4)
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            locationAuthStatus = CLLocationManager().authorizationStatus
            Task { await loadPrivacy() }
        }
    }

    private var isLocationAuthorized: Bool {
        locationAuthStatus == .authorizedWhenInUse || locationAuthStatus == .authorizedAlways
    }

    private var localizedStatusEnabled: String {
        Locale.current.language.languageCode?.identifier == "ja" ? "有効" : "Enabled"
    }

    private var localizedStatusDisabled: String {
        Locale.current.language.languageCode?.identifier == "ja" ? "無効" : "Disabled"
    }

    private func loadPrivacy() async {
        guard let userId = authManager.currentUser?.id else {
            isLoadingPrivacy = false
            return
        }
        do {
            let response = try await SupabaseManager.shared.client
                .from("profiles")
                .select("is_private")
                .eq("id", value: userId)
                .single()
                .execute()

            struct PrivacyResult: Decodable { let is_private: Bool? }
            let result = try JSONDecoder().decode(PrivacyResult.self, from: response.data)
            isPrivateAccount = result.is_private ?? false
        } catch {
            SecureLogger.shared.error("Failed to load privacy setting: \(error.localizedDescription)")
        }
        isLoadingPrivacy = false
    }

    private func updatePrivacy(_ isPrivate: Bool) async {
        guard let userId = authManager.currentUser?.id else { return }
        do {
            _ = try await SupabaseManager.shared.client
                .from("profiles")
                .update(["is_private": isPrivate])
                .eq("id", value: userId)
                .execute()
            SecureLogger.shared.info("Privacy updated: is_private=\(isPrivate)")
        } catch {
            SecureLogger.shared.error("Failed to update privacy: \(error.localizedDescription)")
            isPrivateAccount = !isPrivate
        }
    }
}

#Preview {
    NavigationStack {
        PrivacySettingsView()
    }
}
