//======================================================================
// MARK: - ContactSupportView.swift
// Purpose: Contact support interface
// Path: DoCo/Views/Settings/Support/ContactSupportView.swift
//======================================================================
import SwiftUI

struct ContactSupportView: View {
    private let supportEmail = "docoappdirect@gmail.com"

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "envelope.fill")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Contact Support")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("We typically respond within 24 hours.")
                .font(.system(size: 14))
                .foregroundColor(MinimalDesign.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let mailURL = URL(string: "mailto:\(supportEmail)?subject=DoCo%20Support") {
                Link(destination: mailURL) {
                    HStack(spacing: 8) {
                        Image(systemName: "envelope")
                        Text(supportEmail)
                            .font(.system(size: 17, weight: .medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(MinimalDesign.Colors.accent)
                    .cornerRadius(12)
                }
                .accessibilityLabel("Send email to \(supportEmail)")
            }

            Button {
                UIPasteboard.general.string = supportEmail
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc")
                    Text("Copy Email Address")
                }
                .font(.system(size: 14))
                .foregroundColor(MinimalDesign.Colors.textSecondary)
            }
            .accessibilityLabel("Copy email address to clipboard")

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Contact Support")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        ContactSupportView()
    }
}
