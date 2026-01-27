//======================================================================
// MARK: - TermsOfServiceView.swift
// Purpose: Display terms of service for DoCo app
// Path: DoCo/Views/Settings/Legal/TermsOfServiceView.swift
//======================================================================
import SwiftUI

struct TermsOfServiceView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "doc.text")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Terms of Service")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("Coming Soon")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Terms of Service")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        TermsOfServiceView()
    }
}
