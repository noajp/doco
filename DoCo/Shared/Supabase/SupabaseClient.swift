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
    /// The URL the client was built with (the SDK keeps its own copy internal).
    /// Lets tests assert they are not pointed at production.
    private(set) var clientURL: URL?

    private init() {
        // The client is created lazily on first access via `client` /
        // `syncClient`, both of which initialize on the main actor.
        // `initializeClient()` is @MainActor-isolated and cannot be called
        // from this nonisolated init.
    }

    @MainActor
    private func initializeClient() {
        // テスト実行中は本番に一切つながないクライアントを作る（TestEnvironment 参照）
        if TestEnvironment.isRunningTests {
            let url = TestEnvironment.supabaseURL
            precondition(
                !TestEnvironment.isProduction(url),
                "Tests must never talk to the production Supabase project (\(TestEnvironment.productionHost))"
            )
            logger.info("Test run: Supabase client points at \(url.host ?? "?") with in-memory session storage")
            clientURL = url
            _client = SupabaseClient(
                supabaseURL: url,
                supabaseKey: TestEnvironment.supabaseAnonKey,
                options: SupabaseClientOptions(
                    auth: SupabaseClientOptions.AuthOptions(storage: InMemoryAuthStorage())
                )
            )
            return
        }

        let urlString = SecureConfig.shared.supabaseURLSync()
        guard let url = URL(string: urlString), !urlString.isEmpty else {
            logger.error("Invalid Supabase URL configuration: \(urlString)")
            _configurationError = SupabaseConfigurationError.invalidURL(urlString)
            return
        }
        clientURL = url
        let key = SecureConfig.shared.supabaseAnonKey
        // Persist the session (access + refresh token) device-only so it is excluded from
        // backups / device migration (security #8). The SDK default stores it AfterFirstUnlock
        // (backup-portable). NOTE: switching storage backends logs out any pre-existing session
        // once (it was written under the old default store) — acceptable pre-launch.
        _client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: SupabaseClientOptions.AuthOptions(storage: DeviceOnlyAuthStorage())
            )
        )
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
