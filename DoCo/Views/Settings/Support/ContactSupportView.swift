//======================================================================
// MARK: - ContactSupportView.swift
// Purpose: Contact support interface
// Path: DoCo/Views/Settings/Support/ContactSupportView.swift
//======================================================================
import SwiftUI

struct ContactSupportView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "envelope.fill")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Contact Support")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("docoappdirect@gmail.com")
                .font(.system(size: 17))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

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
