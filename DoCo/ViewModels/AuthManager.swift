//======================================================================
// MARK: - AuthManager.swift
// Function: Authentication Manager
// Overview: User authentication, session management, security checks
// Processing: Supabase Auth integration, input validation, device security monitoring
//======================================================================

import Foundation
import Supabase
import Combine
import AuthenticationServices
import CryptoKit

// MARK: - Security Severity Levels

enum SecuritySeverity {
    case low
    case medium
    case high
    case critical
}

@MainActor
class AuthManager: AuthServiceProtocol {
    static let shared = AuthManager()

    @Published var currentUser: AppUser?
    @Published var isAuthenticated = false
    @Published var isLoading = false
    @Published var pendingProfileSetupSession: Session?  // 新規ユーザーのプロフィール設定待ちセッション

    private let logger = SecureLogger.shared

    /// ユーザーIDをログ用にマスク（先頭8文字のみ表示）
    private func maskedId(_ id: String) -> String {
        if id.count > 8 {
            return "\(id.prefix(8))..."
        }
        return id
    }

    private init() {
        // 初期化時は現在のセッションをチェック
        Task {
            let _ = await checkCurrentUser()
        }
    }

    // Publisher exposure for protocol requirement
    var isAuthenticatedPublisher: AnyPublisher<Bool, Never> { $isAuthenticated.eraseToAnyPublisher() }

    //###########################################################################
    // MARK: - Session Management
    // Function: checkCurrentUser
    // Overview: Verify and restore existing user session
    // Processing: Fetch Supabase session → Update currentUser → Return auth status
    //###########################################################################

    func checkCurrentUser() async -> Bool {
        do {
            let session = try await (await supabase).auth.session
            let user = session.user

            // プロファイルが存在するかチェック
            let profileExists = try await checkProfileExists(userId: user.id.uuidString)

            if profileExists {
                // プロフィール情報を取得してhome_countryを含める
                let homeCountry = try? await fetchUserHomeCountry(userId: user.id.uuidString)

                currentUser = AppUser(
                    id: user.id.uuidString,
                    email: user.email,
                    createdAt: user.createdAt.ISO8601Format(),
                    homeCountry: homeCountry
                )
                isAuthenticated = true
                return true
            } else {
                // セッションはあるがプロファイルがない（DBから削除された等）
                logger.warning("Session exists but profile not found - clearing session")
                try? await (await supabase).auth.signOut()
                isAuthenticated = false
                currentUser = nil
                return false
            }

        } catch {
            logger.info("No current user session found")
            isAuthenticated = false
            currentUser = nil
            return false
        }
    }
    
    //###########################################################################
    // MARK: - Sign Up
    // Function: signUp
    // Overview: Create new user account with email and password
    // Processing: Validate input → Create Supabase auth user → Create profile → Return success
    //###########################################################################

