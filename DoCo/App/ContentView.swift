import SwiftUI

struct ContentView: View {
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var termsService: TermsService

    var body: some View {
        Group {
            if authManager.isAuthenticated {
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
}

#Preview {
    ContentView()
        .environmentObject(AuthManager.shared)
        .environmentObject(TermsService.shared)
}
