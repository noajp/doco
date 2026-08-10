import SwiftUI

struct ContentView: View {
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var termsService: TermsService

    var body: some View {
        Group {
            if authManager.isCheckingSession {
                // 起動直後のセッション復元中はスプラッシュを表示。
                // これがないと復元完了までサインイン画面がチラ見えする
                launchSplash
            } else if authManager.isAuthenticated {
                if termsService.isChecking {
                    // Loading state while checking terms
                    ZStack {
                        MinimalDesign.Colors.background
                            .ignoresSafeArea()
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    }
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
        .onAppear {
            ConsoleLogger.shared.forceLog("ContentView appeared - isAuthenticated: \(authManager.isAuthenticated)")
            #if DEBUG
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