    func signUp(email: String, password: String, displayName: String, username: String) async throws {
        logger.info("AuthManager.signUp: begin")

        guard checkRateLimit(for: "sign_up") else {
            throw AuthError.unknown("試行回数が上限に達しました。しばらく待ってから再度お試しください")
        }

        // 入力検証
        let emailValidation = InputValidator.validateEmail(email)
        guard emailValidation.isValid, let validEmail = emailValidation.value else {
            logger.error("AuthManager.signUp: invalid email")
            throw AuthError.invalidInput("有効なメールアドレスを入力してください")
        }

        let passwordValidation = InputValidator.validatePassword(password)
        guard passwordValidation.isValid else {
            logger.error("AuthManager.signUp: weak password")
            throw AuthError.weakPassword(["パスワードは8文字以上で、英字と数字を含む必要があります"])
        }

        // Display name validation: 1-50 characters
        let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDisplayName.isEmpty && trimmedDisplayName.count >= 1 && trimmedDisplayName.count <= 50 else {
            logger.error("AuthManager.signUp: invalid display name")
            throw AuthError.invalidInput("表示名は1-50文字で入力してください")
        }
        let validDisplayName = trimmedDisplayName

        // Username validation: 3-30 characters, lowercase alphanumeric with underscores
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedUsername.isEmpty && trimmedUsername.count >= 3 && trimmedUsername.count <= 30 else {
            logger.error("AuthManager.signUp: invalid username length")
            throw AuthError.invalidInput("ユーザーネームは3-30文字で入力してください")
        }
        guard trimmedUsername.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else {
            logger.error("AuthManager.signUp: invalid username format")
            throw AuthError.invalidInput("ユーザーネームは英数字とアンダースコアのみ使用できます")
        }
        let validUsername = trimmedUsername

        isLoading = true
        defer { isLoading = false }

        logger.info("Sign up attempt")
        SecureLogger.shared.authEvent("sign_up_attempt", userID: nil)

        do {
            let response = try await (await supabase).auth.signUp(
                email: validEmail,
                password: password,
                data: [
                    "display_name": AnyJSON.string(validDisplayName),
                    "username": AnyJSON.string(validUsername)
                ]
            )

            let user = response.user
            logger.info("Sign up successful for user: \(maskedId(user.id.uuidString))")
            SecureLogger.shared.authEvent("sign_up_success", userID: user.id.uuidString)

            // メール認証を常に要求（DEBUGモードでもバイパスしない）
            currentUser = nil
            isAuthenticated = false
            logger.info("Email verification required. Please check your email to verify your account.")

            // handle_new_user関数が自動的にプロフィールを作成するため、
            // ここでは作成しない（RLSポリシー違反を避ける）
            logger.info("Profile will be created by handle_new_user trigger with username: \(validUsername)")

        } catch {
            let ns = error as NSError
            logger.error("Sign up failed: \(error.localizedDescription)")
            SecureLogger.shared.authEvent("sign_up_failed_\(ns.domain)_\(ns.code)")
            throw AuthError.unknown("アカウントの作成に失敗しました。再度お試しください")
        }
    }
    
    // MARK: - Sign In
    
    func signIn(email: String, password: String) async throws {
        logger.info("AuthManager.signIn: begin")

        guard checkRateLimit(for: "sign_in") else {
            throw AuthError.unknown("試行回数が上限に達しました。しばらく待ってから再度お試しください")
        }

        // 入力検証
        let emailValidation = InputValidator.validateEmail(email)
        guard emailValidation.isValid, let validEmail = emailValidation.value else {
            logger.error("AuthManager.signIn: invalid email")
            throw AuthError.invalidInput("有効なメールアドレスを入力してください")
        }
        
        guard !password.isEmpty else {
            logger.error("AuthManager.signIn: empty password")
            throw AuthError.invalidInput("パスワードを入力してください")
        }

        isLoading = true
        defer { isLoading = false }
        
        logger.info("Sign in attempt")
        SecureLogger.shared.authEvent("sign_in_attempt", userID: nil)
        
        do {
            // Normalize email casing; passwords are case-sensitive and must not be trimmed/altered
            let normalizedEmail = validEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            // Use SDK's signIn(email:password:) for this version
            let response = try await (await supabase).auth.signIn(
                email: normalizedEmail,
                password: password
            )
            
            let user = response.user
            logger.info("Sign in successful for user: \(maskedId(user.id.uuidString))")
            SecureLogger.shared.authEvent("sign_in_success", userID: user.id.uuidString)

            // プロフィール情報を取得してhome_countryを含める
            let homeCountry = try? await fetchUserHomeCountry(userId: user.id.uuidString)

            currentUser = AppUser(
                id: user.id.uuidString,
                email: user.email,
                createdAt: user.createdAt.ISO8601Format(),
                homeCountry: homeCountry
            )
            isAuthenticated = true

        } catch {
            logger.error("Sign in failed: \(error.localizedDescription)")
            
            // Supabase特有のエラーハンドリング
            if let nsError = error as NSError? {
                logger.error("AuthManager.signIn: failed domain=\(nsError.domain) code=\(nsError.code) desc=\(nsError.localizedDescription)")
                let errorMessage: String
                switch nsError.code {
                case 400:
                    // アカウント列挙防止: 全ての400エラーで同一メッセージを返す
                    errorMessage = "メールアドレスまたはパスワードが正しくありません"
                case 422:
                    errorMessage = "入力データが無効です。メールアドレスとパスワードを確認してください"
                case 429:
                    errorMessage = "試行回数が上限に達しました。しばらく待ってから再度お試しください"
                default:
                    errorMessage = "サインインに失敗しました"
                }

                SecureLogger.shared.authEvent("sign_in_failed_\(nsError.code)", userID: nil)
                throw AuthError.unknown(errorMessage)
            }

            SecureLogger.shared.authEvent("sign_in_failed_unknown", userID: nil)
            throw AuthError.unknown("サインインに失敗しました")
        }
    }
    
