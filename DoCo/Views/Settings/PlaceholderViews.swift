//======================================================================
// MARK: - PlaceholderViews.swift
// Purpose: Placeholder views for settings sections
// Path: DoCo/Views/Settings/PlaceholderViews.swift
//======================================================================
import SwiftUI

// MARK: - Help Center
struct HelpCenterView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "questionmark.circle")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Help Center")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("Visit our Contact Support page for assistance.")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Help Center")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Report Problem
struct ReportProblemView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "exclamationmark.bubble")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Report a Problem")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("docoappdirect@gmail.com")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Report a Problem")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Open Source Licenses
struct LicensesView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "doc.plaintext")
                .font(.system(size: 60))
                .foregroundColor(MinimalDesign.Colors.accent)

            Text("Open Source Licenses")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MinimalDesign.Colors.text)

            Text("Supabase Swift (MIT License)")
                .font(.system(size: 15))
                .foregroundColor(MinimalDesign.Colors.textSecondary)

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(MinimalDesign.Colors.background)
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        HelpCenterView()
    }
}
