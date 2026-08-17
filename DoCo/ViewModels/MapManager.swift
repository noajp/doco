//======================================================================
// MARK: - MapManager.swift
// 機能名: 地図管理マネージャー
// 機能概要: 地図の状態、投稿表示ロジック、クラスタリングを管理
// 処理内容: ズームレベルに応じた投稿フィルタリング、衝突回避、透明度制御
//======================================================================

import Foundation
import SwiftUI
import MapKit
import Combine

//###############################################################################
// MARK: - MapManager Class
//###############################################################################

@MainActor
class MapManager: ObservableObject {

    //###########################################################################
    // MARK: - Published Properties
    // 機能概要: SwiftUIビューにバインドされる公開プロパティ
    // 処理内容: @Publishedでビューの自動更新をトリガー
    //###########################################################################

    @Published var region = MKCoordinateRegion(
        center: LandmarkCoordinates.getCurrentLocaleCoordinate(),
        span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
    )

    @Published var posts: [Post] = []

    /// フォロー中のユーザーの投稿だけをマップに表示するフィルタ。
    /// ONにした瞬間にフォローIDを再取得してから絞り込む
    @Published var showFollowingOnly = false {
        didSet {
            if showFollowingOnly {
                Task { await refreshFollowingIds() }
            } else {
                // OFF時は全件表示に戻すのでクラスタを即時再計算
                updateClusters()
            }
        }
    }
    @Published private(set) var followingIds: Set<String> = []

    @Published var adjustedPostPositions: [UUID: CLLocationCoordinate2D] = [:]
    @Published var postOpacities: [UUID: Double] = [:]
    @Published var postClusters: [PostCluster] = []
    @Published var shouldUpdateMapPosition: MapCameraPosition?
    @Published var cameraPosition: MapCameraPosition = .camera(
        MapCamera(
            centerCoordinate: LandmarkCoordinates.getCurrentLocaleCoordinate(),
            distance: 1500,
            heading: 0,
            pitch: 45
        )
    )
    @Published var draftPostCoordinate: CLLocationCoordinate2D?
    @Published var isMapMoving: Bool = false // マップが動いているかどうか
    @Published var isCreatePostViewVisible: Bool = false // 投稿作成ビューが表示されているか
    var hasSetInitialCamera: Bool = false // 初回カメラ位置設定済みか
    @Published var isProgrammaticMove: Bool = false // プログラムによるマップ移動中かどうか

    //###########################################################################
    // MARK: - Private Properties
    // 機能概要: 内部状態管理用のプライベートプロパティ
    // 処理内容: キャッシュ、依存関係、タイマーを保持
    //###########################################################################

    private var lastFetchedRegion: MKCoordinateRegion?
    private var lastFetchedZoomLevel: Double?
    private var didFetchInitial = false

    private let postManager = PostManager.shared
    private var cancellables = Set<AnyCancellable>()
    private var cleanupTimer: Timer?

    //###########################################################################
    // MARK: - Display Mode Configuration
    // 機能概要: ズームレベル別の表示モード定義
    // 処理内容: 距離に応じて5段階のモードを切り替え
    //###########################################################################

    // Display mode thresholds (mapSpan latitudeDelta)
    private let fullSizeThreshold = 0.2        // ~20km - Full size PostPin (text only)
    private let fullSizePhotoThreshold = 0.05   // ~5km - Full size PostPin (with photo)。0.005(~500m)だと文字が読める高度まで拡大しないと内容が見えないというテスターフィードバックで引き上げ
    private let thumbnailLargeThreshold = 0.2  // ~20km - Large thumbnails (70px)
    private let thumbnailSmallThreshold = 0.5  // ~50km - Small thumbnails (50px)
    private let dotThreshold = 1.0             // ~100km - All posts as dots
    private let clusterThreshold = 5.0         // ~500km+ - Clustering

    enum DisplayMode {
        case fullSize       // Full PostPin display with all details
        case thumbnailLarge // Photo posts as large thumbnails (70px)
        case thumbnailSmall // Photo posts as small thumbnails (50px)
        case dot            // All posts as small dots
        case cluster        // Cluster grouping at far zoom
    }