    // MARK: - Password Reset
    
    func sendPasswordResetEmail(email: String) async throws {
        guard checkRateLimit(for: "password_reset") else {
            throw AuthError.unknown("試行回数が上限に達しました。しばらく待ってから再度お試しください")
        }

        let emailValidation = InputValidator.validateEmail(email)
        guard emailValidation.isValid, let validEmail = emailValidation.value else {
            throw AuthError.invalidInput("有効なメールアドレスを入力してください")
        }
        
        logger.info("Password reset request")
        
        do {
            try await (await supabase).auth.resetPasswordForEmail(validEmail)
            logger.info("Password reset email sent")
        } catch {
            logger.error("Password reset failed: \(error.localizedDescription)")
            throw AuthError.unknown("パスワードリセットメールの送信に失敗しました")
        }
    }

    // MARK: - Apple Sign In

    func signInWithApple() async throws {
        guard checkRateLimit(for: "apple_sign_in") else {
            throw AuthError.unknown("試行回数が上限に達しました。しばらく待ってから再度お試しください")
        }

        logger.info("AuthManager.signInWithApple: Starting Apple Sign In")

        let nonce = try randomNonceString()
        let hashedNonce = sha256(nonce)

        let appleIDProvider = ASAuthorizationAppleIDProvider()
        let request = appleIDProvider.createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = hashedNonce

        let authorizationController = ASAuthorizationController(authorizationRequests: [request])

        // Create coordinator to handle the response
        let coordinator = AppleSignInCoordinator(
            nonce: nonce,
            onSuccess: { [weak self] idToken, displayName in
                Task { @MainActor in
                    do {
                        try await self?.handleAppleSignInSuccess(idToken: idToken, nonce: nonce, displayName: displayName)
                    } catch {
                        self?.logger.error("Failed to complete Apple Sign In: \(error.localizedDescription)")
                    }
                }
            },
            onFailure: { [weak self] error in
                self?.logger.error("Apple Sign In failed: \(error.localizedDescription)")
            }
        )

        authorizationController.delegate = coordinator
        authorizationController.presentationContextProvider = coordinator
        authorizationController.performRequests()

        // Keep coordinator alive
        objc_setAssociatedObject(self, "appleSignInCoordinator", coordinator, .OBJC_ASSOCIATION_RETAIN)
    }

    private func handleAppleSignInSuccess(idToken: String, nonce: String, displayName: String?) async throws {
        let response = try await (await supabase).auth.signInWithIdToken(
            credentials: .init(
                provider: .apple,
                idToken: idToken,
                nonce: nonce
            )
        )

        let user = response.user
        logger.info("Apple Sign In successful for user: \(maskedId(user.id.uuidString))")

        // プロフィール情報を取得してhome_countryを含める
        let homeCountry = try? await fetchUserHomeCountry(userId: user.id.uuidString)

        currentUser = AppUser(
            id: user.id.uuidString,
            email: user.email,
            createdAt: user.createdAt.ISO8601Format(),
            homeCountry: homeCountry
        )
        isAuthenticated = true

        // Create profile if this is first sign in
        if let name = displayName, !name.isEmpty {
            await createUserProfile(userId: user.id.uuidString, displayName: name, email: user.email ?? "")
        }

        SecureLogger.shared.authEvent("apple_sign_in_success", userID: user.id.uuidString)
    }

    private func randomNonceString(length: Int = 32) throws -> String {
        return try AuthManager.generateRandomNonce(length: length)
    }

    private func sha256(_ input: String) -> String {
        return AuthManager.sha256Hash(input)
    }

    /// Generate a cryptographically secure random nonce string.
    /// Exposed as `static` so SwiftUI-based Apple Sign-In flows (SignInView, SignUpFlowView)
    /// can reuse the same implementation and avoid nonce-less token exchange.
    static func generateRandomNonce(length: Int = 32) throws -> String {
        precondition(length > 0)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let errorCode = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        guard errorCode == errSecSuccess else {
            SecureLogger.shared.error("SecRandomCopyBytes failed with OSStatus \(errorCode)")
            throw AuthError.unknown("セキュアなノンス生成に失敗しました。再度お試しください")
        }

        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        let nonce = randomBytes.map { byte in
            charset[Int(byte) % charset.count]
        }
        return String(nonce)
    }

