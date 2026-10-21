import SwiftUI
import os.log
import Supabase
import UserNotifications

//###############################################################################
// MARK: - App Delegate
// Function: APNs registration callbacks
// Overview: SwiftUIのAppにはリモート通知のコールバックが無いため、
//           UIApplicationDelegateAdaptorで最小限のデリゲートを橋渡しする
//###############################################################################

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // 起動直後にデリゲートを設定しないと、通知タップ起動時のイベントを取りこぼす
        UNUserNotificationCenter.current().delegate = PushNotificationService.shared
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task { @MainActor in
            PushNotificationService.shared.didRegister(deviceToken: deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Task { @MainActor in
            PushNotificationService.shared.didFailToRegister(error: error)
        }
    }
}

@main
struct DoCoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    /// iOS は background → inactive → active と遷移するので、直前の状態ではなく
    /// 「バックグラウンドを経由したか」で前面復帰を判定する
    @State private var cameFromBackground = false

    // MARK: - Environment Objects (Shared Singletons)
    @StateObject private var authManager = AuthManager.shared
    @StateObject private var postManager = PostManager.shared
    @StateObject private var postService = PostService.shared
    @StateObject private var appSettings = AppSettings.shared
    @StateObject private var followManager = FollowManager.shared
    @StateObject private var reportService = ReportService.shared
    @StateObject private var blockService = BlockService.shared
    @StateObject private var termsService = TermsService.shared
    @StateObject private var notificationService = NotificationService.shared

    init() {
        // ConsoleLoggerを初期化（本番は静かに）
        let consoleLogger = ConsoleLogger.shared

        // Supabase設定を初期化
        initializeSupabaseConfig()
        
        #if DEBUG
        consoleLogger.forceLog("=== DoCo APP INITIALIZATION STARTED ===")
        consoleLogger.forceLog("App Info: Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"), Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown")")
        consoleLogger.forceLog("Device: \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)")
        // 軽量なテストログのみ（重い生成はしない）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            consoleLogger.forceLog("Initialization heartbeat")
        }
        consoleLogger.forceLog("=== DoCo APP INITIALIZATION COMPLETED ===")
        #endif
        
        // Preload profile images in background
        Task {
            await ProfileImageCacheManager.shared.preloadCurrentUserProfileImage()
        }
    }
    
    private func initializeSupabaseConfig() {
        // Supabase設定をKeychainに保存（起動時に一度だけ実行）
        let service = Bundle.main.bundleIdentifier ?? "com.doco.app"

        // Keychainに既に保存されているかチェック
        let checkQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "supabase_anon_key",
            kSecAttrService as String: service,
            kSecReturnData as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(checkQuery as CFDictionary, &result)

        // 既に存在する場合はスキップ
        if status == errSecSuccess {
            SecureLogger.shared.info("Supabase credentials already in Keychain")
            return
        }

        // 認証情報を取得（Info.plist → Secrets.plist の順）
        var supabaseURL: String?
        var supabaseAnonKey: String?

        // Info.plistから試行
        if let url = Bundle.main.infoDictionary?["SUPABASE_URL"] as? String,
           let key = Bundle.main.infoDictionary?["SUPABASE_ANON_KEY"] as? String,
           !url.hasPrefix("YOUR_SUPABASE_"),
           !key.hasPrefix("YOUR_SUPABASE_") {
            supabaseURL = url
            supabaseAnonKey = key
        }

        // Secrets.plistから試行（DEBUGビルドのみ — プロダクションにSecrets.plistを含めない）
        #if DEBUG
        if supabaseURL == nil {
            // プロジェクトルートのSecrets.plistを試行
            let projectRoot = URL(fileURLWithPath: #file)
                .deletingLastPathComponent() // App
                .deletingLastPathComponent() // DoCo
                .deletingLastPathComponent() // プロジェクトルート
            let secretsPath = projectRoot.appendingPathComponent("Secrets.plist")

            if let secretsData = try? Data(contentsOf: secretsPath),
               let secrets = try? PropertyListSerialization.propertyList(from: secretsData, format: nil) as? [String: Any] {
                if let url = secrets["SUPABASE_URL"] as? String,
                   let key = secrets["SUPABASE_ANON_KEY"] as? String {
                    supabaseURL = url
                    supabaseAnonKey = key
                    SecureLogger.shared.info("Loaded config from Secrets.plist at project root")
                }
            }

            // バンドル内のSecrets.plistも試行
            if supabaseURL == nil,
               let secretsURL = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
               let secretsData = try? Data(contentsOf: secretsURL),
               let secrets = try? PropertyListSerialization.propertyList(from: secretsData, format: nil) as? [String: Any] {
                if let url = secrets["SUPABASE_URL"] as? String,
                   let key = secrets["SUPABASE_ANON_KEY"] as? String {
                    supabaseURL = url
                    supabaseAnonKey = key
                    SecureLogger.shared.info("Loaded config from Secrets.plist in bundle")
                }
            }
        }
        #endif

        guard let url = supabaseURL, let key = supabaseAnonKey else {
            SecureLogger.shared.error("Supabase configuration not found in any location")
            return
        }

        // URLをKeychainに保存
        let urlData = url.data(using: .utf8)!
        let urlQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "supabase_url",
            kSecAttrService as String: service,
            kSecValueData as String: urlData
        ]
        SecItemDelete(urlQuery as CFDictionary)
        let urlStatus = SecItemAdd(urlQuery as CFDictionary, nil)

        if urlStatus == errSecSuccess {
            SecureLogger.shared.info("Supabase URL saved to Keychain")
        } else {
            SecureLogger.shared.error("Failed to save Supabase URL: \(urlStatus)")
        }

        // Anon KeyをKeychainに保存
        let keyData = key.data(using: .utf8)!
        let keyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "supabase_anon_key",
            kSecAttrService as String: service,
            kSecValueData as String: keyData
        ]
        SecItemDelete(keyQuery as CFDictionary)
        let keyStatus = SecItemAdd(keyQuery as CFDictionary, nil)

        if keyStatus == errSecSuccess {
            SecureLogger.shared.info("Supabase Anon Key saved to Keychain")
        } else {
            SecureLogger.shared.error("Failed to save Supabase Anon Key: \(keyStatus)")
        }
    }


    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(authManager)
                .environmentObject(postManager)
                .environmentObject(postService)
                .environmentObject(appSettings)
                .environmentObject(followManager)
                .environmentObject(reportService)
                .environmentObject(blockService)
                .environmentObject(termsService)
                .environmentObject(notificationService)
                .onOpenURL { url in
                    // URLドメインのホワイトリスト検証（ログにはスキームのみ記録）
                    SecureLogger.shared.info("Received Deep Link with scheme: \(url.scheme ?? "unknown")")

                    // Accept ONLY our exact project host. hasSuffix + the bare "supabase.co"
                    // apex previously matched any *.supabase.co project (and look-alikes like
                    // "evilsupabase.co"), and a nil host (custom-scheme link) skipped the check
                    // entirely — both feed supabase.auth.session(from:) below (session injection).
                    let expectedHost = "kkznkqshpdzlhtuawasm.supabase.co"
                    guard url.host == expectedHost else {
                        SecureLogger.shared.warning("Rejected deep link from untrusted host: \(url.host ?? "nil")")
                        return
                    }

                    Task {
                        do {
                            // Supabaseの認証URLを処理
                            try await supabase.auth.session(from: url)
                            SecureLogger.shared.info("Successfully handled auth URL")

                            // セッション確立後、AuthManagerを更新
                            _ = try await authManager.validateSession()
                        } catch {
                            SecureLogger.shared.error("Failed to handle auth URL: \(error.localizedDescription)")
                        }
                    }
                }
        }
        .onChange(of: authManager.isAuthenticated) { _, isAuthenticated in
            // コールドスタートではセッション復元が .active より後に終わるため、
            // サインイン状態になった時点を1回の起動として数える（新規サインインも同じ）
            if isAuthenticated { Analytics.log(.appOpen) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { cameFromBackground = true }
            // 起動直後は回線が不安定でトークン登録が落ちることがある。
            // 前面に戻るたびに未同期分を拾い直す(同期済みなら何もしない)
            if phase == .active {
                Task { await PushNotificationService.shared.refreshOnForeground() }
                // 通知センターやシステムのアラートを閉じただけの .active は数えない
                if cameFromBackground {
                    cameFromBackground = false
                    Analytics.log(.appOpen)
                }
            }
        }
    }
}
