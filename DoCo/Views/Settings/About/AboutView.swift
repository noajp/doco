//======================================================================
// MARK: - AboutView.swift
// Purpose: About DoCo app information
// Path: DoCo/Views/Settings/About/AboutView.swift
//======================================================================
import SwiftUI

struct AboutView: View {
    private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    private let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                // App Icon and Name
                VStack(spacing: 16) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 60))
                        .foregroundColor(MinimalDesign.Colors.accent)

                    Text("DoCo")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundColor(MinimalDesign.Colors.text)

                    Text("Version \(appVersion) (\(buildNumber))")
                        .font(.system(size: 14))
                        .foregroundColor(MinimalDesign.Colors.textSecondary)
                }
                .padding(.top, 40)

                // App Description
                VStack(alignment: .leading, spacing: 16) {
                    Text("About DoCo")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(MinimalDesign.Colors.text)

                    Text("DoCo is a location-based social app that lets you share moments on a 3D map. Post photos with your location and discover what's happening around the world.")
                        .font(.system(size: 15))
                        .foregroundColor(MinimalDesign.Colors.textSecondary)
                        .lineSpacing(4)

                    Text("All posts automatically disappear after 24 hours, making every moment unique and ephemeral.")
                        .font(.system(size: 15))
                        .foregroundColor(MinimalDesign.Colors.textSecondary)
                        .lineSpacing(4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)

                // Features
                VStack(alignment: .leading, spacing: 16) {
                    Text("Features")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(MinimalDesign.Colors.text)

                    FeatureRow(icon: "map", title: "3D Map", description: "Explore posts on an interactive 3D globe")
                    FeatureRow(icon: "camera", title: "Photo Posts", description: "Share photos from your current location")
                    FeatureRow(icon: "clock", title: "24-Hour Posts", description: "Posts disappear after 24 hours")
                    FeatureRow(icon: "location", title: "Location-Based", description: "Discover posts near you or anywhere in the world")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)

                Spacer(minLength: 40)

                // Copyright
                Text("© 2026 DoCo. All rights reserved.")
                    .font(.system(size: 13))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)
                    .padding(.bottom, 32)
            }
            .padding(.horizontal, 20)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Feature Row
struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(MinimalDesign.Colors.accent)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(MinimalDesign.Colors.text)

                Text(description)
                    .font(.system(size: 14))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)
            }
        }
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
