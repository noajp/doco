//======================================================================
// MARK: - SignUpFlowView.swift
// Purpose: Sign up flow with step indicator (Step 1: Apple Auth, Step 2: Profile Setup)
// Path: DoCo/Views/Auth/SignUpFlowView.swift
//======================================================================

import SwiftUI
import AuthenticationServices
import Supabase
import PhotosUI

struct SignUpFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authManager: AuthManager

    @State private var currentStep: Int
    @State private var session: Session?
    @State private var showError = false
    @State private var errorMessage = ""

    private let customBlack = MinimalDesign.Colors.background
    /// サインインで「アカウント未登録のApple ID」だった場合、その認証済み
    /// セッションを引き継ぐ。フローは「案内→プロフィール作成」の2ステップになり、
    /// Apple認証は再度行わない（認証はサインイン時の1回で完結させる。
    /// アカウント有無の判定にはApple認証が必須なため、案内を認証より前に
    /// 出すことは技術的に不可能 — その代わり二度目の認証を無くした）。
    private let noAccountSession: Session?
    private let totalSteps = 2

    init(noAccountSession: Session? = nil) {
        self.noAccountSession = noAccountSession
        _currentStep = State(initialValue: 1)
        _session = State(initialValue: noAccountSession)
    }

    var body: some View {
        ZStack {
            customBlack
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header with close button and step indicator
                VStack(spacing: 16) {
                    // Close button
                    HStack {
                        Button(action: { dismiss() }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 24)

                    // Step indicator
                    StepIndicator(currentStep: currentStep, totalSteps: totalSteps)
                        .padding(.horizontal, 32)
                }
                .padding(.top, 60)

                // Content based on current step.
                // Normal sign-up:            1 = Apple auth, 2 = profile setup
                // From sign-in (no account): 1 = notice（認証はサインイン時に完了済み）, 2 = profile setup
                if noAccountSession != nil && currentStep == 1 {
                    NoAccountNoticeView(
                        onContinue: {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                currentStep = 2
                            }
                        }
                    )
                } else if noAccountSession == nil && currentStep == 1 {
                    SignUpStep1View(
                        onSuccess: { newSession in
                            session = newSession
                            withAnimation(.easeInOut(duration: 0.3)) {
                                currentStep = 2
                            }
                        },
                        onError: { message in
                            errorMessage = message
                            showError = true
                        }
                    )
                } else if let session = session {
                    SignUpStep2View(
                        session: session,
                        onComplete: {
                            dismiss()
                        }
                    )
                    .environmentObject(authManager)
                }

                Spacer()
            }
        }
        .alert("Error", isPresented: $showError) {
            Button("OK") {}
        } message: {
            Text(errorMessage)
        }
    }
}

// MARK: - Step Indicator

struct StepIndicator: View {
    let currentStep: Int
    let totalSteps: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...totalSteps, id: \.self) { step in
                Capsule()
                    .fill(step <= currentStep ? Color.white : Color.white.opacity(0.3))
                    .frame(height: 4)
            }
        }
    }
}

// MARK: - No Account Notice (sign-in flow-in only)

/// Shown when a user tried to *sign in* with an Apple ID that has no account.
/// Explains why they landed in the sign-up flow instead of silently dropping
/// them into profile setup.
struct NoAccountNoticeView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            VStack(spacing: 16) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 64, weight: .regular))
                    .foregroundColor(.white.opacity(0.85))

                Text("No Account Found")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)

                Text("This Apple ID doesn't have a DoCo account yet.\nYou're already verified — just set up your profile to finish.")
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .padding(.horizontal, 32)

            Spacer()

            Button(action: onContinue) {
                Text("Create My Account")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .cornerRadius(26)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 60)
        }
    }
}

// MARK: - Step 1: Apple Authentication

struct SignUpStep1View: View {
    /// Apple認証完了後のサーバー処理中（セッション作成・プロフィール確認）。
    /// これが無いと認証後の数秒間「画面が固まった」ように見える
    @State private var isProcessing = false

    let onSuccess: (Session) -> Void
    let onError: (String) -> Void

