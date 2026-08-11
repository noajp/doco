//======================================================================
// MARK: - SignInView.swift
// Purpose: Sign in screen with Apple authentication
// Path: DoCo/Views/Auth/SignInView.swift
//======================================================================

import SwiftUI
import AuthenticationServices
import Supabase

struct SignInView: View {
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSignUp = false
    // Raw nonce for the current Apple Sign-In request.
    // Generated when the request is created and consumed when exchanging the id token.
    @State private var currentNonce: String? = nil
    // サインインしたApple IDにアカウントが無かった場合にtrue。サインアップ
    // フローの先頭に「アカウントがありません」案内ステップを挟む
    @State private var signUpShowsNotice = false
    // サインアップフローの提示ごとに変えるID。SwiftUIが前回の画面状態
    // （進行中のステップ等）を使い回して表示が壊れるのを防ぐ
    @State private var signUpFlowID = UUID()

    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var authManager: AuthManager

    // カスタムデザイン用の色定義
    private let customBlack = MinimalDesign.Colors.background

    var body: some View {
        ZStack {
            // シンプルな黒背景
            customBlack
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 80)

                // ロゴエリア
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

                Spacer()

                // Apple Sign In Button
                VStack(spacing: 24) {
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName, .email]
                        // Bind the request to a fresh nonce so the resulting
                        // idToken cannot be replayed against the Supabase backend.
                        do {
                            let rawNonce = try AuthManager.generateRandomNonce()
                            currentNonce = rawNonce
                            request.nonce = AuthManager.sha256Hash(rawNonce)
                        } catch {
                            SecureLogger.shared.error("Failed to generate nonce: \(error.localizedDescription)")
                            currentNonce = nil
                        }
                    } onCompletion: { result in
                        Task {
                            await handleAppleSignIn(result)
                        }
                    }
                    .signInWithAppleButtonStyle(.white)
                    .frame(height: 52)
                    .cornerRadius(26)

                        // Sign Up リンク
                    HStack(spacing: 4) {
                        Text("Don't have an account?")
                            .font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.6))

                        Button(action: {
                            signUpShowsNotice = false
                            signUpFlowID = UUID()
                            showSignUp = true
                        }) {
                            Text("Sign Up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 60)
            }
        }
        .alert("Error", isPresented: $showError) {
            Button("OK") {}
        } message: {
            Text(errorMessage)
        }
        .onChange(of: authManager.isAuthenticated) { _, isAuthenticated in
            if isAuthenticated {
                dismiss()
            }
        }
        .fullScreenCover(isPresented: $showSignUp, onDismiss: {
            signUpShowsNotice = false
        }) {
            SignUpFlowView(showNoAccountNotice: signUpShowsNotice)
                .id(signUpFlowID)
                .environmentObject(authManager)
        }
    }

    @MainActor
    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                SecureLogger.shared.error("Failed to get Apple ID credential")
                errorMessage = "Sign in failed. Please try again."
                showError = true
                return
            }

            guard let identityToken = appleIDCredential.identityToken,
                  let identityTokenString = String(data: identityToken, encoding: .utf8) else {
                SecureLogger.shared.error("Failed to get identity token")
                errorMessage = "Sign in failed. Please try again."
                showError = true
                return
            }

            // A nonce MUST be bound to this token exchange. If it is missing we
            // cannot prove the idToken was issued in response to our request.
            guard let rawNonce = currentNonce else {
                SecureLogger.shared.error("Missing nonce for Apple Sign In - aborting")
                errorMessage = "Sign in failed. Please try again."
                showError = true
                return
            }
            // Invalidate the nonce so it cannot be reused by a later callback.
            currentNonce = nil

            do {
                // Supabaseに認証情報を送信
                let session = try await supabase.auth.signInWithIdToken(
                    credentials: .init(
                        provider: .apple,
                        idToken: identityTokenString,
                        nonce: rawNonce
                    )
                )

                SecureLogger.shared.info("Apple Sign In successful: \(session.user.id)")

                // Link the Apple authorizationCode so the tokens can be revoked when
                // the account is deleted (App Store requirement). Best-effort.
                if let codeData = appleIDCredential.authorizationCode,
                   let code = String(data: codeData, encoding: .utf8) {
                    await authManager.linkAppleCredential(authorizationCode: code)
                }

                // プロフィールが存在するかチェック
                let profileExists = try await checkProfileExists(userId: session.user.id.uuidString)

                if profileExists {
                    // 既存ユーザー → 確認済みのセッションでそのままログイン完了。
                    // validateSession() の再チェックはしない（冗長な2回目の確認が
                    // 一時的に失敗すると無言でサインアウトされ、審査指摘の
                    // 「ログイン画面に戻るループ」になるため）。
                    SecureLogger.shared.info("Existing user detected, completing sign in")
                    await authManager.completeSignIn(session: session)
                    // onChangeでdismiss()が呼ばれるのを待つ
                } else {
                    // Apple認証は成功したがプロフィール未作成（＝新規ユーザー）。
                    // 中途半端なセッションは破棄し、「アカウントがありません→
                    // Apple認証→プロフィール作成」の自然な順のサインアップへ誘導する
                    SecureLogger.shared.info("No profile yet - routing to sign-up with notice")
                    try? await supabase.auth.signOut()
                    signUpShowsNotice = true
                    signUpFlowID = UUID()
                    showSignUp = true
                }
            } catch {
                SecureLogger.shared.error("Apple Sign In failed: \(error.localizedDescription)")
                errorMessage = "Sign in failed. Please try again."
                showError = true
            }

        case .failure(let error):
            SecureLogger.shared.error("Apple Sign In authorization failed: \(error.localizedDescription)")
            if (error as NSError).code != 1001 { // 1001 = user cancelled
                errorMessage = "Sign in failed. Please try again."
                showError = true
            }
        }
    }

    private func checkProfileExists(userId: String) async throws -> Bool {
        let response = try await supabase
            .from("profiles")
            .select("id")
            .eq("id", value: userId)
            .execute()

        let decoder = JSONDecoder()
        let profiles = try? decoder.decode([UserProfile].self, from: response.data)

        return !(profiles?.isEmpty ?? true)
    }
}

#Preview {
    SignInView()
        .environmentObject(AuthManager.shared)
}
