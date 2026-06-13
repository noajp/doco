//======================================================================
// MARK: - DeviceOnlyAuthStorage.swift
// Purpose: Supabase セッション（access / refresh トークン）を
//          kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly で Keychain 保存する
//          AuthLocalStorage 実装。
// Why: SDK 既定の KeychainLocalStorage は AfterFirstUnlock（ThisDeviceOnly 無し）で
//      保存するため、リフレッシュトークンが暗号化バックアップに含まれ、別端末へ
//      復元してなりすませる。ThisDeviceOnly にすることでバックアップ/端末移行から
//      セッションを除外する（セキュリティ監査 #8）。
// Path: DoCo/Shared/Supabase/DeviceOnlyAuthStorage.swift
//======================================================================

import Foundation
import Security
import Supabase

/// Keychain-backed `AuthLocalStorage` that stores items as device-only
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) so the persisted session
/// is never written to iTunes/iCloud backups and cannot be migrated to another device.
struct DeviceOnlyAuthStorage: AuthLocalStorage {
    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "com.doco.app") + ".supabase.auth") {
        self.service = service
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    func store(key: String, value: Data) throws {
        // Upsert: remove any existing item, then add with device-only accessibility.
        SecItemDelete(baseQuery(key) as CFDictionary)

        var attributes = baseQuery(key)
        attributes[kSecValueData as String] = value
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func retrieve(key: String) throws -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func remove(key: String) throws {
        let status = SecItemDelete(baseQuery(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
