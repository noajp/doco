//======================================================================
// MARK: - ContentModerationPolicyView.swift
// Purpose: Content moderation policy for provider liability compliance
// Path: DoCo/Views/Settings/Legal/ContentModerationPolicyView.swift
//======================================================================
import SwiftUI

struct ContentModerationPolicyView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "shield.checkered")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Content Moderation Policy")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("Coming Soon")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Moderation Policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        ContentModerationPolicyView()
    }
}
