//======================================================================
// MARK: - PushNotificationService.swift
// Purpose: APNs registration, token storage and notification tap routing
// Path: DoCo/Repositories/PushNotificationService.swift
//======================================================================

import Foundation
import Combine
import UIKit
import UserNotifications
import Supabase

@MainActor
final class PushNotificationService: NSObject, ObservableObject {
    static let shared = PushNotificationService()

    //###########################################################################
    // MARK: - Routing
    // 通知タップ時の遷移先。MainTabViewがこれを監視して画面を開く
    //###########################################################################

    enum Route: Equatable, Sendable {
        case profile(userId: String)
        case post(postId: String)
    }

    @Published var pendingRoute: Route?
    @Published private(set) var isAuthorized = false

    private let logger = SecureLogger.shared
    /// この端末のAPNsトークン。Keychainに退避して起動をまたいでも保持する。
    /// メモリだけだと、APNsコールバックが来る前(オフライン起動など)に
    /// サインアウトされたとき「どの行を消せばいいか」が分からなくなる
    private var latestDeviceToken: String? {
        didSet {
            guard let latestDeviceToken, latestDeviceToken != oldValue else { return }
            try? SecureKeychain.shared.storeString(latestDeviceToken, for: Self.tokenStorageKey)
        }
    }

    private static let tokenStorageKey = "apns_device_token"

    private override init() {
        super.init()
        // 前回起動時のトークンを復元(サインアウト時にこの端末の行だけ消すため)
        latestDeviceToken = try? SecureKeychain.shared.retrieveString(for: Self.tokenStorageKey)
    }

    //###########################################################################
    // MARK: - Registration
    // Overview: 許可を求めてAPNsに登録する。既に許可済みなら黙って再登録のみ
    //###########################################################################

    func requestAuthorizationAndRegister() async {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            guard granted else {
                logger.info("Push notifications not authorized by user")
                return
            }
            UIApplication.shared.registerForRemoteNotifications()
        } catch {
            logger.error("Push authorization failed: \(error.localizedDescription)")
        }
    }

    /// 既に許可済みの場合だけ再登録する(起動ごとにダイアログを出さない)
    func registerIfAlreadyAuthorized() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        isAuthorized = settings.authorizationStatus == .authorized ||
                       settings.authorizationStatus == .provisional
        guard isAuthorized else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    //###########################################################################
    // MARK: - Device Token
    //###########################################################################

    func didRegister(deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        latestDeviceToken = token
        scheduleTokenSync(token)
    }

    /// 再試行を1本に保つ。サインアウト時にキャンセルできるようハンドルを持つ
    private func scheduleTokenSync(_ token: String) {
        tokenSyncTask?.cancel()
        tokenSyncTask = Task { [weak self] in
            await self?.saveTokenToServer(token)
        }
    }

    func didFailToRegister(error: Error) {
        logger.error("APNs registration failed: \(error.localizedDescription)")
    }

    /// サインイン直後など、ユーザーが確定したタイミングで再保存する
    func syncTokenAfterSignIn() async {
        guard let token = latestDeviceToken else {
            await registerIfAlreadyAuthorized()
            return
        }
        scheduleTokenSync(token)
    }

    /// 保存に失敗したまま未同期のトークン。前面復帰時に再試行する
    private var tokenNeedsSync = false
    /// 実行中(またはバックオフ待機中)の保存タスク
    private var tokenSyncTask: Task<Void, Never>?

    private func saveTokenToServer(_ token: String) async {
        // 起動直後はHTTP/3のスタンバイ〜TCPフォールバックで通信が数十秒詰まることがあり、
        // 1回きりの送信だとトークンが保存されないままプッシュが届かなくなる
        // (実機ログで発生: -1005 network connection was lost)。
        // 短いバックオフで数回粘り、それでも駄目なら前面復帰時に再試行する。
        let delaysSeconds: [UInt64] = [0, 2, 5, 15]

        for (attempt, delay) in delaysSeconds.enumerated() {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            }
            // 待機中にサインアウトが始まったら送らない。
            // removeTokenFromServer が行を消した直後にここが走ると、まだ有効な
            // 旧セッションで行が復活し、サインアウト済みの端末に前ユーザー宛の
            // 通知が届き続ける(共有端末で特に問題になる)
            guard !Task.isCancelled else {
                logger.info("Device token sync cancelled (sign-out in progress)")
                return
            }
            if await trySaveToken(token, attempt: attempt + 1) {
                tokenNeedsSync = false
                return
            }
        }

        guard !Task.isCancelled else { return }
        tokenNeedsSync = true
        logger.warning("Device token still unsaved; will retry when the app returns to the foreground")
    }

    /// 1回分の送信。成功したらtrue
    private func trySaveToken(_ token: String, attempt: Int) async -> Bool {
        do {
            // user_idはRLS(user_id = auth.uid())と絶対にズレないようセッションから取る
            let session = try await supabase.auth.session
            // セッション取得の待ち時間にサインアウトが始まっている場合があるため
            // 書き込み直前にもう一度確認する
            guard !Task.isCancelled else { return false }
            let userId = session.user.id.uuidString.lowercased()

            #if DEBUG
            let environment = "sandbox"   // Xcodeのdevelopmentビルドはsandbox APNs
            #else
            let environment = "production"
            #endif

            let payload: [String: AnyJSON] = [
                "user_id": .string(userId),
                "token": .string(token),
                "platform": .string("ios"),
                "environment": .string(environment),
                "updated_at": .string(ISO8601DateFormatter().string(from: Date()))
            ]

            try await supabase
                .from("device_tokens")
                .upsert(payload, onConflict: "token")
                .execute()

            logger.info("Device token registered for push notifications")
            return true
        } catch {
            logger.error("Failed to save device token (attempt \(attempt)): \(error.localizedDescription)")
            return false
        }
    }

    /// アプリが前面に戻ったときのフック。
    /// - iOS設定で通知をONにして戻ってきた場合に登録し直す(これが無いと
    ///   次のコールドローンチまでトークンが取れずプッシュが一切届かない)
    /// - 起動時の通信不良で保存できていないトークンを拾い直す
    func refreshOnForeground() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let authorizedNow = settings.authorizationStatus == .authorized ||
                            settings.authorizationStatus == .provisional
        let wasAuthorized = isAuthorized
        isAuthorized = authorizedNow

        // 拒否→許可に変わったらAPNsへ登録し直す
        if authorizedNow && (!wasAuthorized || latestDeviceToken == nil) {
            UIApplication.shared.registerForRemoteNotifications()
        }

        guard tokenNeedsSync, let token = latestDeviceToken else { return }
        logger.info("Retrying pending device token registration")
        scheduleTokenSync(token)
    }

    /// サインアウト時に端末のトークンを削除する(次のユーザーに通知が飛ばないように)
    func removeTokenFromServer() async {
        // 削除より先に保留中の再試行を止める。バックオフ待機中のタスクが
        // 削除直後(旧セッションはまだ有効)に走ると行を作り直してしまい、
        // サインアウトした端末が前ユーザー宛の通知を受け続ける。
        // cancel()だけでは送信中のリクエストは止まらないため、完了を待ってから消す
        tokenSyncTask?.cancel()
        await tokenSyncTask?.value
        tokenSyncTask = nil
        tokenNeedsSync = false

        // 消すのはこの端末の行だけ。user_idで消すと、同じアカウントで
        // サインインしている他の端末のプッシュまで止まってしまう
        // (device_tokensは1ユーザー複数端末を前提にした設計)
        guard let token = latestDeviceToken else {
            logger.warning("No device token stored for this device; nothing to remove")
            return
        }
        do {
            try await supabase
                .from("device_tokens")
                .delete()
                .eq("token", value: token)
                .execute()
            logger.info("Device token removed on sign out")
        } catch {
            logger.error("Failed to remove device token: \(error.localizedDescription)")
        }
    }

    //###########################################################################
    // MARK: - Badge
    //###########################################################################

    func updateBadge(count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count) { error in
            guard let error else { return }
            // 完了ハンドラは任意のスレッドで呼ばれる。selfを跨がせず
            // 文字列だけ持ってメインへ渡す
            let message = error.localizedDescription
            Task { @MainActor in
                SecureLogger.shared.error("Failed to set badge: \(message)")
            }
        }
    }

    //###########################################################################
    // MARK: - Payload → Route
    //###########################################################################

    /// ペイロード→遷移先の対応付け。副作用が無い純粋関数なので
    /// staticにして単体テストから直接検証できるようにしている
    nonisolated static func route(from userInfo: [AnyHashable: Any]) -> Route? {
        let type = userInfo["type"] as? String
        switch type {
        case "follow", "follow_request", "follow_accepted":
            if let actorId = userInfo["actor_id"] as? String, !actorId.isEmpty {
                return .profile(userId: actorId)
            }
        case "like", "comment", "new_post":
            if let postId = userInfo["post_id"] as? String, !postId.isEmpty {
                return .post(postId: postId)
            }
            // 投稿が既に削除されている場合は相手のプロフィールへ逃がす
            if let actorId = userInfo["actor_id"] as? String, !actorId.isEmpty {
                return .profile(userId: actorId)
            }
        default:
            return nil
        }
        return nil
    }
}