    var currentDisplayMode: DisplayMode {
        let span = region.span.latitudeDelta
        if span <= fullSizeThreshold {
            return .fullSize
        } else if span <= thumbnailLargeThreshold {
            return .thumbnailLarge
        } else if span <= thumbnailSmallThreshold {
            return .thumbnailSmall
        } else if span <= dotThreshold {
            return .dot
        } else {
            return .cluster
        }
    }

    // Get display mode for a specific post based on its content
    func displayMode(for post: Post) -> DisplayMode {
        let span = region.span.latitudeDelta
        let hasImage = hasImageContent(post)

        // Photo posts: full size up to 500m
        // Text-only posts: full size up to 5km
        let threshold = hasImage ? fullSizePhotoThreshold : fullSizeThreshold

        if span <= threshold {
            return .fullSize
        } else if span <= thumbnailLargeThreshold {
            return .thumbnailLarge
        } else if span <= thumbnailSmallThreshold {
            return .thumbnailSmall
        } else if span <= dotThreshold {
            return .dot
        } else {
            return .cluster
        }
    }

    // Legacy compatibility properties
    private var nearDistanceThreshold: Double { fullSizeThreshold }
    private var midDistanceThreshold: Double { thumbnailSmallThreshold }

    //###########################################################################
    // MARK: - Computed Properties
    // 機能概要: 表示モードに応じた投稿フィルタリング
    // 処理内容: nearは全投稿、midは上位60件、farは空配列
    //###########################################################################

    /// フォロー中フィルタの判定本体。状態に依存しない純粋関数として切り出し、
    /// 単体テストから直接検証できるようにしている
    ///
    /// - 自分の投稿は常に含める(一般的なフォロー中フィードの挙動)
    /// - 匿名投稿は投稿者を特定できないため常に除外(自分の匿名投稿も同様)
    static func applyFollowingFilter(
        to posts: [Post],
        showFollowingOnly: Bool,
        followingIds: Set<String>,
        currentUserId: String?
    ) -> [Post] {
        guard showFollowingOnly else { return posts }
        let myId = currentUserId?.lowercased()
        return posts.filter {
            guard !$0.isAnonymous else { return false }
            let author = $0.authorId.lowercased()
            return followingIds.contains(author) || author == myId
        }
    }

    private var filteredPosts: [Post] {
        Self.applyFollowingFilter(
            to: posts,
            showFollowingOnly: showFollowingOnly,
            followingIds: followingIds,
            currentUserId: AuthManager.shared.currentUser?.id
        )
    }

    var visiblePosts: [Post] {
        switch currentDisplayMode {
        case .fullSize:
            // Show all posts at full size
            return filteredPosts

        case .thumbnailLarge, .thumbnailSmall:
            // Show all posts (limited to 100)
            return Array(filteredPosts.prefix(100))

        case .dot:
            // Show limited posts as dots
            return Array(filteredPosts.filter { !$0.isAnonymous }.prefix(30))

        case .cluster:
            // No individual posts, only clusters
            return []
        }
    }

    /// フォロー中ユーザーのIDを再取得（フィルタON時と手動リフレッシュで呼ぶ）
    func refreshFollowingIds() async {
        guard let myId = AuthManager.shared.currentUser?.id else {
            followingIds = []
            return
        }
        let ids = await PostService.shared.getFollowingIds(userId: myId)
        followingIds = Set(ids.map { $0.lowercased() })
        updateClusters()
    }

    // Helper to check if a post has image content
    func hasImageContent(_ post: Post) -> Bool {
        return post.imageData != nil || post.imageUrl != nil
    }

    //###########################################################################
    // MARK: - Initialization
    // 機能名: init
    // 機能概要: MapManagerの初期化
    // 処理内容: タイマー起動、投稿サブスクリプション設定
    //###########################################################################

    init() {
        draftPostCoordinate = nil
        startCleanupTimer()
        setupPostSubscription()
        setupFollowGraphSubscription()
    }

