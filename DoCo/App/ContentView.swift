import SwiftUI

struct ContentView: View {
    @EnvironmentObject var authManager: AuthManager

    var body: some View {
        Group {
            if authManager.isAuthenticated {
                MainTabView()
            } else {
                SignInView()
            }
        }
        .onAppear {
            ConsoleLogger.shared.forceLog("ContentView appeared - isAuthenticated: \(authManager.isAuthenticated)")
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AuthManager.shared)
}
