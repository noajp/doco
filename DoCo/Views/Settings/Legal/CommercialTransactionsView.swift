//======================================================================
// MARK: - CommercialTransactionsView.swift
// Purpose: Display commercial transactions act compliance information
// Path: DoCo/Views/Settings/Legal/CommercialTransactionsView.swift
//======================================================================
import SwiftUI

struct CommercialTransactionsView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "building.2")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Commercial Transactions Act")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("This app does not involve commercial transactions.")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Commercial Transactions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct InfoSection: View {
    let title: String
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text(content)
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)
                .lineSpacing(4)
        }
        .padding()
        .background(MinimalDesign.Colors.secondaryBackground)
        .cornerRadius(8)
    }
}

#Preview {
    NavigationStack {
        CommercialTransactionsView()
    }
}
