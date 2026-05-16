//======================================================================
// MARK: - LiquidGlassBottomTabBar.swift
// Purpose: Bottom tab bar with liquid glass effect containing profile, post, and location buttons
// Path: DoCo/Views/Components/Advanced/LiquidGlassBottomTabBar.swift
//======================================================================

import SwiftUI
import CoreLocation

enum TabType: String, Hashable, Sendable {
    case search
    case post
    case location
    case profile
}

struct LiquidGlassBottomTabBar: View {
    let onSearchTapped: () -> Void
    let onProfileTapped: () -> Void
    let onPostTapped: () -> Void
    let onLocationTapped: () -> Void

    @State private var selectedTab: TabType = .post
    @State private var showingLocationPermissionAlert = false
    @Namespace private var namespace

    private let buttonWidth: CGFloat = 44
    private let buttonHeight: CGFloat = 44
    private let selectedColor = Color(red: 0.0, green: 0.55, blue: 0.75)

    // Check iOS location permission status
    private var isLocationAuthorized: Bool {
        let status = CLLocationManager().authorizationStatus
        return status == .authorizedWhenInUse || status == .authorizedAlways
    }

    var body: some View {
        tabBarBody
            .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("MainTabBar")
            .accessibilityAddTraits(.isTabBar)
            .alert(LocalizedStrings.locationPermissionTitle, isPresented: $showingLocationPermissionAlert) {
                Button(LocalizedStrings.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(LocalizedStrings.cancel, role: .cancel) { }
            } message: {
                Text(LocalizedStrings.locationPermissionMessage)
            }
    }

    // MARK: - Tab Bar Body

    @ViewBuilder
    private var tabBarBody: some View {
        if #available(iOS 26.0, *) {
            ios26TabBar
        } else {
            legacyTabBar
        }
    }

    // MARK: - iOS 26+ Native Liquid Glass

    @available(iOS 26.0, *)
    private var ios26TabBar: some View {
        // Apple純正GlassEffectContainerで子要素間のガラスモーフィングを有効化
        SwiftUI.GlassEffectContainer {
            HStack(spacing: 24) {
                tabButton(.search, icon: "magnifyingglass", fontSize: 20) {
                    onSearchTapped()
                }
                tabButton(.post, icon: "plus", fontSize: 22) {
                    onPostTapped()
                }
                tabButton(.location, icon: "location.fill", fontSize: 20) {
                    if isLocationAuthorized {
                        onLocationTapped()
                    } else {
                        showingLocationPermissionAlert = true
                    }
                }
                tabButton(.profile, icon: "person.fill", fontSize: 20) {
                    onProfileTapped()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(height: 52)
            // バー全体のガラス背景（カプセル型）
            .glassEffect(.regular, in: .capsule)
        }
    }

    @available(iOS 26.0, *)
    private func tabButton(
        _ tab: TabType,
        icon: String,
        fontSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        let isSelected = selectedTab == tab
        let iconColor: Color = {
            if tab == .location && !isLocationAuthorized {
                return .white.opacity(0.3)
            }
            return isSelected ? selectedColor : .white
        }()

        return Button {
            withAnimation(.bouncy) {
                selectedTab = tab
            }
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: buttonWidth, height: buttonHeight)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(Self.accessibilityIdentifier(for: tab))
        .accessibilityAddTraits(.isButton)
        // 選択中タブのみガラスの雫ハイライト
        // 同一IDでglassEffectIDを付けることでタブ間をスライド移動
        .glassEffect(
            isSelected ? .regular.interactive() : .clear,
            in: .circle
        )
        .glassEffectID(isSelected ? "selectedTab" : nil, in: namespace)
    }

    static func accessibilityIdentifier(for tab: TabType) -> String {
        switch tab {
        case .search:   return "SearchTab"
        case .post:     return "PostTab"
        case .location: return "LocationTab"
        case .profile:  return "ProfileTab"
        }
    }

    // MARK: - Legacy (pre-iOS 26)

    private var legacyTabBar: some View {
        GlassEffectContainer {
            HStack(spacing: 24) {
                legacyButton(.search, icon: "magnifyingglass", fontSize: 20) {
                    onSearchTapped()
                }
                legacyButton(.post, icon: "plus", fontSize: 22) {
                    onPostTapped()
                }
                legacyButton(.location, icon: "location.fill", fontSize: 20) {
                    if isLocationAuthorized {
                        onLocationTapped()
                    } else {
                        showingLocationPermissionAlert = true
                    }
                }
                legacyButton(.profile, icon: "person.fill", fontSize: 20) {
                    onProfileTapped()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(height: 52)
        }
        .coordinatedGlassEffect(id: "bottom-tab-bar")
        .animation(.smooth(duration: 0.3), value: selectedTab)
    }

    private func legacyButton(
        _ tab: TabType,
        icon: String,
        fontSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        let isSelected = selectedTab == tab
        let iconColor: Color = {
            if tab == .location && !isLocationAuthorized {
                return .white.opacity(0.3)
            }
            return isSelected ? selectedColor : .white
        }()

        return Button {
            selectedTab = tab
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: buttonWidth, height: buttonHeight)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(Self.accessibilityIdentifier(for: tab))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Preview
#Preview {
    ZStack {
        LinearGradient(
            gradient: Gradient(colors: [
                Color.blue.opacity(0.3),
                Color.purple.opacity(0.3)
            ]),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()

        LiquidGlassBottomTabBar(
            onSearchTapped: { },
            onProfileTapped: { },
            onPostTapped: { },
            onLocationTapped: { }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: .center, vertical: .bottom))
        .padding(.bottom, 40)
    }
}
