//======================================================================
// MARK: - LocalizedStrings.swift
// Purpose: Centralized localized strings for the app
// Path: DoCo/Utilities/LocalizedStrings.swift
//======================================================================

import Foundation

enum LocalizedStrings {
    // MARK: - Location Permission Alert
    static let locationPermissionTitle: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "位置情報の許可が必要です"
        } else {
            return "Location Permission Required"
        }
    }()

    static let locationPermissionMessage: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "位置情報機能を使用するには、設定で位置情報へのアクセスを許可してください。"
        } else {
            return "To use location features, please allow location access in Settings."
        }
    }()

    static let openSettings: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "設定を開く"
        } else {
            return "Open Settings"
        }
    }()

    static let cancel: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "キャンセル"
        } else {
            return "Cancel"
        }
    }()

    // MARK: - Privacy Settings
    static let locationSectionTitle: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "Location"
        } else {
            return "Location"
        }
    }()

    static let locationManagedBySystem: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "位置情報の許可はiOSの設定で管理されます"
        } else {
            return "Location permissions are managed in iOS Settings"
        }
    }()

    static let locationSettingsInstruction: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "設定 > DoCo > 位置情報 から位置情報のアクセスを管理できます"
        } else {
            return "Go to Settings > DoCo > Location to control location access"
        }
    }()

    static let showMyLocationOnMap: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "地図上に現在地を表示"
        } else {
            return "Show my location on the map"
        }
    }()

    static let showMyLocationDescription: String = {
        if Locale.current.language.languageCode?.identifier == "ja" {
            return "地図上に青いマーカーで現在地を表示します"
        } else {
            return "Display your current location as a blue marker on the map"
        }
    }()
}