    /// SHA-256 hash helper used to bind a raw nonce to the Apple ID token request.
    /// Exposed for reuse by SwiftUI sign-in flows.
    static func sha256Hash(_ input: String) -> String {
        let inputData = Data(input.utf8)
        let hashedData = SHA256.hash(data: inputData)
        let hashString = hashedData.compactMap {
            String(format: "%02x", $0)
        }.joined()
        return hashString
    }

    // MARK: - Sign Out

    func signOut() async {
        logger.info("Sign out attempt")

        do {
            try await (await supabase).auth.signOut()
            currentUser = nil
            isAuthenticated = false
            logger.info("Sign out successful")
        } catch {
            logger.error("Sign out failed: \(error.localizedDescription)")
            // Don't throw error for signOut - just log it
        }
    }

    // MARK: - Delete Account

    func deleteAccount() async throws {
        guard let rawUserId = currentUser?.id else {
            throw AuthError.userNotAuthenticated
        }

        // UUID形式を厳密に検証してインジェクションを防止
        guard let validatedUUID = UUID(uuidString: rawUserId) else {
            logger.error("Invalid user ID format in deleteAccount")
            throw AuthError.unknown("無効なユーザーIDです")
        }
        let userId = validatedUUID.uuidString.lowercased()

        logger.info("Account deletion requested")

        let client = await supabase

        // Best-effort client-side cleanup for rows whose FK is NOT declared with
        // ON DELETE CASCADE against auth.users (notably notifications). Rows
        // that are cascade-linked (posts, likes, comments, follows, profiles)
        // will be removed automatically when the Edge Function deletes the
        // auth.users row below, but we still issue these deletes so the user's
        // data is gone from the UI immediately even if the Edge Function is
        // temporarily unreachable after this point.
        //
        // Failures here must not abort the flow: the authoritative deletion
        // happens server-side. We log and continue.
        do {
            try await client
                .from("notifications")
                .delete()
                .or("recipient_id.eq.\(userId),actor_id.eq.\(userId)")
                .execute()
        } catch {
            logger.warning("Best-effort notifications cleanup failed: \(error.localizedDescription)")
        }

        // Authoritative deletion: call the `delete-account` Edge Function,
        // which runs under service_role and deletes the auth.users row. That
        // cascades through every table whose FK is `REFERENCES auth.users(id)
        // ON DELETE CASCADE` (profiles, posts, likes, comments, follows).
        //
        // This is the step that actually removes the account. If it fails we
        // must surface the error so the UI does not falsely report success.
        do {
            try await client.functions.invoke("delete-account")
        } catch {
            logger.error("delete-account Edge Function failed: \(error.localizedDescription)")
            throw AuthError.unknown("アカウントの削除に失敗しました。時間をおいて再度お試しください")
        }

        logger.info("User record deleted via Edge Function")

        // Sign out locally.
        await signOut()

        logger.info("Account deletion completed successfully")
    }
    
    // MARK: - Rate Limiting

    /// 操作ごとのレート制限設定: (最大試行回数, 時間ウィンドウ秒数)
    private static let rateLimitConfig: [String: (maxAttempts: Int, windowSeconds: TimeInterval)] = [
        "sign_in": (5, 900),          // 5回/15分
        "sign_up": (3, 3600),         // 3回/1時間
        "password_reset": (3, 3600),  // 3回/1時間
        "apple_sign_in": (5, 900)     // 5回/15分
    ]

    /// メモリキャッシュ（高速アクセス用）
    private static var rateLimitRecords: [String: [Date]] = [:]

    /// UserDefaultsキー
    private static let rateLimitStorageKey = "com.doco.rateLimit"

