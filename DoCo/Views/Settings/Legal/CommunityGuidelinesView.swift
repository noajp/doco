//======================================================================
// MARK: - CommunityGuidelinesView.swift
// Purpose: Display community guidelines for DoCo app
// Path: DoCo/Views/Settings/Legal/CommunityGuidelinesView.swift
//======================================================================
import SwiftUI

struct CommunityGuidelinesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                Text("Community Guidelines")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(MinimalDesign.Colors.text)
                    .padding(.top, 16)

                Text("Last Updated: February 2026")
                    .font(.system(size: 13))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)

                sectionBody("DoCo is a map-based social platform that connects people through shared locations and experiences. These guidelines help ensure a safe and welcoming community for everyone.")

                // Be Respectful
                guidelineSection(
                    icon: "heart.fill",
                    title: "Be Respectful",
                    items: [
                        "Treat others with kindness and respect",
                        "Embrace diversity and different perspectives",
                        "Engage in constructive conversations",
                        "Respect others' privacy and personal boundaries"
                    ]
                )

                // No Harassment
                guidelineSection(
                    icon: "hand.raised.fill",
                    title: "No Harassment or Bullying",
                    items: [
                        "Do not target, intimidate, or threaten others",
                        "No stalking or unwanted repeated contact",
                        "Do not share others' personal information without consent",
                        "Report abusive behavior immediately"
                    ]
                )

                // No Hate Speech
                guidelineSection(
                    icon: "xmark.shield.fill",
                    title: "No Hate Speech",
                    items: [
                        "No content promoting hatred based on race, ethnicity, religion, gender, sexual orientation, disability, or national origin",
                        "No symbols or imagery associated with hate groups",
                        "No dehumanizing language or stereotypes"
                    ]
                )

                // No Inappropriate Content
                guidelineSection(
                    icon: "eye.slash.fill",
                    title: "No Inappropriate Content",
                    items: [
                        "No nudity or sexually explicit content",
                        "No graphic violence or gore",
                        "No content promoting self-harm or suicide",
                        "No content depicting or promoting illegal activities"
                    ]
                )

                // Authentic Content
                guidelineSection(
                    icon: "checkmark.seal.fill",
                    title: "Be Authentic",
                    items: [
                        "Do not impersonate others or create misleading profiles",
                        "Share genuine experiences and authentic content",
                        "Do not spread misinformation or fake news",
                        "Do not use the platform for spam or commercial solicitation"
                    ]
                )

                // Respect Location Privacy
                guidelineSection(
                    icon: "location.fill",
                    title: "Respect Location Privacy",
                    items: [
                        "Do not share exact locations of private residences without permission",
                        "Be mindful when posting about sensitive locations",
                        "Do not use location features to track or monitor others"
                    ]
                )

                // Reporting
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("Reporting Violations")
                    sectionBody("If you see content that violates these guidelines, please report it using the report button on any post, comment, or user profile. Our team reviews all reports within 24 hours. You can also block users to prevent them from interacting with you.")
                }

                // Enforcement
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("Enforcement")
                    sectionBody("""
                    Violations of these guidelines may result in:
                    - Content removal
                    - Temporary account suspension
                    - Permanent account ban

                    The severity of enforcement depends on the nature and frequency of violations.
                    """)
                }

                Spacer()
                    .frame(height: 40)
            }
            .padding(.horizontal, 20)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Community Guidelines")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Guideline Section
    private func guidelineSection(icon: String, title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(MinimalDesign.Colors.accent)

                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(MinimalDesign.Colors.text)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .foregroundColor(MinimalDesign.Colors.textSecondary)
                        Text(item)
                            .font(.system(size: 14))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .background(MinimalDesign.Colors.secondaryBackground)
        .cornerRadius(12)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(MinimalDesign.Colors.text)
    }

    private func sectionBody(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(MinimalDesign.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    NavigationStack {
        CommunityGuidelinesView()
    }
}
