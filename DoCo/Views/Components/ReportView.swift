//======================================================================
// MARK: - ReportView.swift
// Purpose: Generic report sheet for posts, comments, and users
// Path: DoCo/Views/Components/ReportView.swift
//======================================================================

import SwiftUI

//###########################################################################
// MARK: - Report View
// Function: ReportView
// Overview: Presents a report form as a sheet with reason selection and description
// Processing: Select reason → Optional description → Submit → Feedback → Dismiss
//###########################################################################

struct ReportView: View {
    let targetType: String // "post", "comment", or "user"
    let targetId: String

    @EnvironmentObject var reportService: ReportService
    @Environment(\.dismiss) private var dismiss

    @State private var selectedReason: ReportReason?
    @State private var additionalDescription = ""
    @State private var isSubmitting = false
    @State private var showSuccess = false
    @State private var showAlreadyReported = false
    @State private var showError = false

    private var targetLabel: String {
        switch targetType {
        case "post": return "Post"
        case "comment": return "Comment"
        case "user": return "User"
        default: return "Content"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MinimalDesign.Colors.background
                    .ignoresSafeArea()

                if showSuccess {
                    successView
                } else {
                    reportFormView
                }
            }
            .navigationTitle("Report \(targetLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                }
            }
        }
    }

    // MARK: - Report Form
    private var reportFormView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Why are you reporting this \(targetLabel.lowercased())?")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.top, 8)

                // Reason selection
                VStack(spacing: 0) {
                    ForEach(ReportReason.allCases) { reason in
                        Button(action: {
                            selectedReason = reason
                        }) {
                            HStack {
                                Text(reason.displayName)
                                    .font(.system(size: 15))
                                    .foregroundColor(.white)

                                Spacer()

                                if selectedReason == reason {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(MinimalDesign.Colors.accent)
                                } else {
                                    Image(systemName: "circle")
                                        .foregroundColor(.white.opacity(0.3))
                                }
                            }
                            .padding(.vertical, 14)
                            .padding(.horizontal, 16)
                        }

                        if reason != ReportReason.allCases.last {
                            Divider()
                                .background(Color.white.opacity(0.1))
                        }
                    }
                }
                .background(MinimalDesign.Colors.secondaryBackground)
                .cornerRadius(12)

                // Additional description
                VStack(alignment: .leading, spacing: 8) {
                    Text("Additional details (optional)")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.7))

                    TextEditor(text: $additionalDescription)
                        .frame(height: 100)
                        .padding(8)
                        .background(MinimalDesign.Colors.secondaryBackground)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .scrollContentBackground(.hidden)
                }

                // Submit button
                Button(action: submitReport) {
                    HStack {
                        if isSubmitting {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("Submit Report")
                                .font(.system(size: 16, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(selectedReason != nil ? Color.red : Color.gray)
                    .cornerRadius(10)
                }
                .disabled(selectedReason == nil || isSubmitting)
            }
            .padding(16)
        }
        .alert("Already Reported", isPresented: $showAlreadyReported) {
            Button("OK") { dismiss() }
        } message: {
            Text("You have already reported this \(targetLabel.lowercased()).")
        }
        .alert("Error", isPresented: $showError) {
            Button("OK") { }
        } message: {
            Text("Failed to submit report. Please try again.")
        }
    }

    // MARK: - Success View
    private var successView: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundColor(.green)

            Text("Report Submitted")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)

            Text("Thank you for helping keep our community safe. We will review your report within 24 hours.")
                .font(.system(size: 15))
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                dismiss()
            }
        }
    }

    // MARK: - Actions
    private func submitReport() {
        guard let reason = selectedReason else { return }
        isSubmitting = true

        Task {
            // Check for duplicate
            let alreadyReported = await reportService.hasReported(
                targetType: targetType,
                targetId: targetId
            )

            if alreadyReported {
                isSubmitting = false
                showAlreadyReported = true
                return
            }

            let success = await reportService.submitReport(
                targetType: targetType,
                targetId: targetId,
                reason: reason,
                description: additionalDescription.isEmpty ? nil : additionalDescription
            )

            isSubmitting = false

            if success {
                showSuccess = true
            } else {
                showError = true
            }
        }
    }
}
