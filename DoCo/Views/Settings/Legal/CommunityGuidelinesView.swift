//======================================================================
// MARK: - CommunityGuidelinesView.swift
// Purpose: Display community guidelines for DoCo app
// Path: DoCo/Views/Settings/Legal/CommunityGuidelinesView.swift
//======================================================================
import SwiftUI

struct CommunityGuidelinesView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "person.3")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Community Guidelines")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("Coming Soon")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Community Guidelines")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        CommunityGuidelinesView()
    }
}
