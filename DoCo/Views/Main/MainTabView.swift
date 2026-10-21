import SwiftUI
import MapKit
import CoreLocation
import Supabase

struct MainTabView: View {
    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var postManager: PostManager
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var blockService: BlockService
    @EnvironmentObject var notificationService: NotificationService
    @StateObject private var mapManager = MapManager()
    @StateObject private var locationManager = MapLocationService()
    // 投稿UIは送信前に閉じるため、失敗通知はViewの外で保持・表示する
    @ObservedObject private var postSubmission = PostSubmissionManager.shared
    @State private var showingCreatePost = false
    @State private var showingAuth = false
    @State private var showingProfile = false
    @State private var shouldMoveToCurrentLocation = false
    @State private var notificationObservers: [NSObjectProtocol] = []
    @State private var shouldShowPostAfterDelay = false
    @State private var tappedLocation: CLLocationCoordinate2D?
    @State private var vTipPoint: CGPoint = CGPoint.zero
    @State private var hasSetInitialLocation = false
    @State private var showingSearch = false
    /// 期限切れの自分の投稿への通知をタップしたときに開くマイマップ
    @State private var myMapRoute: MyMapRoute?
    @State private var selectedUserIdForProfile: String?
    @State private var showingUserProfile = false
    @State private var selectedTab: TabType = .post
    @State private var searchDetent: PresentationDetent = .height(120)
    @State private var isResettingTab = false
    @State private var showingLocationAlert = false
    // タブバーのフィルタ(二本線)パネルの開閉
    @State private var showingFilterPanel = false
    // タブバーのプロフィールボタンに出す自分のアバターURL(未設定ならnil)
    @State private var ownAvatarUrl: String?
    // プッシュ通知タップからの遷移
    @ObservedObject private var pushService = PushNotificationService.shared

    // カスタムデザイン用の色定義
    private let customBlack = MinimalDesign.Colors.background

    // MARK: - Body

