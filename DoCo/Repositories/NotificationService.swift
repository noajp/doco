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
        let count = await SupabaseService.shared.getUnreadNotificationCount()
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
        }
    }

    // MARK: - Mark All as Read

    func markAllAsRead() async {
        let success = await SupabaseService.shared.markAllNotificationsAsRead()
        if success {
            unreadCount = 0
        }
    }

    // MARK: - Clear Badge

    func clearBadge() {
        unreadCount = 0
    }
}