    // Raw nonce for the current Apple Sign-Up request.
    // Generated when the request is created and consumed when exchanging the id token.
    @State private var currentNonce: String? = nil

    private let customBlack = MinimalDesign.Colors.background

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            // Logo and title
            VStack(spacing: 12) {
                Text("DoCo")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .tracking(2)

                Text("Create your account")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
            }

            Spacer()

            // Apple Sign Up Button
            VStack(spacing: 16) {
                SignInWithAppleButton(.signUp) { request in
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
                        await handleAppleSignUp(result)
                    }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 52)
                .cornerRadius(26)

                Text("We'll create your account using your Apple ID")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 60)
        }
        .overlay {
            if isProcessing {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.4)
                }
            }
        }
    }

    @MainActor
    private func handleAppleSignUp(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                SecureLogger.shared.error("Failed to get Apple ID credential")
                onError("Failed to get Apple ID credential")
                return
            }

            guard let identityToken = appleIDCredential.identityToken,
                  let identityTokenString = String(data: identityToken, encoding: .utf8) else {
                SecureLogger.shared.error("Failed to get identity token")
                onError("Failed to get identity token")
                return
            }

            // A nonce MUST be bound to this token exchange. If it is missing we
            // cannot prove the idToken was issued in response to our request.
            guard let rawNonce = currentNonce else {
                SecureLogger.shared.error("Missing nonce for Apple Sign Up - aborting")
                onError("Sign up failed. Please try again.")
                return
            }
            // Invalidate the nonce so it cannot be reused by a later callback.
            currentNonce = nil
            isProcessing = true
            defer { isProcessing = false }

            do {
                let session = try await supabase.auth.signInWithIdToken(
                    credentials: .init(
                        provider: .apple,
                        idToken: identityTokenString,
                        nonce: rawNonce
                    )
                )

                SecureLogger.shared.info("Apple Sign Up successful: \(session.user.id)")

                // プロフィールが既に存在するかチェック
                let profileExists = try await checkProfileExists(userId: session.user.id.uuidString)

                if profileExists {
                    // 既にアカウントがある場合はサインアウトしてエラー表示
                    SecureLogger.shared.warning("Account already exists")
                    try? await supabase.auth.signOut()
                    onError("Account already exists. Please sign in instead.")
                } else {
                    // Link the Apple authorizationCode so the tokens can be revoked when
                    // the account is deleted (App Store requirement). Best-effort.
                    // トークン紐づけはベストエフォートなのでバックグラウンドで実行
                    // （awaitするとEdge Functionのコールドスタートで遷移が数秒止まる）
                    if let codeData = appleIDCredential.authorizationCode,
                       let code = String(data: codeData, encoding: .utf8) {
                        Task { await AuthManager.shared.linkAppleCredential(authorizationCode: code) }
                    }

                    // 新規ユーザー → Step 2へ
                    onSuccess(session)
                }
            } catch {
                SecureLogger.shared.error("Apple Sign Up failed: \(error.localizedDescription)")
                onError("Sign up failed. Please try again.")
            }

        case .failure(let error):
            SecureLogger.shared.error("Apple Sign Up authorization failed: \(error.localizedDescription)")
            if (error as NSError).code != 1001 { // 1001 = user cancelled
                onError("Sign up failed. Please try again.")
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

// MARK: - Step 2: Profile Setup

struct SignUpStep2View: View {
    let session: Session
    let onComplete: () -> Void

    @EnvironmentObject var authManager: AuthManager

    @State private var userId = ""
    @State private var displayName = ""
    @State private var bio = ""
    @State private var selectedCountry: Country?
    @State private var countrySearchQuery = ""
    @State private var showCountryPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var avatarImage: UIImage?

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isUserIdValid = false
    @State private var isCheckingUserId = false
    @State private var userIdValidationMessage = ""

    var body: some View {
        VStack(spacing: 0) {
            // Step title
            Text("Complete Your Profile")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
                .padding(.top, 32)

            ScrollView {
                VStack(spacing: 20) {
                    // Avatar picker
                    VStack(spacing: 12) {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            ZStack {
                                if let avatarImage = avatarImage {
                                    Image(uiImage: avatarImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 100, height: 100)
                                        .clipShape(Circle())
                                } else {
                                    Circle()
                                        .fill(MinimalDesign.Colors.secondaryBackground)
                                        .frame(width: 100, height: 100)
                                        .overlay(
                                            Image(systemName: "person.fill")
                                                .font(.system(size: 40))
                                                .foregroundColor(MinimalDesign.Colors.textSecondary)
                                        )
                                }

                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 32, height: 32)
                                    .overlay(
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 14))
                                            .foregroundColor(MinimalDesign.Colors.background)
                                    )
                                    .offset(x: 35, y: 35)
                            }
                        }
                        .onChange(of: selectedPhotoItem) { _, newItem in
                            Task {
                                if let data = try? await newItem?.loadTransferable(type: Data.self),
                                   let image = UIImage(data: data) {
                                    avatarImage = image
                                }
                            }
                        }

                        Text("Add Profile Photo")
                            .font(.system(size: 14))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)
                    }
                    .padding(.top, 20)

                    // User ID field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("User ID")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)

                        HStack {
                            Text("@")
                                .foregroundColor(MinimalDesign.Colors.textSecondary)
                            TextField("username", text: $userId)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundColor(.white)
                                .onChange(of: userId) { _, newValue in
                                    validateUserId(newValue)
                                }
                        }
                        .padding()
                        .background(MinimalDesign.Colors.secondaryBackground)
                        .cornerRadius(12)

                        if !userIdValidationMessage.isEmpty {
                            Text(userIdValidationMessage)
                                .font(.system(size: 12))
                                .foregroundColor(isUserIdValid ? .green : .red)
                        }
                    }

                    // Display Name field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Display Name")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)

                        TextField("Your name", text: $displayName)
                            .padding()
                            .background(MinimalDesign.Colors.secondaryBackground)
                            .cornerRadius(12)
                            .foregroundColor(.white)
                    }

                    // Home Country field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Home Country")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)

                        Button(action: { showCountryPicker = true }) {
                            HStack {
                                if let country = selectedCountry {
                                    Text("\(country.emoji) \(country.name)")
                                        .foregroundColor(MinimalDesign.Colors.text)
                                } else {
                                    Text("Select your home country")
                                        .foregroundColor(MinimalDesign.Colors.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(MinimalDesign.Colors.textSecondary)
                            }
                            .padding()
                            .background(MinimalDesign.Colors.secondaryBackground)
                            .cornerRadius(12)
                        }
                    }

                    // Bio field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Bio (Optional)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)

                        TextField("Tell us about yourself", text: $bio, axis: .vertical)
                            .lineLimit(3...6)
                            .padding()
                            .background(MinimalDesign.Colors.secondaryBackground)
                            .cornerRadius(12)
                            .foregroundColor(.white)
                    }

                    // Error message
                    if let error = errorMessage {
                        Text(error)
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                            .padding(.top, 8)
                    }

                    // Complete button
                    Button(action: {
                        Task {
                            await createProfile()
                        }
                    }) {
                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: MinimalDesign.Colors.background))
                        } else {
                            Text("Complete Sign Up")
                                .font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(canComplete ? Color.white : Color.white.opacity(0.5))
                    .foregroundColor(MinimalDesign.Colors.background)
                    .cornerRadius(26)
                    .disabled(!canComplete || isLoading)
                    .padding(.top, 16)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 40)
            }
        }
        .sheet(isPresented: $showCountryPicker) {
            CountryPickerSheet(selectedCountry: $selectedCountry, countrySearchQuery: $countrySearchQuery)
        }
    }

    private var canComplete: Bool {
        isUserIdValid && !displayName.isEmpty && selectedCountry != nil
    }

    private func validateUserId(_ id: String) {
        guard !id.isEmpty else {
            userIdValidationMessage = ""
            isUserIdValid = false
            return
        }

        // 形式チェック
        let validPattern = "^[a-zA-Z0-9_]{3,20}$"
        let regex = try? NSRegularExpression(pattern: validPattern)
        let range = NSRange(id.startIndex..., in: id)

        guard regex?.firstMatch(in: id, range: range) != nil else {
            userIdValidationMessage = "3-20 characters, letters, numbers, underscores only"
            isUserIdValid = false
            return
        }

        // 重複チェック
        isCheckingUserId = true
        Task {
            let exists = await checkUserIdExists(id)
            await MainActor.run {
                isCheckingUserId = false
                if exists {
                    userIdValidationMessage = "This user ID is already taken"
                    isUserIdValid = false
                } else {
                    userIdValidationMessage = "Available!"
                    isUserIdValid = true
                }
            }
        }
    }

    private func checkUserIdExists(_ id: String) async -> Bool {
        do {
            let response = try await supabase
                .from("profiles")
                .select("userid")
                .eq("userid", value: id.lowercased())
                .execute()

            let decoder = JSONDecoder()
            let profiles = try? decoder.decode([[String: String]].self, from: response.data)
            return !(profiles?.isEmpty ?? true)
        } catch {
            return false
        }
    }

    @MainActor
    private func createProfile() async {
        isLoading = true
        errorMessage = nil

        do {
            var avatarUrl: String? = nil

            // アバター画像をアップロード（best-effort: 失敗してもアカウント作成は止めない）。
            // パスの uid は小文字に揃える（Storage ポリシー / 既存データの規約に合わせる）。
            //
            // resizedToFit は必須。avatarsバケットの上限は2MBで、iPhoneの写真を
            // 原寸のまま送ると必ず超過して弾かれ、この best-effort の catch に
            // 落ちて「設定したのに反映されない」状態になっていた
            // (プロフィール編集側は元から縮小しているので動いていた)。
            // 回転の正規化も resizedToFit が兼ねる。
            if let image = avatarImage,
               let imageData = image.resizedToFit(maxDimension: 2048).jpegData(compressionQuality: 0.8) {
                let uid = session.user.id.uuidString.lowercased()
                let fileName = "\(uid)/avatar.jpg"
                do {
                    let supabaseClient = await supabase
                    // Resolve the auth token before the FIRST storage request. Right after
                    // sign-in the upload could otherwise be sent before the JWT is ready and
                    // go out as anon, which Storage RLS rejects even with a correct path.
                    _ = try? await supabaseClient.auth.session
                    try await supabaseClient.storage
                        .from("avatars")
                        .upload(fileName, data: imageData, options: FileOptions(contentType: "image/jpeg", upsert: true))

                    avatarUrl = try supabaseClient.storage
                        .from("avatars")
                        .getPublicURL(path: fileName)
                        .absoluteString
                } catch {
                    SecureLogger.shared.error("Avatar upload failed; creating account without a photo: \(error.localizedDescription)")
                }
            }

            // プロフィールを作成
            let profileData: [String: AnyJSON] = [
                "id": .string(session.user.id.uuidString.lowercased()),
                "userid": .string(userId.lowercased()),
                "display_name": .string(displayName),
                "bio": .string(bio),
                "avatar_url": avatarUrl.map { .string($0) } ?? .null,
                "home_country": selectedCountry.map { .string($0.countryCode) } ?? .null
            ]

            try await supabase
                .from("profiles")
                .insert(profileData)
                .execute()

            SecureLogger.shared.info("Profile created successfully for new user")

            // プロフィールINSERTが成功した時点で情報は全て手元にあるので、
            // validateSession() の再チェックはせず直接ログイン状態を確定する。
            // （再チェックが read-after-write のラグ等で失敗すると signOut され、
            // 作成成功したのにログイン画面へ戻る審査指摘バグになっていた）
            await authManager.completeSignIn(
                session: session,
                homeCountry: selectedCountry?.countryCode
            )

            // 完了
            onComplete()
        } catch {
            errorMessage = error.localizedDescription
            SecureLogger.shared.error("Profile creation failed: \(error.localizedDescription)")
        }

        isLoading = false
    }
}

#Preview {
    SignUpFlowView()
        .environmentObject(AuthManager.shared)
}