    /// フォロー/アンフォロー直後にフォロー中IDを取り直す。
    /// 無いと、フォローしても「フォロー中」フィルタと青リングが
    /// 次回起動まで更新されない
    private func setupFollowGraphSubscription() {
        NotificationCenter.default.publisher(for: .followGraphDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in await self?.refreshFollowingIds() }
            }
            .store(in: &cancellables)
    }

    deinit {
        cleanupTimer?.invalidate()
    }

    //###########################################################################
    // MARK: - Initial Setup
    //###########################################################################

    // 機能名: setInitialRegionToCurrentLocation
    // 機能概要: ユーザーの現在地を地図の初期表示位置に設定
    // 処理内容: 緯度経度から2km範囲のリージョンを生成し、regionとshouldUpdateMapPositionを更新
    func setInitialRegionToCurrentLocation(_ location: CLLocationCoordinate2D) {
        let initialRegion = MKCoordinateRegion(
            center: location,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )
        self.region = initialRegion
        self.cameraPosition = .region(initialRegion)
        self.shouldUpdateMapPosition = MapCameraPosition.region(initialRegion)
    }

    // 機能名: setupPostSubscription
    // 機能概要: PostManagerの投稿データ変更を監視
    // 処理内容: Combineで投稿更新を受信し、表示モードに応じて位置調整/クラスタリングを実行
    private func setupPostSubscription() {
        postManager.$posts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newPosts in
                guard let self = self else { return }
                self.posts = newPosts

                switch self.currentDisplayMode {
                case .fullSize:
                    self.adjustPostPositions()
                    self.calculatePostOpacities()
                case .thumbnailLarge, .thumbnailSmall, .dot:
                    // No position adjustment needed for smaller representations
                    break
                case .cluster:
                    self.updateClusters()
                }

                self.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    //###########################################################################
    // MARK: - Post Fetching
    // 機能概要: ビューポート内の投稿データ取得
    // 処理内容: キャッシュチェック、境界計算、PostManagerへのデータ要求
    //###########################################################################

    // 機能名: fetchInitialPostsIfNeeded
    // 機能概要: 初回のみ投稿データを取得
    // 処理内容: didFetchInitialフラグで重複取得を防ぎ、fetchPostsInViewportを呼び出し
    func fetchInitialPostsIfNeeded() async {
        guard !didFetchInitial else { return }
        didFetchInitial = true
        await fetchPostsInViewport()
    }

    // 機能名: fetchPostsInViewport
    // 機能概要: 現在の地図表示範囲内の投稿を取得
    // 処理内容: キャッシュチェック→パディング付き境界計算→PostManager経由でDB取得
    func fetchPostsInViewport() async {
        let center = region.center
        let span = region.span

        if shouldSkipFetch(center: center, span: span) {
            return
        }

        let bounds = calculatePaddedBounds(center: center, span: span)

        await postManager.fetchPostsInBounds(
            minLat: bounds.minLat,
            maxLat: bounds.maxLat,
            minLng: bounds.minLng,
            maxLng: bounds.maxLng,
            zoomLevel: span.latitudeDelta
        )

        lastFetchedRegion = region
        lastFetchedZoomLevel = span.latitudeDelta
    }

    // 機能名: shouldSkipFetch
    // 機能概要: 前回取得時と領域が類似している場合はスキップ
    // 処理内容: 中心点の移動距離とズーム変化率が30%未満ならtrueを返す
    private func shouldSkipFetch(center: CLLocationCoordinate2D, span: MKCoordinateSpan) -> Bool {
        guard let lastRegion = lastFetchedRegion,
              let lastZoom = lastFetchedZoomLevel else {
            return false
        }

        let centerDistance = sqrt(
            pow(center.latitude - lastRegion.center.latitude, 2) +
            pow(center.longitude - lastRegion.center.longitude, 2)
        )

        let zoomDiff = abs(span.latitudeDelta - lastZoom) / lastZoom

        return centerDistance < (span.latitudeDelta * 0.3) && zoomDiff < 0.3
    }

    // 機能名: calculatePaddedBounds
    // 機能概要: スムーズなパンのために20%パディングした境界を計算
    // 処理内容: 緯度経度のスパンを1.2倍に拡大し、min/max座標のタプルを返す
    private func calculatePaddedBounds(center: CLLocationCoordinate2D, span: MKCoordinateSpan) -> (minLat: Double, maxLat: Double, minLng: Double, maxLng: Double) {
        let padding = 0.2
        let paddedLatDelta = span.latitudeDelta * (1 + padding)
        let paddedLngDelta = span.longitudeDelta * (1 + padding)

        return (
            minLat: center.latitude - paddedLatDelta / 2,
            maxLat: center.latitude + paddedLatDelta / 2,
            minLng: center.longitude - paddedLngDelta / 2,
            maxLng: center.longitude + paddedLngDelta / 2
        )
    }

    // 機能名: refreshPosts
    // 機能概要: PostManagerから最新の投稿リストを取得
    // 処理内容: PostManager.postsをコピーしobjectWillChangeを発火
    func refreshPosts() {
        posts = postManager.posts
        objectWillChange.send()
    }

    //###########################################################################
    // MARK: - Map Navigation
    // 機能概要: 地図の移動とズーム制御
    // 処理内容: 指定座標へのフォーカス、リージョン更新
    //###########################################################################

    // 機能名: focusOnLocation
    // 機能概要: 指定座標にズームして地図を移動
    // 処理内容: 新しいリージョンを作成し、メインスレッドでshouldUpdateMapPositionを更新
    func focusOnLocation(_ coordinate: CLLocationCoordinate2D, zoomLevel: Double = 0.001) {
        // プログラムによる移動を示すフラグを設定
        isProgrammaticMove = true

        let newRegion = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: zoomLevel, longitudeDelta: zoomLevel)
        )

        self.region = newRegion
        self.cameraPosition = .region(newRegion)

        if Thread.isMainThread {
            self.shouldUpdateMapPosition = MapCameraPosition.region(newRegion)
            self.objectWillChange.send()
        } else {
            DispatchQueue.main.async {
                self.shouldUpdateMapPosition = MapCameraPosition.region(newRegion)
                self.objectWillChange.send()
            }
        }

        // 1秒後にフラグをリセット
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.isProgrammaticMove = false
        }
    }

    // 画面上のオフセット（ピクセル）をマップ座標のオフセットに変換
    func coordinateOffset(verticalPixels: CGFloat, screenHeight: CGFloat) -> CLLocationCoordinate2D {
        // 画面高さに対する割合を計算
        let screenRatio = verticalPixels / screenHeight

        // 現在のマップ表示範囲の緯度差
        let latitudeDelta = region.span.latitudeDelta

        // 画面比率 × 緯度差 = 緯度オフセット
        let latitudeOffset = screenRatio * latitudeDelta

        // 中心座標からオフセット分下にずらした座標を返す
        return CLLocationCoordinate2D(
            latitude: region.center.latitude - latitudeOffset,
            longitude: region.center.longitude
        )
    }

    //###########################################################################
    // MARK: - Post Cleanup
    // 機能概要: 期限切れ投稿の自動削除
    // 処理内容: 5分ごとにタイマーで期限切れをチェックし削除
    //###########################################################################

    // 機能名: startCleanupTimer
    // 機能概要: 5分ごとの期限切れ投稿チェックタイマーを起動
    // 処理内容: Timer.scheduledTimerで300秒間隔でcleanupExpiredPostsを呼び出し
    private func startCleanupTimer() {
        // [weak self] は必須。強参照だとランループがタイマーを、タイマーが
        // クロージャを、クロージャがselfを保持し、MapManagerが永久に解放されない
        // (プレビューやテストで作った分まで生き続けて5分ごとに動き続ける)
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.hideExpiredPosts()
            }
        }
    }

    // 機能名: hideExpiredPosts
    // 機能概要: 期限切れ投稿をマップ上の表示から外す
    //
    // 重要: DBからは削除しない。
    // 以前はここから PostManager.deletePost を呼んでおり、
    //  - 自分の投稿は本当に消えてしまう(仕様はプロフィールに残すこと)
    //  - 他人の投稿にもDELETEを投げ、RLSに弾かれるだけの通信を5分ごとに発生させ、
    //    しかも成功扱いでローカル配列から消していた
    // という二重の問題があった。マップ側の非表示はサーバー問い合わせ時の
    // expires_at フィルタとこのローカル除去で足りる。
    private func hideExpiredPosts() {
        let before = posts.count
        posts.removeAll { $0.isExpired }
        if posts.count != before {
            updateClusters()
        }
    }

    //###########################################################################
    // MARK: - Collision Prevention
    // 機能概要: 近距離モードでの投稿カード衝突回避
    // 処理内容: 重複検出→8方向探索→調整済み位置を保存
    //###########################################################################

    // 機能名: adjustPostPositions
    // 機能概要: 投稿カードが重ならないように位置を調整
    // 処理内容: 作成日時順でソートし、既存投稿と20m以上離れるよう位置を微調整
    func adjustPostPositions() {
        adjustedPostPositions.removeAll()

        guard currentDisplayMode == .fullSize else { return }

        let sortedPosts = posts.sorted { $0.createdAt < $1.createdAt }

        for (index, post) in sortedPosts.enumerated() {
            let originalLocation = post.location
            var adjustedLocation = originalLocation

            for i in 0..<index {
                let existingPost = sortedPosts[i]
                let existingLocation = adjustedPostPositions[existingPost.id] ?? existingPost.location

                let distance = distanceBetweenCoordinates(adjustedLocation, existingLocation)
                let minDistance = minimumCardDistance()

                if distance < minDistance {
                    adjustedLocation = findNonOverlappingPosition(
                        around: originalLocation,
                        avoiding: Array(adjustedPostPositions.values),
                        minDistance: minDistance
                    )
                    break
                }
            }

            adjustedPostPositions[post.id] = adjustedLocation
        }
    }

    // 機能名: minimumCardDistance
    // 機能概要: カード間の最小距離を返す
    // 処理内容: カードサイズ135pxに対応する約20mを返す
    private func minimumCardDistance() -> Double {
        return 20.0
    }

    // 機能名: findNonOverlappingPosition
    // 機能概要: 重複しない位置を8方向から探索
    // 処理内容: 45度ステップで8方向を試し、全て重複なら2倍距離で返す
    private func findNonOverlappingPosition(
        around center: CLLocationCoordinate2D,
        avoiding existingPositions: [CLLocationCoordinate2D],
        minDistance: Double
    ) -> CLLocationCoordinate2D {
        let offsetDistance = minDistance * 1.1
        let angleStep = 45.0

        for angle in stride(from: 0.0, to: 360.0, by: angleStep) {
            let radians = angle * .pi / 180.0
            let offsetCoord = coordinateOffset(
                from: center,
                distance: offsetDistance,
                bearing: radians
            )

            var isValidPosition = true
            for existingPos in existingPositions {
                if distanceBetweenCoordinates(offsetCoord, existingPos) < minDistance {
                    isValidPosition = false
                    break
                }
            }

            if isValidPosition {
                return offsetCoord
            }
        }

        return coordinateOffset(from: center, distance: offsetDistance * 2, bearing: 0)
    }

    // 機能名: coordinateOffset
    // 機能概要: 指定方位・距離だけオフセットした座標を計算
    // 処理内容: 球面三角法で緯度経度をオフセットした新座標を返す
    private func coordinateOffset(
        from coordinate: CLLocationCoordinate2D,
        distance: Double,
        bearing: Double
    ) -> CLLocationCoordinate2D {
        let R = 6378137.0
        let lat1 = coordinate.latitude * .pi / 180
        let lon1 = coordinate.longitude * .pi / 180

        let lat2 = asin(sin(lat1) * cos(distance / R) + cos(lat1) * sin(distance / R) * cos(bearing))
        let lon2 = lon1 + atan2(sin(bearing) * sin(distance / R) * cos(lat1), cos(distance / R) - sin(lat1) * sin(lat2))

        return CLLocationCoordinate2D(
            latitude: lat2 * 180 / .pi,
            longitude: lon2 * 180 / .pi
        )
    }

    // 機能名: getAdjustedPosition
    // 機能概要: 調整済み位置を取得（なければ元の位置）
    // 処理内容: adjustedPostPositions辞書から取得、nilなら元の位置を返す
    func getAdjustedPosition(for postId: UUID, originalLocation: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        return adjustedPostPositions[postId] ?? originalLocation
    }

    //###########################################################################
    // MARK: - Opacity Management
    // 機能概要: 重なり度に応じた透明度制御
    // 処理内容: 50m範囲内の投稿数で0-1.0の透明度を計算
    //###########################################################################

    // 機能名: calculatePostOpacities
    // 機能概要: 全投稿の透明度を計算
    // 処理内容: 各投稿の周囲50m内の重なり数から透明度を算出
    private func calculatePostOpacities() {
        postOpacities.removeAll()

        for post in posts {
            let overlapCount = countOverlappingPosts(around: post.location)
            let opacity = calculateOpacity(overlapCount: overlapCount)
            postOpacities[post.id] = opacity
        }
    }

    // 機能名: countOverlappingPosts
    // 機能概要: 指定位置から50m範囲内の投稿数をカウント
    // 処理内容: filterで50m以内の投稿を抽出し、自分を除いた数を返す
    private func countOverlappingPosts(around location: CLLocationCoordinate2D) -> Int {
        let overlapRadius: Double = 50.0

        return posts.filter { post in
            let distance = distanceBetweenCoordinates(location, post.location)
            return distance <= overlapRadius
        }.count - 1
    }

    // 機能名: calculateOpacity
    // 機能概要: 透明度を返す（常に完全表示）
    // 処理内容: 重なり数に関係なく常に1.0を返す
    private func calculateOpacity(overlapCount: Int) -> Double {
        return 1.0
    }

    // 機能名: getPostOpacity
    // 機能概要: 投稿IDから透明度を取得
    // 処理内容: postOpacities辞書から取得、なければ1.0を返す
    func getPostOpacity(for postId: UUID) -> Double {
        return postOpacities[postId] ?? 1.0
    }

    //###########################################################################
    // MARK: - Clustering
    // 機能概要: 遠距離モードでの投稿クラスタリング
    // 処理内容: グリッドベースでグルーピングし、PostCluster配列を生成
    //###########################################################################

    // 機能名: updateClusters
    // 機能概要: 投稿をグリッドベースでクラスタリング
    // 処理内容: ズームレベルに応じたグリッドサイズで投稿をグループ化
    func updateClusters() {
        guard currentDisplayMode == .cluster else {
            postClusters = []
            return
        }

        let currentSpan = region.span.latitudeDelta
        let gridSize = max(0.05, currentSpan * 0.3)

        var grid: [String: [Post]] = [:]

        for post in filteredPosts {
            let gridLat = Int(post.location.latitude / gridSize)
            let gridLng = Int(post.location.longitude / gridSize)
            let gridKey = "\(gridLat),\(gridLng)"

            grid[gridKey, default: []].append(post)
        }

        postClusters = grid.values.map { PostCluster(posts: $0) }
    }

    //###########################################################################
    // MARK: - Helper Functions
    // 機能概要: 共通のユーティリティ関数
    // 処理内容: 距離計算などの汎用処理
    //###########################################################################

    // 機能名: distanceBetweenCoordinates
    // 機能概要: 2点間の距離をメートルで計算
    // 処理内容: CLLocationのdistanceメソッドを使用
    private func distanceBetweenCoordinates(_ coord1: CLLocationCoordinate2D, _ coord2: CLLocationCoordinate2D) -> Double {
        let location1 = CLLocation(latitude: coord1.latitude, longitude: coord1.longitude)
        let location2 = CLLocation(latitude: coord2.latitude, longitude: coord2.longitude)
        return location1.distance(from: location2)
    }
}
