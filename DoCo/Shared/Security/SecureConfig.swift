//======================================================================
// MARK: - SecureConfig.swift
// Purpose: Secure configuration management using Keychain and environment variables (Keychainと環境変数を使用したセキュアな設定管理)
// Path: DoCo/Core/Security/SecureConfig.swift
//======================================================================

import Foundation
import Security

@MainActor
struct SecureConfig {
    static let shared = SecureConfig()

    private init() {
        // Initialize secure keychain integration
        // Note: Async initialization will be handled on first access
    }

    private static var didAttemptSecretsImport = false
    private static var isInitialized = false

    // MARK: - Secure Storage Integration
    private let secureKeychain = SecureKeychain.shared
    
    // MARK: - Keychain Keys
    private enum KeychainKey: String, CaseIterable {
        case supabaseURL = "supabase_url"
        case supabaseAnonKey = "supabase_anon_key"
    }

    // MARK: - Compiled-in fallback (public values; safe to ship)
    // The Supabase URL and the *publishable* anon key are designed to be embedded in
    // client apps — access is gated by Row Level Security, not by keeping these secret.
    // They are also already committed in project.pbxproj. This compiled-in fallback is the
    // final tier so a fresh Release install can always reach Supabase even when the Keychain
    // is empty: Xcode does NOT emit custom INFOPLIST_KEY_* values into the generated
    // Info.plist, and Secrets.plist ships only in DEBUG. Without this, the very first launch
    // of a release build falls back to a placeholder client and Sign in with Apple fails.
    private static let fallbackSupabaseURL = "https://kkznkqshpdzlhtuawasm.supabase.co"
    private static let fallbackSupabaseAnonKey = "sb_publishable_RGmy89gKuDIgsiEXLRz1BA_VR63SkbE"

    // MARK: - Secure Configuration Access
    private static func ensureInitialization() {
        guard !isInitialized else { return }
        shared.initializeSecureStorage()
        isInitialized = true
    }

    private func initializeSecureStorage() {
        // Migrate existing keychain items to encrypted storage if needed
        migrateToSecureStorage()

        // Perform security validation
        if !secureKeychain.isDeviceSecure() {
            SecureLogger.shared.error("Device is not secure - passcode not set")
        }

        if secureKeychain.isBiometryAvailable() {
            SecureLogger.shared.info("Biometry available for additional security")
        }
    }

    private func migrateToSecureStorage() {
        // Check if migration is needed
        for key in KeychainKey.allCases {
            if let legacyValue = getFromKeychain(key: key) {
                do {
                    // Store in secure encrypted keychain
                    try secureKeychain.store(
                        legacyValue,
                        for: key.rawValue,
                        accessControl: .afterFirstUnlockThisDeviceOnly
                    )

                    // Remove legacy item
                    let query: [String: Any] = [
                        kSecClass as String: kSecClassGenericPassword,
                        kSecAttrAccount as String: key.rawValue,
                        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.doco.app"
                    ]
                    SecItemDelete(query as CFDictionary)

                    SecureLogger.shared.info("Migrated \(key.rawValue) to secure storage")
                } catch {
                    SecureLogger.shared.error("Failed to migrate \(key.rawValue): \(error)")
                }
            }
        }
    }

    // MARK: - Configuration Properties
    var supabaseURL: String {
        get {
            // Ensure initialization
            Self.ensureInitialization()

            // Try to get from secure keychain first
            do {
                if let secureURL = try secureKeychain.retrieveString(for: KeychainKey.supabaseURL.rawValue) {
                    return secureURL
                }
            } catch {
                SecureLogger.shared.error("Failed to retrieve Supabase URL from secure storage: \(error)")
            }

            // Try legacy keychain
            if let keychainURL = getFromKeychain(key: .supabaseURL) {
                // Migrate to secure storage
                try? secureKeychain.store(
                    keychainURL,
                    for: KeychainKey.supabaseURL.rawValue,
                    accessControl: .afterFirstUnlockThisDeviceOnly
                )
                return keychainURL
            }

            // Fallback to Info.plist
            if let url = Bundle.main.infoDictionary?["SUPABASE_URL"] as? String, !isPlaceholder(url) {
                // Store in secure keychain for future use
                try? secureKeychain.store(
                    url,
                    for: KeychainKey.supabaseURL.rawValue,
                    accessControl: .afterFirstUnlockThisDeviceOnly
                )
                return url
            }

            // Dev-only: Try Secrets.plist
            if let secrets = loadSecretsPlist(), let url = secrets["SUPABASE_URL"], !isPlaceholder(url) {
                // Cache to secure storage
                try? secureKeychain.store(
                    url,
                    for: KeychainKey.supabaseURL.rawValue,
                    accessControl: .afterFirstUnlockThisDeviceOnly
                )
                return url
            }

            // Compiled-in fallback (public value). Return the constant directly — do NOT
            // cache it to the Keychain. Keychain entries survive app updates/uninstalls, so a
            // cached copy would shadow a future change to fallbackSupabaseURL (e.g. a Supabase
            // project migration) and leave users stuck on a dead URL. Not caching also keeps
            // this hot path free of Keychain IPC. Matches supabaseURLSync()/supabaseAnonKey.
            return Self.fallbackSupabaseURL
        }
    }
    