    /// UserDefaultsからレート制限記録を読み込み
    private func loadRateLimitRecords(for operation: String) -> [Date] {
        // メモリキャッシュを優先
        if let cached = AuthManager.rateLimitRecords[operation] {
            return cached
        }
        // UserDefaultsから復元
        guard let dict = UserDefaults.standard.dictionary(forKey: AuthManager.rateLimitStorageKey),
              let timestamps = dict[operation] as? [Double] else {
            return []
        }
        return timestamps.map { Date(timeIntervalSince1970: $0) }
    }

    /// レート制限記録をUserDefaultsに永続化
    private func saveRateLimitRecords() {
        var dict: [String: [Double]] = [:]
        for (op, dates) in AuthManager.rateLimitRecords {
            dict[op] = dates.map { $0.timeIntervalSince1970 }
        }
        UserDefaults.standard.set(dict, forKey: AuthManager.rateLimitStorageKey)
    }

    func checkRateLimit(for operation: String) -> Bool {
        let now = Date()
        let config = AuthManager.rateLimitConfig[operation] ?? (maxAttempts: 10, windowSeconds: 60)

        // 期限切れのレコードを除去
        var records = loadRateLimitRecords(for: operation)
        records.removeAll { now.timeIntervalSince($0) > config.windowSeconds }

        if records.count >= config.maxAttempts {
            logger.warning("Rate limit exceeded for operation: \(operation)")
            return false
        }

        records.append(now)
        AuthManager.rateLimitRecords[operation] = records
        saveRateLimitRecords()
        return true
    }

    // MARK: - Session Validation

    func validateSession() async throws -> Bool {
        do {
            let session = try await (await supabase).auth.session
            let user = session.user

            // プロファイルが存在するかチェック
            let profileExists = try await checkProfileExists(userId: user.id.uuidString)

            if profileExists {
                // プロフィール情報を取得してhome_countryを含める
                let homeCountry = try? await fetchUserHomeCountry(userId: user.id.uuidString)

                currentUser = AppUser(
                    id: user.id.uuidString,
                    email: user.email,
                    createdAt: user.createdAt.ISO8601Format(),
                    homeCountry: homeCountry
                )
                isAuthenticated = true
                logger.info("Session validation successful - user authenticated")
                return true
            } else {
                // プロファイルが存在しない場合（DBから削除された等）
                logger.warning("Session valid but profile not found - signing out")
                await signOut()
                return false
            }
        } catch {
            logger.warning("Session validation failed: \(error.localizedDescription)")
            currentUser = nil
            isAuthenticated = false
            throw AuthError.unknown("セッションの検証に失敗しました")
        }
    }

    // プロファイル存在チェック
    private func checkProfileExists(userId: String) async throws -> Bool {
        let response = try await (await supabase)
            .from("profiles")
            .select("id")
            .eq("id", value: userId)
            .execute()

        let decoder = JSONDecoder()
        let profiles = try? decoder.decode([UserProfile].self, from: response.data)

        return !(profiles?.isEmpty ?? true)
    }
    
    // MARK: - Security Methods (Simplified for DoCo)
    
    func getDeviceSecurityInfo() -> [String: Any] {
        var info: [String: Any] = [:]

        #if targetEnvironment(simulator)
        info["is_simulator"] = true
        #else
        info["is_simulator"] = false
        #endif

        // 簡単なJailbreak検出
        info["is_jailbroken"] = isJailbroken()

        return info
    }
    
    func reportSecurityEvent(_ event: String, severity: SecuritySeverity, details: [String: String]) {
        let severityText: String
        switch severity {
        case .low:
            severityText = "LOW"
        case .medium:
            severityText = "MEDIUM"
        case .high:
            severityText = "HIGH"
        case .critical:
            severityText = "CRITICAL"
        }
        
        logger.warning("Security Event [\(severityText)]: \(event) - \(details)")
    }
    
    private func isJailbroken() -> Bool {
        // 基本的なJailbreak検出（簡略版）
        let jailbreakPaths = [
            "/Applications/Cydia.app",
            "/usr/sbin/sshd",
            "/bin/bash",
            "/etc/apt"
        ]
        
        for path in jailbreakPaths {
            if FileManager.default.fileExists(atPath: path) {
                return true
            }
        }
        
        return false
    }
    
    // MARK: - Profile Creation
    
