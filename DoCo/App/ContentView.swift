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
