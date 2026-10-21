//======================================================================
// MARK: - Analytics.swift
// Purpose: Record a handful of product events in DoCo's own database so we
//          can tell whether a feature worked (no third-party SDK)
// Path: DoCo/Services/Analytics/Analytics.swift
//======================================================================

import Foundation
import Supabase

//###########################################################################
// MARK: - App Event
// Function: AppEvent
// Overview: The events we record. Must match the CHECK on app_events.name
//           (migration 012). Never attach location, text or other content.
//###########################################################################

enum AppEvent: String {
    case appOpen = "app_open"
    case postCreated = "post_created"
    case myMapOpened = "my_map_opened"
    case shareCardOpened = "share_card_opened"
    case shareTapped = "share_tapped"
    case groupCreated = "group_created"
    case groupJoined = "group_joined"
    case inviteLinkOpened = "invite_link_opened"
}

//###########################################################################
// MARK: - Analytics
// Function: Analytics.log
// Overview: Fire-and-forget insert into app_events for the signed-in user.
//           Failures are swallowed — measurement must never break the app.
// Processing: signed in? → insert with returning: minimal (clients have
//             INSERT only, no SELECT)
//###########################################################################

enum Analytics {
    private struct Row: Encodable {
        let name: String
        let props: [String: String]
    }

    @MainActor
    static func log(_ event: AppEvent, _ props: [String: String] = [:]) {
        guard AuthManager.shared.isAuthenticated else { return }
        let row = Row(name: event.rawValue, props: props)
        Task {
            do {
                try await SupabaseManager.shared.client
                    .from("app_events")
                    .insert(row, returning: .minimal)
                    .execute()
            } catch {
                SecureLogger.shared.debug("Analytics: \(event.rawValue) not recorded: \(error.localizedDescription)")
            }
        }
    }
}
