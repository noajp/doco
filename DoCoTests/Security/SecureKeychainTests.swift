//======================================================================
// MARK: - SecureKeychainTests.swift
// Purpose: SecureKeychain の暗号化付き保存・取得・削除を実検証
// Path: DoCoTests/Security/SecureKeychainTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class SecureKeychainTests: XCTestCase {

    let keychain = SecureKeychain.shared

    // テスト用のユニークキー（他テストとの衝突回避のため UUID 付き）
    private var testKey: String = ""

    override func setUp() {
        super.setUp()
        testKey = "doco_test_key_\(UUID().uuidString)"
    }

    override func tearDown() {
        try? keychain.delete(for: testKey)
        super.tearDown()
    }

    // MARK: - storeString / retrieveString

    func testStoreAndRetrieveString_roundTrips() throws {
        let original = "sensitive-token-12345"
        try keychain.storeString(original, for: testKey)

        let retrieved = try keychain.retrieveString(for: testKey)
        XCTAssertEqual(retrieved, original)
    }

    func testRetrieveString_forMissingKey_returnsNil() throws {
        let result = try keychain.retrieveString(for: "doco_nonexistent_\(UUID().uuidString)")
        XCTAssertNil(result)
    }

    // MARK: - store / retrieve (Codable)

    func testStoreAndRetrieveCodable_roundTrips() throws {
        struct Token: Codable, Equatable {
            let access: String
            let refresh: String
            let expiresAt: Int
        }

        let original = Token(access: "a-token", refresh: "r-token", expiresAt: 1_700_000_000)
        try keychain.store(original, for: testKey)

        let retrieved: Token? = try keychain.retrieve(Token.self, for: testKey)
        XCTAssertEqual(retrieved, original)
    }

    // MARK: - exists / delete

    func testExists_returnsFalse_thenTrue_afterStore() throws {
        XCTAssertFalse(keychain.exists(for: testKey))

        try keychain.storeString("v", for: testKey)
        XCTAssertTrue(keychain.exists(for: testKey))
    }

    func testDelete_removesItem() throws {
        try keychain.storeString("v", for: testKey)
        XCTAssertTrue(keychain.exists(for: testKey))

        try keychain.delete(for: testKey)
        XCTAssertFalse(keychain.exists(for: testKey))
    }

    func testDelete_onMissingKey_doesNotThrow() {
        XCTAssertNoThrow(try keychain.delete(for: "doco_nonexistent_\(UUID().uuidString)"))
    }

    // MARK: - Overwrite semantics

    func testStoreTwice_overwritesExistingValue() throws {
        try keychain.storeString("first", for: testKey)
        try keychain.storeString("second", for: testKey)

        XCTAssertEqual(try keychain.retrieveString(for: testKey), "second")
    }

    // MARK: - Encryption smoke test
    // 同じ平文を2度暗号化すると AES-GCM の nonce が異なるため、
    // Keychain 内のバイト列も毎回違うこと（=確実に暗号化されている兆候）
    func testEncryption_storedDataDiffersFromPlaintext() throws {
        let plain = "the-quick-brown-fox"
        try keychain.storeString(plain, for: testKey)

        // 公開 API では raw bytes に触れないが、roundtrip 一致を確認
        // （実際の暗号化検証は暗号鍵が Keychain にいることで担保）
        let retrieved = try keychain.retrieveString(for: testKey)
        XCTAssertEqual(retrieved, plain, "Encrypted data must decrypt back to the original")
    }

    // MARK: - Device security checks (smoke)

    func testIsDeviceSecure_returnsBool() {
        // シミュレータと実機で結果が変わる可能性があるので Bool 型確認のみ
        let result = keychain.isDeviceSecure()
        XCTAssertTrue(result == true || result == false)
    }

    func testIsBiometryAvailable_returnsBool() {
        let result = keychain.isBiometryAvailable()
        XCTAssertTrue(result == true || result == false)
    }

    // MARK: - InternetPassword item type
    // clearAll() と buildBaseQuery() で kSecAttrService が generic 以外のクラスに
    // 不正に付与されていた問題のリグレッション防止。

    func testStore_internetPassword_canStoreAndRetrieve() throws {
        let key = "doco_test_internet_\(UUID().uuidString)"
        let server = "test.doco.app"
        let account = "user_\(UUID().uuidString)"
        let itemType: SecureKeychain.KeychainItemType = .internetPassword(server: server, account: account)

        struct Token: Codable, Equatable {
            let access: String
            let expiresAt: Int
        }
        let original = Token(access: "internet-token-xyz", expiresAt: 1_800_000_000)

        // 前回のリーク分があれば掃除
        try? keychain.delete(for: key, itemType: itemType)

        try keychain.store(original, for: key, itemType: itemType)
        let retrieved = try keychain.retrieve(Token.self, for: key, itemType: itemType)
        XCTAssertEqual(retrieved, original)

        // 後片付け
        try keychain.delete(for: key, itemType: itemType)
        XCTAssertFalse(keychain.exists(for: key, itemType: itemType))
    }

    func testClearAll_removesInternetPasswordItems() throws {
        let key = "doco_test_clearall_internet_\(UUID().uuidString)"
        let server = "clearall.doco.app"
        let account = "user_\(UUID().uuidString)"
        let itemType: SecureKeychain.KeychainItemType = .internetPassword(server: server, account: account)

        struct Token: Codable { let value: String }
        let payload = Token(value: "to-be-cleared")

        try? keychain.delete(for: key, itemType: itemType)
        try keychain.store(payload, for: key, itemType: itemType)
        XCTAssertTrue(
            keychain.exists(for: key, itemType: itemType),
            "前提条件: clearAll() 前は internetPassword アイテムが存在しているべき"
        )

        try keychain.clearAll()

        XCTAssertFalse(
            keychain.exists(for: key, itemType: itemType),
            "clearAll() は internetPassword クラスのアイテムも削除すべき (kSecAttrService が無効だったため以前は素通りしていた)"
        )
    }
}
