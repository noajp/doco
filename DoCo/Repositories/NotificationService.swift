//======================================================================
// MARK: - NotificationService.swift
// Purpose: Manage notification unread badge count
// Path: DoCo/Repositories/NotificationService.swift
//======================================================================

import Foundation
import SwiftUI
import Combine

@MainActor
class NotificationService: ObservableObject {
    static let shared = NotificationService()

    // MARK: - Published Properties
    @Published var unreadCount: Int = 0

    // MARK: - Dependencies
    private let logger = SecureLogger.shared

    private init() {}

    // MARK: - Load Unread Count

    func loadUnreadCount() async {
        // 取得失敗(nil)のときは既存の件数を保持する。0で上書きすると
        // 通信が不安定なだけでバッジと未読表示が消えてしまう
        guard let count = await SupabaseService.shared.getUnreadNotificationCount() else {
            logger.warning("Unread count unavailable; keeping the previous value")
            return
        }
        unreadCount = count
        // アプリアイコンのバッジも未読数に追従させる
        PushNotificationService.shared.updateBadge(count: count)
        logger.info("NotificationService: unread count = \(count)")
    }

    // MARK: - Mark Single Notification as Read

    func markAsRead(notificationId: String) async {
        let success = await SupabaseService.shared.markNotificationAsRead(notificationId: notificationId)
        if success {
            if unreadCount > 0 {
                unreadCount -= 1
            }
            // 既読にした分はバッジにも即反映する(再取得を待たない)
            PushNotificationService.shared.updateBadge(count: unreadCount)
        }
    }

    // MARK: - Mark All as Read

    func markAllAsRead() async {
        let success = await SupabaseService.shared.markAllNotificationsAsRead()
        if success {
            unreadCount = 0
            PushNotificationService.shared.updateBadge(count: 0)
        }
    }

    // MARK: - Clear Badge

    func clearBadge() {
        unreadCount = 0
        PushNotificationService.shared.updateBadge(count: 0)
    }
}
