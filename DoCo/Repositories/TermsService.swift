//======================================================================
// MARK: - TermsService.swift
// Purpose: Handle EULA/Terms of Service acceptance tracking
// Path: DoCo/Repositories/TermsService.swift
//======================================================================

import Foundation
import Combine
import Supabase

//###########################################################################
// MARK: - TermsService Class
// Function: TermsService
// Overview: Tracks user acceptance of Terms of Service / EULA
// Processing: Check acceptance → Record acceptance → Gate app access
//###########################################################################

@MainActor
class TermsService: ObservableObject {
    static let shared = TermsService()
    static let currentVersion = "1.0"

    // MARK: - Published Properties
    @Published var hasAcceptedCurrentTerms = false
    @Published var isChecking = true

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
    // MARK: - Check Terms Acceptance
    // Function: checkTermsAcceptance
    // Overview: Check if user has accepted the current terms version
    // Processing: Query terms_acceptance → Update published flag
    //###########################################################################

    func checkTermsAcceptance() async {
        isChecking = true
        defer { isChecking = false }

        #if DEBUG
        // Dev auth（DOCO_DEV_AUTH=1）はSupabaseセッションを持たないため
        // DB照会が必ず失敗しEULAから先へ進めない。UI検証用に承諾済み扱いにする。
        if ProcessInfo.processInfo.environment["DOCO_DEV_AUTH"] == "1" {
            hasAcceptedCurrentTerms = true
            logger.info("Dev auth: terms acceptance bypassed for UI verification")
            return
        }
        #endif

        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            let result = try await supabase
                .from("terms_acceptance")
                .select("id", head: false, count: .exact)
                .eq("user_id", value: userId)
                .eq("version", value: TermsService.currentVersion)
                .execute()

            hasAcceptedCurrentTerms = (result.count ?? 0) > 0

            logger.info("Terms acceptance check: version=\(TermsService.currentVersion), accepted=\(hasAcceptedCurrentTerms)")

        } catch {
            logger.error("Failed to check terms acceptance: \(error.localizedDescription)")
            // On error, don't block the user — default to not accepted
            hasAcceptedCurrentTerms = false
        }
    }

    //###########################################################################
    // MARK: - Accept Terms
    // Function: acceptTerms
    // Overview: Record user's acceptance of the current terms version
    // Processing: Insert record → Update published flag
    //###########################################################################

    func acceptTerms() async -> Bool {
        do {
            let session = try await supabase.auth.session
            let userId = session.user.id.uuidString

            let data: [String: AnyJSON] = [
                "user_id": .string(userId),
                "version": .string(TermsService.currentVersion)
            ]

            try await supabase
                .from("terms_acceptance")
                .insert(data)
                .execute()

            hasAcceptedCurrentTerms = true

            logger.info("Terms accepted: version=\(TermsService.currentVersion)")
            return true

        } catch {
            logger.error("Failed to accept terms: \(error.localizedDescription)")
            return false
        }
    }

    //###########################################################################
    // MARK: - Reset
    // Function: reset
    // Overview: Reset state on sign out
    //###########################################################################

    func reset() {
        hasAcceptedCurrentTerms = false
        isChecking = true
    }
}