    private func createUserProfile(userId: String, displayName: String, email: String) async {
        logger.info("Creating user profile for: \(displayName)")

        do {
            // まずプロフィールが既に存在するか確認
            let existingProfile = try await supabase
                .from("profiles")
                .select()
                .eq("id", value: userId)
                .execute()

            let decoder = JSONDecoder()
            let profiles = try? decoder.decode([UserProfile].self, from: existingProfile.data)

            if profiles?.isEmpty ?? true {
                // プロフィールが存在しない場合のみ作成
                let profile = [
                    "id": userId,
                    "display_name": displayName,
                    "created_at": ISO8601DateFormatter().string(from: Date())
                ]

                try await supabase
                    .from("profiles")
                    .insert(profile)
                    .execute()

                logger.info("User profile created successfully for: \(displayName)")
            } else {
                logger.info("Profile already exists for: \(displayName)")
            }
        } catch {
            logger.error("Failed to create user profile: \(error.localizedDescription)")
            // プロフィール作成に失敗してもアカウント作成は成功させる
        }
    }


    // MARK: - Development Auth (DEBUG only)

    #if DEBUG
    /// DEBUGモード用: 指定IDのユーザーとしてログイン
    /// 環境変数:
    ///   DOCO_DEV_AUTH=1 → 有効化（必須）
    ///   DOCO_DEV_USER_ID=<uuid> → 指定ユーザーでログイン（省略時は最新ユーザー）
    func enableDevelopmentAuth() {
        guard ProcessInfo.processInfo.environment["DOCO_DEV_AUTH"] == "1" else {
            logger.info("Development auth skipped (set DOCO_DEV_AUTH=1 to enable)")
            return
        }

        let targetUserId = ProcessInfo.processInfo.environment["DOCO_DEV_USER_ID"]

        Task {
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601

                struct SimpleProfile: Codable {
                    let id: String
                    let display_name: String?
                    let created_at: Date
                }

                let response: Void
                let profileData: Data

                if let targetId = targetUserId, !targetId.isEmpty {
                    // 指定IDのユーザーでログイン
                    let result = try await (await supabase)
                        .from("profiles")
                        .select("id, display_name, created_at")
                        .eq("id", value: targetId.lowercased())
                        .limit(1)
                        .execute()
                    profileData = result.data
                    logger.info("Dev auth: targeting user ID \(maskedId(targetId))")
                } else {
                    // 最新ユーザーでログイン
                    let result = try await (await supabase)
                        .from("profiles")
                        .select("id, display_name, created_at")
                        .order("created_at", ascending: false)
                        .limit(1)
                        .execute()
                    profileData = result.data
                    logger.info("Dev auth: using latest user")
                }

                if let profiles = try? decoder.decode([SimpleProfile].self, from: profileData),
                   let profile = profiles.first {
                    let homeCountry = try? await fetchUserHomeCountry(userId: profile.id)
                    let devUser = AppUser(
                        id: profile.id,
                        email: "dev@localhost.test",
                        createdAt: profile.created_at.ISO8601Format(),
                        homeCountry: homeCountry
                    )
                    await MainActor.run {
                        self.currentUser = devUser
                        self.isAuthenticated = true
                        self.logger.info("Dev auth: logged in as \(profile.display_name ?? "unknown") (\(self.maskedId(profile.id)))")
                    }
                } else {
                    await MainActor.run {
                        self.currentUser = nil
                        self.isAuthenticated = false
                        self.logger.error("Dev auth: user not found")
                    }
                }
            } catch {
                await MainActor.run {
                    self.logger.error("Failed to enable development auth: \(error.localizedDescription)")
                    self.currentUser = nil
                    self.isAuthenticated = false
                }
            }
        }
    }
    #endif

    //###########################################################################
    // MARK: - Helper: Fetch User Home Country
    // Function: fetchUserHomeCountry
    // Overview: Fetch user's home_country from profiles table
    // Processing: Query profiles → Extract home_country → Return country code
    //###########################################################################

    private func fetchUserHomeCountry(userId: String) async throws -> String? {
        let response = try await (await supabase)
            .from("profiles")
            .select("home_country")
            .eq("id", value: userId)
            .single()
            .execute()

        struct HomeCountryResponse: Codable {
            let home_country: String?
        }

        let decoder = JSONDecoder()
        let result = try? decoder.decode(HomeCountryResponse.self, from: response.data)
        return result?.home_country
    }
}
