//======================================================================
// MARK: - AppSettings.swift
// Purpose: Centralized user settings (posting preferences)
// Path: DoCo/Managers/AppSettings.swift
//======================================================================

import Foundation
import Combine
import CoreLocation

@MainActor
class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var defaultAnonymousPosting: Bool {
        didSet { UserDefaults.standard.set(defaultAnonymousPosting, forKey: Keys.anonymousPosting) }
    }

    private struct Keys {
        static let anonymousPosting = "app_settings_default_anonymous_posting"
    }

    // Location display is controlled by iOS system permissions
    var isLocationAuthorized: Bool {
        let status = CLLocationManager().authorizationStatus
        return status == .authorizedWhenInUse || status == .authorizedAlways
    }

    private init() {
        // Defaults: anonymous off
        let anon = UserDefaults.standard.object(forKey: Keys.anonymousPosting) as? Bool ?? false
        self.defaultAnonymousPosting = anon
    }
}
