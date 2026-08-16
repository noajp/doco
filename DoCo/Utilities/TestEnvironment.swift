//======================================================================
// MARK: - TestEnvironment.swift
// Purpose: Detect an XCTest run so destructive production calls can be
//          refused before they leave the device
// Path: DoCo/Utilities/TestEnvironment.swift
//======================================================================
import Foundation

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
        // テストバンドルが注入されるとXCTestフレームワークがロードされる
        return NSClassFromString("XCTestCase") != nil
    }
}
