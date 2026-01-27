//======================================================================
// MARK: - PrivacySettingsView.swift
// Purpose: Privacy settings screen (Location managed by iOS)
// Path: DoCo/Views/Main/PrivacySettingsView.swift
//======================================================================

import SwiftUI
import CoreLocation

struct PrivacySettingsView: View {
    @State private var locationAuthStatus: CLAuthorizationStatus = CLLocationManager().authorizationStatus

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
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
            locationAuthStatus = CLLocationManager.authorizationStatus()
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
}

#Preview {
    NavigationStack {
        PrivacySettingsView()
    }
}
