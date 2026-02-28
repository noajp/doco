//======================================================================
// MARK: - ReportService.swift
// Purpose: Handle content and user reporting for App Store compliance
// Path: DoCo/Repositories/ReportService.swift
//======================================================================

import Foundation
import Combine
import Supabase

//###########################################################################
// MARK: - Report Reason Enum
//###########################################################################

enum ReportReason: String, CaseIterable, Identifiable {
    case spam = "spam"
    case harassment = "harassment"
    case hateSpech = "hate_speech"
    case nudity = "nudity"
    case violence = "violence"
    case selfHarm = "self_harm"
    case falseInformation = "false_information"
    case other = "other"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .spam: return "Spam"
        case .harassment: return "Harassment or Bullying"
        case .hateSpech: return "Hate Speech"
        case .nudity: return "Nudity or Sexual Content"
        case .violence: return "Violence or Threats"
        case .selfHarm: return "Self-Harm"
        case .falseInformation: return "False Information"
        case .other: return "Other"
        }
    }
}

//###########################################################################
// MARK: - ReportService Class
// Function: ReportService
// Overview: Manages content and user report submissions
// Processing: Submit reports → Check duplicates → Store in Supabase
//###########################################################################

@MainActor
class ReportService: ObservableObject {
    static let shared = ReportService()

    // MARK: - Dependencies
    private let supabase: SupabaseClient
    private let logger = SecureLogger.shared

    // MARK: - Initialization
    private convenience init() {
        self.init(supabaseClient: supabaseSync)
    }

    init(supabaseClient: SupabaseClient) {
        self.supabase = supabaseClient
    }

    //###########################################################################
    // MARK: - Submit Report
    // Function: submitReport
    // Overview: Submit a report for a post, comment, or user
    // Processing: Get current user → Insert report → Return success/failure
    //###########################################################################

    func submitReport(
        targetType: String,
        targetId: String,
        reason: ReportReason,
        description: String?
    ) async -> Bool {
        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            var reportData: [String: AnyJSON] = [
                "reporter_id": .string(userId),
                "target_type": .string(targetType),
                "target_id": .string(targetId),
                "reason": .string(reason.rawValue)
            ]

            if let description = description, !description.isEmpty {
                reportData["description"] = .string(description)
            }

            try await supabase
                .from("reports")
                .insert(reportData)
                .execute()

            logger.info("Report submitted: type=\(targetType), id=\(targetId), reason=\(reason.rawValue)")
            return true

        } catch {
            logger.error("Failed to submit report: \(error.localizedDescription)")
            return false
        }
    }

    //###########################################################################
    // MARK: - Check Duplicate Report
    // Function: hasReported
    // Overview: Check if current user has already reported this target
    // Processing: Query reports table → Return true if exists
    //###########################################################################

    func hasReported(targetType: String, targetId: String) async -> Bool {
        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            let result = try await supabase
                .from("reports")
                .select("id", head: false, count: .exact)
                .eq("reporter_id", value: userId)
                .eq("target_type", value: targetType)
                .eq("target_id", value: targetId)
                .execute()

            return (result.count ?? 0) > 0

        } catch {
            logger.error("Failed to check report status: \(error.localizedDescription)")
            return false
        }
    }
}
