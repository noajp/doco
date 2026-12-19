//======================================================================
// MARK: - StoreMapStyle.swift
// Purpose: 売場UIの色と部品（白い地図・黒のボタン・アクセント1色）
// Path: DoCo/Features/StoreMap/StoreMapStyle.swift
//======================================================================
import SwiftUI

enum StoreMapStyle {
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let secondary = Color(red: 0.42, green: 0.44, blue: 0.48)
    static let line = Color(red: 0.90, green: 0.91, blue: 0.92)
    static let surface = Color.white
    static let canvas = Color(red: 0.965, green: 0.965, blue: 0.97)

    /// 目的の棚・ルート・いいねに使う唯一のアクセント
    static let accent = Color(red: 0.98, green: 0.76, blue: 0.10)
    static let accentSoft = Color(red: 1.0, green: 0.96, blue: 0.80)
    static let accentDeep = Color(red: 0.55, green: 0.33, blue: 0.0)

    // Apple マップの屋内表示に寄せた、淡い床・細い線
    static let indoorFloor = Color(red: 0.945, green: 0.945, blue: 0.935)
    static let indoorWall = Color(red: 0.84, green: 0.84, blue: 0.82)
    static let shelfStroke = Color(red: 0.86, green: 0.86, blue: 0.84)

    static let cardShadow = Color.black.opacity(0.10)
}

// MARK: - Card Modifier

struct SoftCard: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        content
            // 影は台紙だけにつける（content 全体につけると、中の文字や間取りにも影が出る）
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(StoreMapStyle.surface)
                    .shadow(color: StoreMapStyle.cardShadow, radius: 18, y: 6)
            }
    }
}

extension View {
    func softCard(radius: CGFloat = 22) -> some View { modifier(SoftCard(radius: radius)) }
}

// MARK: - Buttons

struct InkButtonStyle: ButtonStyle {
    var fill: Color = StoreMapStyle.ink
    var foreground: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(StoreMapStyle.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(StoreMapStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(StoreMapStyle.line, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
