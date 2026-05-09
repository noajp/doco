//======================================================================
// MARK: - TermsOfServiceView.swift
// Purpose: Display terms of service for DoCo app
// Path: DoCo/Views/Settings/Legal/TermsOfServiceView.swift
//======================================================================
import SwiftUI

struct TermsOfServiceView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                Text("Terms of Service")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(MinimalDesign.Colors.text)
                    .padding(.top, 16)

                Text("Last Updated: February 2026")
                    .font(.system(size: 13))
                    .foregroundColor(MinimalDesign.Colors.textSecondary)

                // 1. Acceptance
                sectionHeader("1. Acceptance of Terms")
                sectionBody("By downloading, installing, or using DoCo (\"the App\"), you agree to be bound by these Terms of Service. If you do not agree to these terms, do not use the App.")

                // 2. Eligibility
                sectionHeader("2. Eligibility")
                sectionBody("You must be at least 17 years old to use DoCo. By using the App, you represent and warrant that you meet this age requirement.")

                // 3. User Accounts
                sectionHeader("3. User Accounts")
                sectionBody("You are responsible for maintaining the confidentiality of your account credentials. You agree to provide accurate information and to update it as necessary. You are solely responsible for all activity that occurs under your account.")

                // 4. User-Generated Content
                sectionHeader("4. User-Generated Content")
                sectionBody("""
                You retain ownership of content you post on DoCo. However, by posting content, you grant DoCo a non-exclusive, worldwide, royalty-free license to use, display, and distribute your content within the App.

                You agree NOT to post content that:
                - Is illegal, harmful, threatening, abusive, or harassing
                - Contains hate speech or discrimination based on race, ethnicity, religion, gender, sexual orientation, disability, or national origin
                - Contains nudity, sexual content, or pornography
                - Promotes violence, self-harm, or dangerous activities
                - Infringes on intellectual property rights
                - Contains spam, scams, or misleading information
                - Violates any applicable law or regulation
                """)

                // 5. Content Moderation
                sectionHeader("5. Content Moderation")
                sectionBody("DoCo reserves the right to remove any content that violates these Terms or our Community Guidelines. Users can report objectionable content, and we will review reports within 24 hours. Users can also block other users to prevent unwanted interactions.")

                // 6. Prohibited Conduct
                sectionHeader("6. Prohibited Conduct")
                sectionBody("""
                You agree not to:
                - Impersonate any person or entity
                - Use the App for any illegal purpose
                - Attempt to gain unauthorized access to the App or its systems
                - Interfere with the proper functioning of the App
                - Collect or harvest user data without consent
                - Use automated systems to interact with the App
                """)

                // 7. Termination
                sectionHeader("7. Account Termination")
                sectionBody("We may suspend or terminate your account at any time for violations of these Terms. You may delete your account at any time through the App settings. Upon termination, your right to use the App ceases immediately.")

                // 8. Disclaimer
                sectionHeader("8. Disclaimer of Warranties")
                sectionBody("DoCo is provided \"as is\" without warranties of any kind. We do not guarantee that the App will be uninterrupted, secure, or error-free.")

                // 9. Limitation of Liability
                sectionHeader("9. Limitation of Liability")
                sectionBody("To the maximum extent permitted by law, DoCo shall not be liable for any indirect, incidental, special, consequential, or punitive damages arising from your use of the App.")

                // 10. Changes
                sectionHeader("10. Changes to Terms")
                sectionBody("We may update these Terms from time to time. Continued use of the App after changes constitutes acceptance of the new Terms. We will notify users of material changes through the App.")

                // 11. Contact
                sectionHeader("11. Contact")
                sectionBody("If you have questions about these Terms, please contact us through the App's support feature in Settings, or by email at docoappdirect@gmail.com.")

                Spacer()
                    .frame(height: 40)
            }
            .padding(.horizontal, 20)
        }
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Terms of Service")
        .navigationBarTitleDisplayMode(.inline)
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
        TermsOfServiceView()
    }
}
