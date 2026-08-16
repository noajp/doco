//======================================================================
// MARK: - CountryPickerSheet.swift
// Purpose: Home country picker used by the sign-up profile step
// Path: DoCo/Views/Auth/CountryPickerSheet.swift
//======================================================================

import SwiftUI

struct CountryPickerSheet: View {
    @Binding var selectedCountry: Country?
    @Binding var countrySearchQuery: String
    @Environment(\.dismiss) private var dismiss

    var filteredCountries: [Country] {
        CountryData.searchCountries(query: countrySearchQuery)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(MinimalDesign.Colors.textSecondary)

                    TextField("Search country", text: $countrySearchQuery)
                        .font(.system(size: 17))
                        .foregroundColor(MinimalDesign.Colors.text)
                        .autocorrectionDisabled()
                }
                .padding(12)
                .background(MinimalDesign.Colors.secondaryBackground)
                .cornerRadius(10)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                // Country list
                List(filteredCountries) { country in
                    Button(action: {
                        selectedCountry = country
                        dismiss()
                    }) {
                        HStack(spacing: 12) {
                            Text(country.emoji)
                                .font(.system(size: 32))

                            Text(country.name)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(MinimalDesign.Colors.text)

                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    .listRowBackground(MinimalDesign.Colors.background)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .background(MinimalDesign.Colors.background)
            .navigationTitle("Select Country")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
        }
    }
}
