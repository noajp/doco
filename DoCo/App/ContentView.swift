import SwiftUI
import MapKit

struct ContentView: View {
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var termsService: TermsService

    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "mymap" {
                // サインイン不要でマイマップの見た目を確認するための DEBUG 専用入口
                // （DoCo の Supabase は本番なので、シミュレータで実アカウントを作らない）
                NavigationStack { MyMapView(posts: MyMapPreviewData.posts) }
            } else if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "trip" {
                NavigationStack {
                    TripMapView(trip: TripPreviewData.trip,
                                previewPosts: TripPreviewData.posts, previewMembers: TripPreviewData.members)
                }
            } else if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "trips" {
                NavigationStack { TripsListView() }
            } else if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "store" {
                // 地図1枚の売場UI（モックデータのみ・通信なし）
                StoreMapView()
            } else if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "floormap" {
                // メインの地図だけを吉祥寺で開く。お店を押してフロアマップを試すための入口
                FloorMapPreviewMap()
            } else if ProcessInfo.processInfo.environment["DOCO_PREVIEW"] == "floorsample" {
                // ほかの人が作った見本の店。検索やいいねを1台で試すための入口
                FloorMapSample.view()
            } else {
                mainContent
            }
            #else
            mainContent
            #endif
        }
        .onAppear {
            ConsoleLogger.shared.forceLog("ContentView appeared - isAuthenticated: \(authManager.isAuthenticated)")
            #if DEBUG
            if ["mymap", "trip", "trips", "store", "floormap", "floorsample"].contains(ProcessInfo.processInfo.environment["DOCO_PREVIEW"] ?? "") { return }
            // Dev auth (DOCO_DEV_AUTH=1) はここで起動する。以前は MainTabView.onAppear
            // のみで呼んでいたが、MainTabView は認証済みでないと表示されないため
            // 未ログイン状態からは永遠に発動しなかった（鶏と卵）。
            if !authManager.isAuthenticated {
                authManager.enableDevelopmentAuth()
            }
            #endif
            if authManager.isAuthenticated {
                Task {
                    await termsService.checkTermsAcceptance()
                }
            }
        }
        .onChange(of: authManager.isAuthenticated) { _, isAuthenticated in
            if isAuthenticated {
                Task {
                    await termsService.checkTermsAcceptance()
                }
            } else {
                termsService.reset()
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        Group {
            if authManager.isCheckingSession {
                // 起動直後のセッション復元中はスプラッシュを表示。
                // これがないと復元完了までサインイン画面がチラ見えする
                launchSplash
            } else if authManager.isAuthenticated {
                if termsService.isChecking {
                    // 規約チェック中もスプラッシュを出し続ける。以前はここで
                    // スピナー画面に切り替わり、起動時に「回るアイコンがチラッと
                    // 見える」原因になっていた（スプラッシュ→スピナー→マップの
                    // 3段階を、スプラッシュ→マップの2段階にする）
                    launchSplash
                } else if termsService.hasAcceptedCurrentTerms {
                    MainTabView()
                } else {
                    NavigationStack {
                        EULAAcceptanceView()
                    }
                }
            } else {
                SignInView()
            }
        }
    }

    // MARK: - Launch Splash

    /// 起動時スプラッシュ: サインイン画面のロゴ部分と同じ表示（ボタン類なし）。
    /// 見た目を揃えることで、未ログイン時はスプラッシュ→サインイン画面への
    /// 遷移が「ボタンが現れるだけ」になり継ぎ目が目立たない
    private var launchSplash: some View {
        ZStack {
            MinimalDesign.Colors.background
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Text("DoCo")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .tracking(2)

                Text("Break free from the timeline,\nexpand your world")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AuthManager.shared)
        .environmentObject(TermsService.shared)
}

#if DEBUG
// MARK: - Floor Map Preview

/// サインインせずに、メインの地図からフロアマップを開く流れを確認する
private struct FloorMapPreviewMap: View {
    @StateObject private var mapManager = FloorMapPreviewMap.kichijoji()
    @StateObject private var locationManager = MapLocationService()

    var body: some View {
        MapContentView(
            mapManager: mapManager,
            locationManager: locationManager,
            postManager: PostManager.shared,
            authManager: AuthManager.shared,
            showingCreatePost: .constant(false),
            shouldMoveToCurrentLocation: .constant(false),
            tappedLocation: .constant(nil),
            vTipPoint: .constant(.zero)
        )
        .ignoresSafeArea()
    }

    private static func kichijoji() -> MapManager {
        let manager = MapManager()
        manager.hasSetInitialCamera = true
        manager.cameraPosition = .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: 35.7046, longitude: 139.5784), distance: 450))
        return manager
    }
}
#endif
