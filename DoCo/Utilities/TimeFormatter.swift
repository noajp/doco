//======================================================================
// MARK: - TimeFormatter.swift
// Purpose: Format timestamps into relative time strings
// Path: DoCo/Utilities/TimeFormatter.swift
//======================================================================
import Foundation

struct TimeFormatter {
    /// Check if device language is Japanese
    private static var isJapanese: Bool {
        Locale.current.language.languageCode?.identifier == "ja"
    }

    /// Format a date into a relative time string (e.g., "5分前", "2 hours ago")
    static func timeAgoString(from date: Date) -> String {
        let now = Date()
        let timeInterval = now.timeIntervalSince(date)

        // Negative interval means future date
        if timeInterval < 0 {
            return isJapanese ? "たった今" : "now"
        }

        let seconds = Int(timeInterval)
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24

        // Less than 1 minute
        if minutes < 1 {
            return isJapanese ? "たった今" : "now"
        }

        // 1-59 minutes
        if minutes < 60 {
            if isJapanese {
                return "\(minutes)分前"
            } else {
                return "\(minutes) min ago"
            }
        }

        // 1-23 hours
        if hours < 24 {
            if isJapanese {
                return "\(hours)時間前"
            } else {
                return "\(hours) hour\(hours == 1 ? "" : "s") ago"
            }
        }

        // 1-6 days
        if days < 7 {
            if isJapanese {
                return "\(days)日前"
            } else {
                return "\(days) day\(days == 1 ? "" : "s") ago"
            }
        }

        // 1-4 weeks
        let weeks = days / 7
        if weeks < 4 {
            if isJapanese {
                return "\(weeks)週間前"
            } else {
                return "\(weeks) week\(weeks == 1 ? "" : "s") ago"
            }
        }

        // More than 4 weeks - show actual date
        let formatter = DateFormatter()
        if isJapanese {
            formatter.locale = Locale(identifier: "ja_JP")
            formatter.dateFormat = "M月d日"
        } else {
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "MMM d"
        }
        return formatter.string(from: date)
    }

    /// Short version: "5m", "2h", "3d"
    static func shortTimeAgoString(from date: Date) -> String {
        let now = Date()
        let timeInterval = now.timeIntervalSince(date)

        if timeInterval < 0 {
            return "now"
        }

        let seconds = Int(timeInterval)
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24

        if minutes < 1 {
            return "now"
        }

        if minutes < 60 {
            return "\(minutes)m"
        }

        if hours < 24 {
            return "\(hours)h"
        }

        if days < 7 {
            return "\(days)d"
        }

        let weeks = days / 7
        if weeks < 4 {
            return "\(weeks)w"
        }

        // More than 4 weeks - show date
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}
