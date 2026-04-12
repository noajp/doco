import Foundation
import Supabase

// MARK: - Configuration Error
enum SupabaseConfigurationError: LocalizedError {
    case invalidURL(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid Supabase URL: \(url)"
        }
    }
}

class SupabaseManager {
    private let logger = SecureLogger.shared
    static let shared = SupabaseManager()

    private var _client: SupabaseClient?
    private var _configurationError: Error?

    private init() {
        // Pre-validate configuration at init time
        initializeClient()
    }

    @MainActor
    private func initializeClient() {
        let urlString = SecureConfig.shared.supabaseURLSync()
        guard let url = URL(string: urlString), !urlString.isEmpty else {
            logger.error("Invalid Supabase URL configuration: \(urlString)")
            _configurationError = SupabaseConfigurationError.invalidURL(urlString)
            return
        }
        let key = SecureConfig.shared.supabaseAnonKey

        // Wire certificate pinning into every Supabase network call
        // (auth, database, storage, functions). Without this, the pinning
        // code in Shared/Security/CertificatePinning.swift is unreachable
        // and all traffic falls back to the system trust store, which is
        // defeatable by any CA that the user (or an attacker with the
        // right to install a profile) has added to the device.
        //
        // In DEBUG builds CertificatePinning's configuration disables the
        // pinning check (see PinningConfiguration.development), so local
        // TLS-inspecting proxies (Charles, mitmproxy) continue to work
        // during development.
        let pinnedSession = CertificatePinning.createSecureURLSession()
        let options = SupabaseClientOptions(
            global: SupabaseClientOptions.GlobalOptions(session: pinnedSession)
        )
        _client = SupabaseClient(supabaseURL: url, supabaseKey: key, options: options)
    }

    var client: SupabaseClient {
        get async {
            if let existingClient = _client {
                return existingClient
            }

            // Try to initialize if not already done
            await MainActor.run {
                if _client == nil {
                    initializeClient()
                }
            }

            // If still nil, we have a critical configuration issue
            // Log and return a placeholder that will fail gracefully on use
            if _client == nil {
                logger.error("Supabase client unavailable - configuration error")
                // Create with placeholder URL that will fail gracefully on API calls
                let placeholderURL = URL(string: "https://invalid.supabase.co")!
                return SupabaseClient(supabaseURL: placeholderURL, supabaseKey: "invalid")
            }

            return _client!
        }
    }

    // Synchronous accessor for contexts that cannot await (e.g., DI factories)
    // WARNING: This should only be called from MainActor context
    @MainActor
    var syncClient: SupabaseClient {
        if let existing = _client { return existing }

        // Try to initialize
        initializeClient()

        if let client = _client {
            return client
        }

        // Return placeholder client that will fail gracefully
        logger.error("Supabase syncClient unavailable - returning placeholder")
        let placeholderURL = URL(string: "https://invalid.supabase.co")!
        return SupabaseClient(supabaseURL: placeholderURL, supabaseKey: "invalid")
    }

    /// Check if Supabase is properly configured
    var isConfigured: Bool {
        _client != nil
    }

    /// Get any configuration error that occurred
    var configurationError: Error? {
        _configurationError
    }
}

// Convenience accessor for backward compatibility
var supabase: SupabaseClient {
    get async {
        await SupabaseManager.shared.client
    }
}

// Synchronous convenience accessor
@MainActor
var supabaseSync: SupabaseClient { SupabaseManager.shared.syncClient }
