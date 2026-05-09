//======================================================================
// MARK: - EULAAcceptanceView.swift
// Purpose: EULA gate screen shown after authentication before main app
// Path: DoCo/Views/Settings/Legal/EULAAcceptanceView.swift
//======================================================================

import SwiftUI

//###########################################################################
// MARK: - EULA Acceptance View
// Function: EULAAcceptanceView
// Overview: Gate screen requiring terms acceptance before using the app
// Processing: Display EULA summary → Require acceptance → Allow app access
//###########################################################################

struct EULAAcceptanceView: View {
    @EnvironmentObject var termsService: TermsService
    @State private var isAccepting = false
    @State private var ageConfirmed = false

    var body: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    Spacer()
                        .frame(height: 40)

                    // App logo
                    Text("DoCo")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .tracking(2)

                    Text("End User License Agreement")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)

                    // EULA summary
                    VStack(alignment: .leading, spacing: 16) {
                        eulaPoint(
                            icon: "checkmark.shield",
                            title: "Safe Community",
                            description: "DoCo is committed to maintaining a safe environment. Objectionable content and abusive behavior are not tolerated."
                        )

                        eulaPoint(
                            icon: "flag",
                            title: "Report & Block",
                            description: "You can report inappropriate content and block users. Reports are reviewed within 24 hours."
                        )

                        eulaPoint(
                            icon: "person.2",
                            title: "Community Guidelines",
                            description: "All users must follow our Community Guidelines. Violations may result in account suspension or termination."
                        )

                        eulaPoint(
                            icon: "doc.text",
                            title: "Content Responsibility",
                            description: "You are responsible for the content you post. Do not share content that is illegal, harmful, or violates others' rights."
                        )

                        eulaPoint(
                            icon: "hand.raised",
                            title: "Zero Tolerance",
                            description: "We have a zero-tolerance policy for hate speech, harassment, nudity, violence, and self-harm content."
                        )
                    }
                    .padding(20)
                    .background(MinimalDesign.Colors.secondaryBackground)
                    .cornerRadius(16)

                    // Links
                    VStack(spacing: 12) {
                        NavigationLink(destination: TermsOfServiceView()) {
                            HStack {
                                Text("Terms of Service")
                                    .font(.system(size: 15))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                            }
                        }

                        NavigationLink(destination: CommunityGuidelinesView()) {
                            HStack {
                                Text("Community Guidelines")
                                    .font(.system(size: 15))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                            }
                        }

                        NavigationLink(destination: ContentModerationPolicyView()) {
                            HStack {
                                Text("Content Moderation Policy")
                                    .font(.system(size: 15))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .foregroundColor(MinimalDesign.Colors.accent)
                            }
                        }
                    }

                    // Age confirmation (Apple Guideline 5.1.4)
                    Button(action: { ageConfirmed.toggle() }) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: ageConfirmed ? "checkmark.square.fill" : "square")
                                .font(.system(size: 22))
                                .foregroundColor(ageConfirmed ? MinimalDesign.Colors.accent : .white.opacity(0.5))

                            Text("I confirm that I am at least 17 years old.")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.85))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .background(MinimalDesign.Colors.secondaryBackground)
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Confirm I am at least 17 years old")
                    .accessibilityValue(ageConfirmed ? "Checked" : "Not checked")
                    .accessibilityAddTraits(.isButton)

                    // Agreement text
                    Text("By tapping \"Agree & Continue\", you agree to our Terms of Service, Community Guidelines, and Content Moderation Policy.")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    // Accept button
                    Button(action: acceptTerms) {
                        HStack {
                            if isAccepting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("Agree & Continue")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(ageConfirmed ? MinimalDesign.Colors.accent : MinimalDesign.Colors.accent.opacity(0.4))
                        .cornerRadius(12)
                    }
                    .disabled(isAccepting || !ageConfirmed)

                    Spacer()
                        .frame(height: 20)
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - EULA Point Row
    private func eulaPoint(icon: String, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(MinimalDesign.Colors.accent)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)

                Text(description)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Actions
    private func acceptTerms() {
        isAccepting = true
        Task {
            let success = await termsService.acceptTerms()
            isAccepting = false
            if !success {
                // Retry silently — the button remains available
            }
        }
    }
}