    var body: some View {
        mainContent
        .alert("Location Services", isPresented: $showingLocationAlert) {
            Button("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please enable location services to use this feature.")
        }
        .fullScreenCover(isPresented: $showingUserProfile) {
            if let userId = selectedUserIdForProfile {
                UserProfileView(
                    userName: "User",
                    userId: userId,
                    isPresented: $showingUserProfile,
                    // 他人のプロフィールでも自分のプロフィールと同じく、
                    // 投稿タップでその場所のマップへ飛ぶ
                    onNavigateToPost: { post in
                        showingUserProfile = false
                        mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showingProfile)
        .fullScreenCover(item: $myMapRoute) { route in
            NavigationStack {
                MyMapView(posts: route.posts, focus: route.focus)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button { myMapRoute = nil } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            .accessibilityLabel("Close")
                        }
                    }
            }
        }
        .sheet(isPresented: $showingSearch) {
            SearchPopupView(
                isPresented: $showingSearch,
                selectedUserIdForProfile: $selectedUserIdForProfile
            )
            .presentationDetents([.height(120), .medium, .large], selection: $searchDetent)
            // インジケータはシート内に自前描画する(システムのものはデテントに
            // よって余白の取り方が変わり、検索欄の位置がズレて見えるため)
            .presentationDragIndicator(.hidden)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .presentationCornerRadius(20)
            // Opaque dark sheet so the white search UI stays readable over the map.
            // Without this the sheet used the system default background (light in light
            // mode / opaque at .large), making the white text vanish. colorScheme(.dark)
            // is required so the text field's default-colored input also renders light.
            .presentationBackground(SearchPopupView.sheetBackground)
            .scrollContentBackground(.hidden)
            .colorScheme(.dark)
        }
        .onChange(of: showingSearch) { _, isShowing in
            if !isShowing && selectedTab == .search {
                selectedTab = .post
            }
        }
        .onChange(of: showingCreatePost) { _, _ in
            // 投稿UIの開閉でMapが再評価されるタイミングに合わせ、表示中の
            // 位置をBindingへ固定（開いている間のパンも閉じたとき保持される）
            mapManager.cameraPosition = .region(mapManager.region)
        }
        .fullScreenCover(isPresented: $showingAuth) {
            SignInView()
        }
        // pendingProfileSetupSession の復帰は SignInView が SignUpFlowView で扱う。
        // ここにあった AppleSignUpProfileSetupView の提示は、プロフィール作成後に
        // validateSession() を再実行して失敗すると無言でサインアウトする旧実装
        // (審査指摘 2.1(a) の原因) を使っていたため撤去した。
        .onChange(of: selectedUserIdForProfile) { _, newValue in
            SecureLogger.shared.info("selectedUserIdForProfile changed to: \(newValue ?? "nil")")
            if newValue != nil {
                SecureLogger.shared.info("Opening user profile for: \(newValue!)")
                if showingProfile {
                    SecureLogger.shared.info("Dismissing profile overlay before showing user profile")
                    showingProfile = false
                }
                if showingSearch {
                    SecureLogger.shared.info("Dismissing search overlay before showing user profile")
                    showingSearch = false
                }
                showingUserProfile = true
            }
        }
        .onChange(of: showingUserProfile) { _, isShowing in
            if !isShowing {
                SecureLogger.shared.info("UserProfile dismissed, resetting selectedUserIdForProfile")
                selectedUserIdForProfile = nil
            }
        }
        .onChange(of: showingProfile) { _, isShowing in
            // プロフィール画面でアバターを変更した可能性があるため閉じたら再取得
            if !isShowing {
                Task { await loadOwnAvatar() }
            }
        }
        // プロフィール(フォロー一覧経由など、コールバックを渡せない深い階層を含む)
        // からの投稿タップ。オーバーレイを畳んでマップをその場所へ寄せる
        .onReceive(NotificationCenter.default.publisher(for: .navigateToPostOnMap)) { note in
            guard let post = note.userInfo?[Notification.navigateToPostKey] as? Post else { return }
            showingProfile = false
            showingUserProfile = false
            showingSearch = false
            mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
        }
        // MARK: - Push notification tap routing
        .onChange(of: pushService.pendingRoute) { _, route in
            guard let route else { return }
            handlePushRoute(route)
            pushService.pendingRoute = nil
        }
        .onAppear {
            // コールドローンチで通知をタップした場合、MainTabViewが載る前に
            // pendingRouteが埋まっている。onChangeは「設定済みの値」では発火
            // しないため、ここで取りこぼしを回収しないと通知タップが無反応になる
            if let route = pushService.pendingRoute {
                handlePushRoute(route)
                pushService.pendingRoute = nil
            }
        }
        .onChange(of: authManager.isAuthenticated) { _, isAuthenticated in
            if !isAuthenticated {
                self.showingCreatePost = false
                self.showingProfile = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    showingAuth = true
                }
            } else {
                self.showingAuth = false
            }
        }
        .onAppear {
            Task { await blockService.loadBlockedUsers() }
            Task { await notificationService.loadUnreadCount() }
            Task { await loadOwnAvatar() }
            // プッシュ通知: 初回は許可ダイアログ、以降は静かに再登録
            Task {
                if authManager.isAuthenticated {
                    await pushService.requestAuthorizationAndRegister()
                }
            }
            // 青枠(友達ピン)判定のためフィルタ未使用時もフォローIDを読み込む
            Task { await mapManager.refreshFollowingIds() }
            locationManager.startLocationServices()

            #if DEBUG
            authManager.enableDevelopmentAuth()
            Task { @MainActor in
                await mapManager.fetchInitialPostsIfNeeded()
            }
            #else
            Task { @MainActor in
                if !authManager.isAuthenticated {
                    showingAuth = true
                } else {
                    await mapManager.fetchInitialPostsIfNeeded()
                    if let homeCountryCode = authManager.currentUser?.homeCountry,
                       let country = CountryData.country(for: homeCountryCode) {
                        SecureLogger.shared.info("Initial location set to home country landmark: \(country.landmarkName)")
                        mapManager.focusOnLocation(country.coordinate, zoomLevel: 0.005)
                        hasSetInitialLocation = true
                    }
                }
            }
            #endif
        }
        .onChange(of: locationManager.location) { _, newLocation in
            if !hasSetInitialLocation, let location = newLocation?.coordinate {
                mapManager.setInitialRegionToCurrentLocation(location)
                hasSetInitialLocation = true
                SecureLogger.shared.info("Initial location set to user's current location")
            }
        }
        .onChange(of: authManager.isAuthenticated) { _, authed in
            if authed && !hasSetInitialLocation {
                Task { @MainActor in
                    await mapManager.fetchInitialPostsIfNeeded()
                    if let homeCountryCode = authManager.currentUser?.homeCountry,
                       let country = CountryData.country(for: homeCountryCode) {
                        SecureLogger.shared.info("Moving to home country landmark: \(country.landmarkName) in \(country.name)")
                        mapManager.focusOnLocation(country.coordinate, zoomLevel: 0.005)
                        hasSetInitialLocation = true
                    }
                }
            }
        }
        .onDisappear {
            for observer in notificationObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            notificationObservers.removeAll()
        }
    }

    // MARK: - Map View

