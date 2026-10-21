//======================================================================
// MARK: - TestEnvironment.swift
// Purpose: Detect an XCTest run so destructive production calls can be
//          refused before they leave the device
// Path: DoCo/Utilities/TestEnvironment.swift
//======================================================================
import Foundation
import Supabase

enum TestEnvironment {

    /// XCTest実行中か。
    ///
    /// なぜ必要か: 単体テストはアプリ本体のプロセス内で走るため、端末に保存済みの
    /// **本物のログインセッション**をそのまま使えてしまう。実際に
    /// DeleteAccountTests がテスト用UUIDでdeleteAccount()を呼んだ結果、
    /// サーバーがJWTの指す実アカウント(=開発者本人)を削除した事故が起きた
    /// (2026-08-16)。破壊的なリクエストはこのフラグで水際で止める。
    ///
    /// 判定は環境変数とXCTestクラスの両方を見る。Xcodeのバージョンや実行方法
    /// (xcodebuild / Test Plan / Xcode UI)で片方しか立たない場合があるため。
    static var isRunningTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil { return true }
        if environment["XCTestBundlePath"] != nil { return true }
        if environment["XCTestSessionIdentifier"] != nil { return true }
        // UI テストは XCUIApplication がアプリを別プロセスで起動するので、上の
        // 環境変数も XCTest も無い。UI テストは必ずこの引数を渡す
        if ProcessInfo.processInfo.arguments.contains("--uitesting") { return true }
        // テストバンドルが注入されるとXCTestフレームワークがロードされる
        return NSClassFromString("XCTestCase") != nil
    }

    // MARK: - Test backend

    /// 本番プロジェクトのホスト。テスト中にこのホストへ向いたら即停止する
    static let productionHost = "kkznkqshpdzlhtuawasm.supabase.co"

    /// テスト中に Supabase クライアントが向く先。
    ///
    /// なぜ必要か: テストはアプリ本体のプロセス内で走り、本番を直接叩いていた
    /// (2026-08-16 に実アカウントを削除)。破壊的な操作ごとにガードを足す方式は
    /// 新しい操作が増えるたびに漏れるので、クライアントの接続先そのものを差し替える。
    ///
    /// - `DOCO_TEST_SUPABASE_URL` / `DOCO_TEST_SUPABASE_ANON_KEY` があればそれを使う
    ///   (ブランチDBなど)。本番ホストを指定しても受け付けない
    /// - 無ければローカル Supabase の既定ポート。`supabase start` していなければ
    ///   接続できずに即失敗する（本番には絶対に届かない）
    static var supabaseURL: URL {
        let environment = ProcessInfo.processInfo.environment
        if let raw = environment["DOCO_TEST_SUPABASE_URL"], let url = URL(string: raw) {
            return url
        }
        return URL(string: "http://127.0.0.1:54321")!
    }

    static var supabaseAnonKey: String {
        ProcessInfo.processInfo.environment["DOCO_TEST_SUPABASE_ANON_KEY"] ?? "test-only-anon-key"
    }

    /// 本番プロジェクトの参照名（ホストの先頭ラベル）
    static let productionProjectRef = "kkznkqshpdzlhtuawasm"

    /// 末尾ドット付き・大文字・カスタムドメイン経由なども本番とみなす
    static func isProduction(_ url: URL) -> Bool {
        guard var host = url.host?.lowercased() else { return false }
        while host.hasSuffix(".") { host.removeLast() }
        return host == productionHost || host.contains(productionProjectRef)
    }
}

//###########################################################################
// MARK: - In-Memory Auth Storage
// Function: InMemoryAuthStorage
// Overview: Session storage for test runs. Tests must not read, overwrite or
//           delete the real signed-in session kept in the Keychain.
//###########################################################################

final class InMemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private var items: [String: Data] = [:]
    private let lock = NSLock()

    func store(key: String, value: Data) throws {
        lock.lock(); defer { lock.unlock() }
        items[key] = value
    }

    func retrieve(key: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return items[key]
    }

    func remove(key: String) throws {
        lock.lock(); defer { lock.unlock() }
        items[key] = nil
    }
}
