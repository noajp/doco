//======================================================================
// MARK: - ContentModerationPolicyView.swift
// Purpose: Content moderation policy for provider liability compliance
// Path: DoCo/Views/Settings/Legal/ContentModerationPolicyView.swift
//======================================================================
import SwiftUI

struct ContentModerationPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                Text("Content Moderation Policy")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(MinimalDesign.Colors.text)
                    .padding(.top, 16)

                Text("Last Updated: February 2026")
                    .font(.system(size: 13))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)

                sectionBody("DoCo is committed to maintaining a safe platform for all users. This policy outlines how we moderate content and handle violations.")

                // Reporting
                sectionHeader("Reporting Content")
                sectionBody("""
                Users can report objectionable content through several methods:

                • Post Reporting: Tap the menu icon (•••) on any post and select "Report Post"
                • Comment Reporting: Long-press any comment and select "Report Comment"
                • User Reporting: Visit a user's profile, tap the menu icon, and select "Report User"

                All reports are confidential. The reported user will not know who submitted the report.
                """)

                // Blocking
                sectionHeader("Blocking Users")
                sectionBody("""
                You can block any user to prevent them from:
                • Seeing your posts on the map
                • Commenting on your content
                • Viewing your profile
                • Following you

                To block a user, visit their profile and select "Block User" from the menu. You can manage blocked users in Settings > Privacy & Safety > Blocked Users.
                """)

                // Review Process
                sectionHeader("Review Process")
                sectionBody("""
                Our moderation process follows these steps:

                1. Report Received: A report is submitted by a user
                2. Initial Review: Our team reviews the report within 24 hours
                3. Action Taken: Based on the review, appropriate action is taken
                4. Notification: The reporting user is informed of the outcome
                """)

                // Categories
                sectionHeader("Content Categories")

                moderationCategory(
                    title: "Immediate Removal",
                    color: .red,
                    items: [
                        "Child sexual abuse material (CSAM)",
                        "Terrorism or violent extremism",
                        "Direct threats of violence",
                        "Non-consensual intimate images"
                    ]
                )

                moderationCategory(
                    title: "Reviewed Within 24 Hours",
                    color: .orange,
                    items: [
                        "Hate speech and discrimination",
                        "Harassment and bullying",
                        "Nudity and sexual content",
                        "Self-harm and suicide content",
                        "Graphic violence",
                        "Spam and scams"
                    ]
                )

                moderationCategory(
                    title: "Reviewed as Reported",
                    color: .yellow,
                    items: [
                        "Misinformation",
                        "Impersonation",
                        "Intellectual property violations",
                        "Other policy violations"
                    ]
                )

                // Enforcement Actions
                sectionHeader("Enforcement Actions")
                sectionBody("""
                Depending on the severity and frequency of violations, we may take the following actions:

                • Warning: First-time minor violations receive a warning
                • Content Removal: Violating content is removed from the platform
                • Temporary Suspension: Account is temporarily disabled (1-30 days)
                • Permanent Ban: Account is permanently terminated for severe or repeated violations

                Users may appeal enforcement actions by contacting our support team.
                """)

                // Appeals
                sectionHeader("Appeals")
                sectionBody("If you believe your content was removed in error, or if your account was suspended unfairly, you can appeal through our Contact Support feature in Settings. We will review appeals within 48 hours.")

                Spacer()
                    .frame(height: 40)
            }
            .padding(.horizontal, 20)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Moderation Policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Moderation Category
    private func moderationCategory(title: String, color: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(MinimalDesign.Colors.text)
            }

            VStack(alignment: .leading, spacing: 4) {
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
            .padding(.leading, 18)
        }
        .padding(14)
        .background(MinimalDesign.Colors.secondaryBackground)
        .cornerRadius(10)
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
        ContentModerationPolicyView()
    }
}