    private var mapView: some View {
        MapContentView(
            mapManager: mapManager,
            locationManager: locationManager,
            postManager: postManager,
            authManager: authManager,
            showingCreatePost: $showingCreatePost,
            shouldMoveToCurrentLocation: $shouldMoveToCurrentLocation,
            tappedLocation: $tappedLocation,
            vTipPoint: .constant(CGPoint.zero),
            hideAnnotations: showingSearch
        )
        .environmentObject(appSettings)
        .ignoresSafeArea(.all)
    }

    private func followFilterSegment(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(isActive ? .black : .white.opacity(0.7))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isActive ? Color.white : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Main Content (custom compact tab bar; all iOS versions)
    // ネイティブTabViewはバーの高さ変更や任意ボタンの追加ができないため、
    // 細身のカスタムバーに統一（フィルタ二本線ボタン内蔵、使用中は太くなる）

    private var mainContent: some View {
        ZStack {
            mapView

            VStack {
                Spacer()
                compactTabBar
                    .padding(.bottom, 6)
            }

            overlayViews
        }
        .ignoresSafeArea(.keyboard)
    }

    // MARK: - Compact Tab Bar

    /// タブバー由来の機能を使用中か（使用中はバーを少し太くする）
    private var isBarEngaged: Bool {
        showingFilterPanel || showingCreatePost || showingSearch || showingProfile
    }

    /// バー本体の高さ（通常は細く、機能使用中は少し太く）
    private var barHeight: CGFloat { isBarEngaged ? 50 : 40 }

    // プロフィール画面のツールバーピル（iOS 26ネイティブのグルーピング）と
    // 同じ造形: 小さめアイコン・タイトな間隔・ガラスのカプセル+薄い縁取り。
    // ネイティブのToolbarItemそのものは高さ固定でバー内フィルタ展開が
    // できないため、見た目だけを忠実に再現したカスタム実装にしている
    private var compactTabBar: some View {
        VStack(spacing: 0) {
            // フィルタパネル: 二本線ボタンで開閉し、バーの中で選択する
            if showingFilterPanel {
                HStack(spacing: 0) {
                    followFilterSegment(title: "すべて", isActive: !mapManager.showFollowingOnly) {
                        mapManager.showFollowingOnly = false
                        withAnimation(.easeInOut(duration: 0.2)) { showingFilterPanel = false }
                    }
                    followFilterSegment(title: "フォロー中", isActive: mapManager.showFollowingOnly) {
                        mapManager.showFollowingOnly = true
                        withAnimation(.easeInOut(duration: 0.2)) { showingFilterPanel = false }
                    }
                }
                .padding(.top, 8)
                .padding(.horizontal, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            HStack(spacing: 0) {
                tabBarButton(isActive: showingFilterPanel || mapManager.showFollowingOnly) {
                    withAnimation(.easeInOut(duration: 0.2)) { showingFilterPanel.toggle() }
                } label: {
                    filterGlyph
                }

                tabBarButton(isActive: showingCreatePost) {
                    if showingFilterPanel {
                        withAnimation(.easeInOut(duration: 0.2)) { showingFilterPanel = false }
                    }
                    handleTabSelection(.post)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                }

                tabBarButton(isActive: false) {
                    handleTabSelection(.location)
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 14, weight: .medium))
                }

                tabBarButton(isActive: showingSearch) {
                    handleTabSelection(.search)
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                }

                // プロフィール(一番右)。写真設定時はアバターに置き換わる
                tabBarButton(isActive: showingProfile) {
                    handleTabSelection(.profile)
                } label: {
                    profileTabIcon
                }
            }
            .frame(height: barHeight)
            .padding(.horizontal, 8)
        }
        .modifier(TabBarGlass())
        .animation(.easeInOut(duration: 0.2), value: isBarEngaged)
    }

    private func tabBarButton<Label: View>(
        isActive: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .foregroundColor(isActive ? .white : .white.opacity(0.8))
                .frame(width: 44)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    /// プロフィールタブのアイコン: アバター写真があれば丸写真、無ければ人型
    private var profileTabIcon: some View {
        Group {
            if let urlString = ownAvatarUrl, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                }
                .frame(width: 24, height: 24)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 14, weight: .medium))
            }
        }
    }

    //###########################################################################
    // MARK: - Push Route Handling
    // Overview: フォロー系はそのユーザーのプロフィール、投稿系は投稿詳細へ
    //###########################################################################

    private func handlePushRoute(_ route: PushNotificationService.Route) {
        SecureLogger.shared.info("handlePushRoute: \(route)")
        // 通知から来たときは他のオーバーレイを畳んでから遷移する
        showingSearch = false
        showingCreatePost = false

        switch route {
        case .profile(let userId):
            showingProfile = false
            selectedUserIdForProfile = userId   // onChangeでプロフィールが開く

        case .post(let postId):
            // 他人のプロフィールを開いたままだとマイマップのカバーを重ねられない。
            // .profile 側は onChange で開き直すので、ここ(.post)だけで閉じる
            showingUserProfile = false
            Task {
                guard let post = await PostService.shared.fetchPost(id: postId) else {
                    SecureLogger.shared.warning("Push route: post not found (deleted or expired)")
                    return
                }
                // 期限切れの投稿は公開マップにピンが無い。読めるのは作者本人だけ
                // (RLS)なので、マイマップでその投稿を開く
                // 端末時計とサーバーの now() はずれ得るので、自分の投稿であることを
                // 一覧で確かめてからマイマップへ回す
                if post.isExpired {
                    let ownPosts = await PostService.shared.fetchOwnPosts()
                    if ownPosts.contains(where: { $0.id == post.id }) {
                        myMapRoute = MyMapRoute(posts: ownPosts, focus: post)
                        return
                    }
                }
                // 投稿の場所へマップを寄せる(投稿カードはピンとして出る)
                mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
            }
        }
    }

    /// タブバー用に自分のアバターURLを取得(未設定・未ログインならnil)
    private func loadOwnAvatar() async {
        guard let userId = authManager.currentUser?.id else {
            ownAvatarUrl = nil
            return
        }
        struct AvatarRow: Decodable { let avatar_url: String? }
        do {
            let result = try await supabase
                .from("profiles")
                .select("avatar_url")
                .eq("id", value: userId.lowercased())
                .limit(1)
                .execute()
            let rows = try JSONDecoder().decode([AvatarRow].self, from: result.data)
            ownAvatarUrl = rows.first?.avatar_url
        } catch {
            SecureLogger.shared.error("Failed to load own avatar for tab bar: \(error.localizedDescription)")
        }
    }

    /// フィルタボタンの「二本線」グリフ(状態によらず常に二本線)
    private var filterGlyph: some View {
        VStack(spacing: 3.5) {
            Capsule().frame(width: 15, height: 1.8)
            Capsule().frame(width: 9, height: 1.8)
        }
    }


    // MARK: - Overlay Views

    @ViewBuilder
    private var overlayViews: some View {
        // Profile overlay with slide-in transition from right
        if showingProfile {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showingProfile = false
                    }
                }

            NavigationStack {
                TabBarProfileView(
                    selectedUserIdForProfile: $selectedUserIdForProfile,
                    onNavigateToPost: { post in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            showingProfile = false
                        }
                        mapManager.focusOnLocation(post.location, zoomLevel: 0.005)
                    },
                    // 戻るボタンはネイティブのToolbarItem(leading)として
                    // TabBarProfileView側で表示する。右上ピルと位置・径が揃い、
                    // プッシュ時は自動で消える(旧オーバーレイ方式はプッシュ後も
                    // 残留する不具合があった)
                    onBack: {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            showingProfile = false
                        }
                    }
                )
                    .navigationBarTitleDisplayMode(.inline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.move(edge: .trailing))
            .zIndex(100)
        }

        // Create Post overlay
        if showingCreatePost {
            CreatePostView(
                isPresented: $showingCreatePost,
                mapManager: mapManager,
                initialLocation: tappedLocation
            )
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.3), value: showingCreatePost)
        }

        // 投稿失敗トースト: CreatePostViewは送信前に閉じるため、
        // 失敗はここ（常に生きているトップレベル）で表示・再試行させる
        if postSubmission.failedPost != nil {
            postFailureToast
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(200)
        }

    }

    // MARK: - Post Failure Toast

    private var postFailureToast: some View {
        VStack {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(MinimalDesign.Colors.accentRed)

                VStack(alignment: .leading, spacing: 2) {
                    Text("投稿に失敗しました")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(MinimalDesign.Colors.text)
                    if !postSubmission.failureMessage.isEmpty {
                        Text(postSubmission.failureMessage)
                            .font(.system(size: 12))
                            .foregroundColor(MinimalDesign.Colors.textSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        postSubmission.retry()
                    }
                }) {
                    if postSubmission.isSubmitting {
                        ProgressView()
                            .tint(MinimalDesign.Colors.text)
                    } else {
                        Text("再試行")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(MinimalDesign.Colors.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.15), in: Capsule())
                    }
                }
                .disabled(postSubmission.isSubmitting)

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        postSubmission.dismissFailure()
                    }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(MinimalDesign.Colors.textSecondary)
                        .frame(width: 28, height: 28)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(MinimalDesign.Colors.secondaryBackground, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()
        }
        .animation(.easeInOut(duration: 0.3), value: postSubmission.failedPost == nil)
    }

    // MARK: - Tab Selection Handler

    private func handleTabSelection(_ tab: TabType) {
        selectedTab = tab
        switch tab {
        case .search:
            SecureLogger.shared.info("Search button tapped in tab bar")
            if showingCreatePost { showingCreatePost = false }
            searchDetent = .height(120)
            if authManager.isAuthenticated {
                showingSearch = true
            } else {
                showingAuth = true
            }

        case .post:
            SecureLogger.shared.info("Post button tapped in tab bar")
            if authManager.isAuthenticated {
                if showingCreatePost {
                    showingCreatePost = false
                } else {
                    // 現在の表示位置をカメラBindingに固定してから投稿UIを開く。
                    // Bindingには focusOnLocation が最後に設定した古い地点が残って
                    // いることがあり（ユーザーのパンはBindingに自動反映されない）、
                    // 投稿UI表示でMapが再評価された瞬間に古い地点へ巻き戻るため。
                    // region は onMapCameraChange(continuous) が常に維持している
                    // 正常値なので、無効なカメラを書き込む危険もない。
                    mapManager.cameraPosition = .region(mapManager.region)
                    tappedLocation = mapManager.region.center
                    showingCreatePost = true
                }
            } else {
                showingAuth = true
            }

        case .location:
            SecureLogger.shared.info("Location button tapped in tab bar")
            if showingCreatePost { showingCreatePost = false }
            switch locationManager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                locationManager.startLocationServices()
                if let currentLocation = locationManager.location?.coordinate {
                    mapManager.focusOnLocation(currentLocation, zoomLevel: 0.0008)
                }
            case .notDetermined:
                // まだ一度もOSの許可ダイアログを出していない状態。ここで「設定で
                // 有効にして」アラートを出すと、設定アプリにDoCoの位置情報項目が
                // まだ存在せずユーザーが詰む（TestFlightで実際に発生）。まずOSの
                // 許可ダイアログを出す。許可されればdelegate経由で自動的に
                // startLocationServices()が走る。
                locationManager.requestLocation()
            default:
                // .denied / .restricted のみ設定アプリへ誘導
                showingLocationAlert = true
            }

        case .profile:
            SecureLogger.shared.info("Profile button tapped in tab bar")
            if showingCreatePost { showingCreatePost = false }
            if authManager.isAuthenticated {
                showingProfile = true
            } else {
                showingAuth = true
            }
        }
    }
}