//###############################################################################
// MARK: - UNUserNotificationCenterDelegate
//###############################################################################

extension PushNotificationService: UNUserNotificationCenterDelegate {

    // これらは async 版ではなく完了ハンドラ版で実装している。
    // async 版は nonisolated なのでバックグラウンドの executor で走り、
    // 中で MainActor.run を使っても「抜けた後」はバックグラウンドに戻る。
    // すると Swift が生成するブリッジが UNUserNotificationCenter の完了
    // ハンドラをそのスレッドから呼び、UIKit が
    //   'Call must be made on main thread'
    // で落ちる(通知タップでクラッシュしていた原因)。
    // 完了ハンドラを自分で持てば、メインに載せてから呼べる。

    /// アプリ表示中でもバナーを出す(マップを見ている最中の通知に気付けるように)。
    /// 完了ハンドラをメインで呼ばないと、iOSは前面表示中の通知を黙って捨てる
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // 辞書は非Sendableなので、Taskに渡す前にここで文字列へ落とす
        let type = notification.request.content.userInfo["type"] as? String ?? "unknown"
        Task { @MainActor in
            self.logger.info("Push willPresent (foreground): type=\(type)")
            completionHandler([.banner, .sound, .badge])
        }
    }

    /// 通知タップ: ペイロードから遷移先を決めてMainTabViewに渡す
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // 同上。遷移先の判定は副作用が無いのでこの場で済ませ、
        // Taskへ渡すのはSendableな値だけにする
        let userInfo = response.notification.request.content.userInfo
        let type = userInfo["type"] as? String ?? "unknown"
        let resolved = Self.route(from: userInfo)
        Task { @MainActor in
            if let route = resolved {
                self.pendingRoute = route
                self.logger.info("Push tapped: type=\(type) -> route set")
            } else {
                // ペイロードのtypeが想定外だと無反応になる。黙って捨てない
                self.logger.warning("Push tapped but no route resolved: type=\(type)")
            }
            Task { await NotificationService.shared.loadUnreadCount() }
            completionHandler()
        }
    }
}
