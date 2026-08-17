//======================================================================
// MARK: - UserProfileView.swift
// Purpose: User profile view for displaying other users' information
// Path: DoCo/Views/UserProfileView.swift
//======================================================================

import SwiftUI
import Supabase

struct UserProfileView: View {
    let userName: String
    let userId: String
    @Binding var isPresented: Bool
    /// 投稿タップでマップへ飛ばしたい呼び出し元が指定する。
    /// 未指定なら TabBarProfileView 側で投稿詳細を開く
    var onNavigateToPost: ((Post) -> Void)?
    @EnvironmentObject var authManager: AuthManager

    var body: some View {
        NavigationStack {
            ZStack {
                // Background layer (solid black #121212)
                MinimalDesign.Colors.background
                    .ignoresSafeArea()

                // Embed TabBarProfileView with userId parameter
                // It will handle loading and displaying the profile
                // selectedUserIdForProfile を渡さないと .constant(nil) に落ち、
                // ブロック後の「一覧へ戻る」代入が捨てられて相手の画面に留まる
                TabBarProfileView(
                    userId: userId,
                    selectedUserIdForProfile: Binding(
                        get: { nil },
                        set: { newValue in
                            // nil = ブロック等でこの画面を閉じたい合図
                            if newValue == nil { isPresented = false }
                        }
                    ),
                    onNavigateToPost: onNavigateToPost
                )
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.text)
                    }
                }
            }
            .toolbarBackground(MinimalDesign.Colors.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .onAppear {
            SecureLogger.shared.info("UserProfileView: Displaying profile for userId: \(userId), userName: \(userName)")
        }
    }
}

#Preview {
    UserProfileView(
        userName: "John Doe",
        userId: "12345678",
        isPresented: .constant(true)
    )
}