// MARK: - Security Methods

extension MainTabView {
    private func checkLocationPermission() {
        let locationManager = CLLocationManager()
        let status = locationManager.authorizationStatus

        switch status {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            break
        case .authorizedWhenInUse, .authorizedAlways:
            break
        @unknown default:
            break
        }
    }

    private func checkAppVersionSecurity() {
        guard let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            SecureLogger.shared.securityEvent("Unable to determine app version")
            return
        }

        let minimumVersion = "1.0.0"

        if !isVersionSupported(current: currentVersion, minimum: minimumVersion) {
            authManager.reportSecurityEvent(
                "outdated_app_version",
                severity: .high,
                details: [
                    "current_version": currentVersion,
                    "minimum_version": minimumVersion
                ]
            )
        }
    }

    private func isVersionSupported(current: String, minimum: String) -> Bool {
        let currentComponents = current.split(separator: ".").compactMap { Int($0) }
        let minimumComponents = minimum.split(separator: ".").compactMap { Int($0) }

        for i in 0..<max(currentComponents.count, minimumComponents.count) {
            let currentValue = i < currentComponents.count ? currentComponents[i] : 0
            let minimumValue = i < minimumComponents.count ? minimumComponents[i] : 0

            if currentValue > minimumValue {
                return true
            } else if currentValue < minimumValue {
                return false
            }
        }

        return true
    }
}

// MARK: - Tab Bar Glass Container
/// iOS 26では本物のLiquid Glass(.glassEffect)、それ未満はすりガラスで代替。
/// プロフィール画面のネイティブツールバーピルと同じ素材感になる
private struct TabBarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // 薄い黒ティント: 白い投稿カードの上でも白アイコンが読めるように
            // しつつ、Liquid Glassの透明感・屈折は保つ
            // Clearバリアント: Regularの白いフロスト(白濁)を避け、
            // プロフィール右上のピンと同等の「素通し」感にする
            content
                .glassEffect(.clear.interactive(), in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.75))
                .environment(\.colorScheme, .dark)
        }
    }
}

#Preview {
    MainTabView()
}