    // Non-blocking, synchronous accessor used for early initialization paths
    // Falls back to SecureKeychain -> Keychain -> Info.plist -> Secrets.plist
    // ※ secureKeychain.retrieveString は synchronous (throws) で biometric prompt
    //   なしに動作するため、sync context から呼んでも non-blocking。
    //   これがないと async getter が一度走った後の cold state で sync が空文字を
    //   返す問題が発生する。
    func supabaseURLSync() -> String {
        // SecureKeychain (async getter が保存先として使うもの) も確認
        if let secureURL = try? secureKeychain.retrieveString(for: KeychainKey.supabaseURL.rawValue),
           !isPlaceholder(secureURL) {
            return secureURL
        }

        if let keychainURL = getFromKeychain(key: .supabaseURL), !isPlaceholder(keychainURL) {
            return keychainURL
        }

        if let url = Bundle.main.infoDictionary?["SUPABASE_URL"] as? String {
            if !isPlaceholder(url) {
                return url
            }
        }

        if let secrets = loadSecretsPlist(), let url = secrets["SUPABASE_URL"], !isPlaceholder(url) {
            return url
        }

        // Compiled-in fallback (public value) — guarantees a valid client on fresh installs.
        return Self.fallbackSupabaseURL
    }

    var supabaseAnonKey: String {
        // Try to get from Keychain first
        if let keychainKey = getFromKeychain(key: .supabaseAnonKey) {
            return keychainKey
        }

        // Fallback to Info.plist
        if let key = Bundle.main.infoDictionary?["SUPABASE_ANON_KEY"] as? String, !isPlaceholder(key) {
            return key
        }

        // Dev-only: Try Secrets.plist and cache
        if let secrets = loadSecretsPlist(), let key = secrets["SUPABASE_ANON_KEY"], !isPlaceholder(key) {
            saveToKeychain(key: .supabaseAnonKey, value: key)
            return key
        }

        // Compiled-in fallback (publishable key; safe to ship) — guarantees a valid client.
        return Self.fallbackSupabaseAnonKey
    }
    
    // MARK: - Configuration Methods
    func setSupabaseConfig(url: String, anonKey: String) {
        saveToKeychain(key: .supabaseURL, value: url)
        saveToKeychain(key: .supabaseAnonKey, value: anonKey)
    }
    
    // MARK: - Keychain Operations
    private func saveToKeychain(key: KeychainKey, value: String) {
        let data = value.data(using: .utf8)!
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.doco.app",
            kSecValueData as String: data
        ]
        
        // Delete existing item
        SecItemDelete(query as CFDictionary)
        
        // Add new item
        let status = SecItemAdd(query as CFDictionary, nil)
        
        if status != errSecSuccess {
            SecureLogger.shared.error("Failed to save \(key.rawValue) to Keychain: \(status)")
        }
    }
    
    private func getFromKeychain(key: KeychainKey) -> String? {
        let bundleId = Bundle.main.bundleIdentifier ?? "com.doco.app"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrService as String: bundleId,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        SecureLogger.shared.info("Keychain lookup: key=\(key.rawValue), service=\(bundleId)")

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecSuccess,
           let data = result as? Data,
           let string = String(data: data, encoding: .utf8) {
            SecureLogger.shared.info("Keychain success: key=\(key.rawValue)")
            return string
        }

        SecureLogger.shared.warning("Keychain lookup failed: key=\(key.rawValue), status=\(status)")
        return nil
    }

    // MARK: - Secrets.plist (DEV ONLY)
    private func loadSecretsPlist() -> [String: String]? {
        // Run at most once to avoid repeated disk access
        if SecureConfig.didAttemptSecretsImport { return nil }
        SecureConfig.didAttemptSecretsImport = true
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        var result: [String: String] = [:]
        if let u = dict["SUPABASE_URL"] as? String { result["SUPABASE_URL"] = u }
        if let k = dict["SUPABASE_ANON_KEY"] as? String { result["SUPABASE_ANON_KEY"] = k }
        return result
    }

    private func isPlaceholder(_ value: String) -> Bool {
        return value.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("YOUR_SUPABASE_") || value.isEmpty
    }
    
    // MARK: - Development Helper
    #if DEBUG
    func initializeForDevelopment() {
        // These values should be set from a secure source or environment
        // DO NOT commit actual values to Git
        
        if getFromKeychain(key: .supabaseURL) == nil {
            SecureLogger.shared.warning("Please set SUPABASE_URL in Info.plist or call setSupabaseConfig()")
        }
        
        if getFromKeychain(key: .supabaseAnonKey) == nil {
            SecureLogger.shared.warning("Please set SUPABASE_ANON_KEY in Info.plist or call setSupabaseConfig()")
        }
    }
    #endif
}
