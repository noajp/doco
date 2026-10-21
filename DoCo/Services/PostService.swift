//======================================================================
// MARK: - PostService.swift
// Purpose: Post-related database operations
// Path: DoCo/Services/PostService.swift
//======================================================================

import Foundation
import Supabase
import CoreLocation
import Combine

//###########################################################################
// MARK: - Post Service
// Function: PostService
// Overview: Handles all post-related database operations (CRUD)
// Processing: Fetch → Create → Update → Delete posts from Supabase
//###########################################################################

@MainActor
class PostService: ObservableObject {
    static let shared = PostService()

    // MARK: - Dependencies
    private let supabaseClient: SupabaseClient
    private let secureLogger = SecureLogger.shared

    // MARK: - Published Properties
    @Published var posts: [Post] = []
    @Published var isLoading = false
    @Published var error: String?

    private init() {
        supabaseClient = SupabaseManager.shared.syncClient
    }

    /// ユーザーIDをログ用にマスク（先頭8文字のみ表示）
    private func maskedId(_ id: String) -> String {
        if id.count > 8 { return "\(id.prefix(8))..." }
        return id
    }

    /// Filter out posts from private accounts that the current user doesn't follow
    private func filterPrivateAccountPosts(_ posts: [Post], privateUserIds: Set<String>) async -> [Post] {
        guard let currentUserId = AuthManager.shared.currentUser?.id else { return posts }
        let currentUserIdLower = currentUserId.lowercased()

        // If no private users, no filtering needed
        guard !privateUserIds.isEmpty else { return posts }

        // Only fetch following IDs if there are private users that aren't us
        let nonSelfPrivateIds = privateUserIds.filter { $0 != currentUserIdLower }
        guard !nonSelfPrivateIds.isEmpty else { return posts }

        let followingIds = await getFollowingIds(userId: currentUserId)

        return applyPrivateAccountFilter(
            posts,
            privateUserIds: privateUserIds,
            currentUserIdLower: currentUserIdLower,
            followingIds: followingIds
        )
    }

    /// Pure filtering rule extracted from `filterPrivateAccountPosts` so it can be unit-tested
    /// without the network round-trip that fetches `followingIds`. `internal` for @testable.
    /// Rule: keep anonymous posts, own posts, and posts from non-private authors; keep a
    /// private author's posts only when the viewer follows them.
    func applyPrivateAccountFilter(
        _ posts: [Post],
        privateUserIds: Set<String>,
        currentUserIdLower: String,
        followingIds: Set<String>
    ) -> [Post] {
        return posts.filter { post in
            // Anonymous posts: use userId from post model which is "anonymous" — always allow
            if post.isAnonymous { return true }
            let authorIdLower = post.authorId.lowercased()
            // Allow own posts
            if authorIdLower == currentUserIdLower { return true }
            // If author is not private, allow
            if !privateUserIds.contains(authorIdLower) { return true }
            // If author is private, only allow if following
            return followingIds.contains(authorIdLower)
        }
    }

    // internal: MapManagerのフォロー中フィルタでも使用する
    func getFollowingIds(userId: String) async -> Set<String> {
        do {
            let response = try await supabaseClient
                .from("follows")
                .select("following_id")
                .eq("follower_id", value: userId.lowercased())
                .eq("status", value: "accepted")
                .execute()

            struct FollowRow: Decodable { let following_id: String }
            let rows = try JSONDecoder().decode([FollowRow].self, from: response.data)
            return Set(rows.map { $0.following_id.lowercased() })
        } catch {
            secureLogger.error("Failed to fetch following ids: \(error.localizedDescription)")
            return []
        }
    }

    //###########################################################################
    // MARK: - Single Post Fetch
    // Function: fetchPost
    // Overview: 通知タップからの遷移用に、投稿1件を取得する
    // Processing: posts_feed を id で引く(匿名投稿は投稿者がマスクされたまま返る)
    //###########################################################################

    func fetchPost(id: String) async -> Post? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        do {
            let response = try await supabaseClient
                .from("posts_feed")
                .select("id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at,display_name,avatar_url,userid")
                .eq("id", value: uuid.uuidString)
                .limit(1)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            struct Row: Decodable {
                let id: UUID
                let user_id: UUID
                let content: String
                let image_url: String?
                let location_name: String?
                let latitude: Double
                let longitude: Double
                let is_public: Bool?
                let is_anonymous: Bool?
                let created_at: Date
                let expires_at: Date?
                let display_name: String?
                let avatar_url: String?
                let userid: String?
            }

            guard let row = try decoder.decode([Row].self, from: response.data).first else {
                return nil
            }

            let isAnonymous = row.is_anonymous ?? false
            return Post(
                id: row.id,
                createdAt: row.created_at,
                expiresAt: row.expires_at,
                location: CLLocationCoordinate2D(latitude: row.latitude, longitude: row.longitude),
                locationName: row.location_name,
                imageData: nil,
                imageUrl: row.image_url,
                text: row.content,
                authorName: isAnonymous ? "匿名ユーザー" : (row.display_name ?? "Unknown User"),
                authorId: isAnonymous ? "anonymous" : row.user_id.uuidString,
                authorUserId: isAnonymous ? nil : row.userid,
                isPublic: row.is_public ?? true,
                isAnonymous: isAnonymous,
                authorAvatarUrl: isAnonymous ? nil : row.avatar_url
            )
        } catch {
            secureLogger.error("Failed to fetch post for notification: \(error.localizedDescription)")
            return nil
        }
    }

    /// Defense-in-depth: drop posts authored by users the current user has blocked.
    /// Production RLS already hides blocked authors' posts (the posts SELECT policy has a
    /// NOT EXISTS user_blocks clause), but filtering client-side guarantees blocking holds
    /// even if that RLS policy ever regresses or a non-Supabase data path is added — and it
    /// mirrors the block filter already applied in SearchViewModel.
    /// NOTE: `blockedUserIds` are stored lowercase (Postgres uuid text), whereas
    /// `post.authorId` is an uppercase Swift `UUID.uuidString`; both sides are lowercased
    /// so the comparison actually matches. Anonymous posts (authorId == "anonymous") are
    /// never treated as blocked.
    // `internal` (not `private`) so the block-filter rule can be unit-tested via @testable.
    func filterBlockedPosts(_ posts: [Post]) -> [Post] {
        let blockedIds = BlockService.shared.blockedUserIds
        guard !blockedIds.isEmpty else { return posts }
        return posts.filter { post in
            if post.isAnonymous { return true }
            return !blockedIds.contains(post.authorId.lowercased())
        }
    }

    //###########################################################################
    // MARK: - Fetch Operations
    // Function: fetchUserPosts
    // Overview: Fetch all posts for a specific user
    // Processing: Validate UUID → Query Supabase → Decode → Map to Post model
    //###########################################################################

    func fetchUserPosts(userId: String) async -> [Post] {
        secureLogger.info("Fetching posts for user: \(maskedId(userId))")

        do {
            guard let userUUID = UUID(uuidString: userId) else {
                secureLogger.warning("Invalid user ID format: \(userId)")
                return []
            }

            // Read from the redacting `posts_feed` view (flat author columns) instead of
            // joining `profiles` directly: the view blanks the author identity for
            // is_anonymous posts so the real user_id / profile never reaches the client.
            let selectColumns = "id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at,display_name,avatar_url,userid,is_private"

            let response = try await supabaseClient
                .from("posts_feed")
                .select(selectColumns)
                .eq("user_id", value: userUUID.uuidString)
                .order("created_at", ascending: false)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            struct PostWithProfile: Decodable {
                let id: UUID
                let user_id: UUID
                let content: String
                let image_url: String?
                let location_name: String?
                let latitude: Double
                let longitude: Double
                let is_public: Bool?
                let is_anonymous: Bool?
                let created_at: Date
                let expires_at: Date?
                // Flat author columns from posts_feed (NULL for anonymous posts).
                let display_name: String?
                let avatar_url: String?
                let userid: String?
                let is_private: Bool?
            }

            let postsWithProfiles = try decoder.decode([PostWithProfile].self, from: response.data)

            // Check if this user's account is private
            let currentUserId = AuthManager.shared.currentUser?.id ?? ""
            let isTargetPrivate = postsWithProfiles.first?.is_private == true
            let isOwnProfile = userId.lowercased() == currentUserId.lowercased()

            if isTargetPrivate && !isOwnProfile {
                let followingIds = await getFollowingIds(userId: currentUserId)
                if !followingIds.contains(userId.lowercased()) {
                    secureLogger.info("User \(maskedId(userId)) is private and not followed, returning empty")
                    return []
                }
            }

            let posts = postsWithProfiles.map { dbPost in
                let name: String
                let avatar: String?
                let userid: String?
                if dbPost.is_anonymous ?? false {
                    name = "匿名ユーザー"
                    avatar = nil
                    userid = nil
                } else if let displayName = dbPost.display_name {
                    name = displayName
                    avatar = dbPost.avatar_url
                    userid = dbPost.userid
                } else {
                    name = "ユーザー"
                    avatar = nil
                    userid = nil
                }
                return Post(
                    id: dbPost.id,
                    createdAt: dbPost.created_at,
                    expiresAt: dbPost.expires_at,
                    location: CLLocationCoordinate2D(
                        latitude: dbPost.latitude,
                        longitude: dbPost.longitude
                    ),
                    locationName: dbPost.location_name,
                    imageData: nil,
                    imageUrl: dbPost.image_url,
                    text: dbPost.content,
                    authorName: name,
                    authorId: (dbPost.is_anonymous ?? false) ? "anonymous" : dbPost.user_id.uuidString,
                    authorUserId: userid,
                    isPublic: dbPost.is_public ?? true,
                    isAnonymous: dbPost.is_anonymous ?? false,
                    authorAvatarUrl: avatar
                )
            }

            secureLogger.info("Successfully fetched \(posts.count) posts for user \(maskedId(userId))")
            return filterBlockedPosts(posts)

        } catch {
            let nsError = error as NSError
            secureLogger.error("Failed to fetch user posts: \(nsError.localizedDescription)")
            return []
        }
    }

    //###########################################################################
    // MARK: - Own Posts
    // Function: fetchOwnPosts
    // Overview: Every post the signed-in user has made, for their own profile and
    //           My Map — expired ones and their anonymous ones included
    // Processing: posts_feed for named posts (author columns) + the author's own
    //             anonymous rows from posts, which posts_feed masks so they can't
    //             be matched by user_id. RLS lets only the author read those rows.
    //###########################################################################

    func fetchOwnPosts() async -> [Post] {
        guard let ownId = AuthManager.shared.currentUser?.id else { return [] }
        async let named = fetchUserPosts(userId: ownId)
        async let anonymous = fetchOwnAnonymousPosts(ownId: ownId)
        return (await named + anonymous).sorted { $0.createdAt > $1.createdAt }
    }

    private func fetchOwnAnonymousPosts(ownId: String) async -> [Post] {
        guard let ownUUID = UUID(uuidString: ownId) else { return [] }
        do {
            let response = try await supabaseClient
                .from("posts")
                .select("id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at")
                .eq("user_id", value: ownUUID.uuidString)
                .eq("is_anonymous", value: true)
                .execute()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            struct Row: Decodable {
                let id: UUID
                let content: String?   // nullable column; one NULL must not drop the batch
                let image_url: String?
                let location_name: String?
                let latitude: Double
                let longitude: Double
                let is_public: Bool?
                let created_at: Date
                let expires_at: Date?
            }
            return try decoder.decode([Row].self, from: response.data).map { row in
                Post(
                    id: row.id,
                    createdAt: row.created_at,
                    expiresAt: row.expires_at,
                    location: CLLocationCoordinate2D(latitude: row.latitude, longitude: row.longitude),
                    locationName: row.location_name,
                    imageUrl: row.image_url,
                    text: row.content ?? "",
                    authorName: "匿名ユーザー",
                    authorId: "anonymous",
                    isPublic: row.is_public ?? true,
                    isAnonymous: true
                )
            }
        } catch {
            secureLogger.error("Failed to fetch own anonymous posts: \(error.localizedDescription)")
            return []
        }
    }

    //###########################################################################
    // MARK: - Fetch Posts in Geographic Bounds
    // Function: fetchPostsInBounds
    // Overview: Fetch posts within a geographic bounding box with zoom-based filtering
    // Processing: Determine limit by zoom → Query by coordinates → Decode with profiles → Update published posts
    //###########################################################################

    func fetchPostsInBounds(
        minLat: Double,
        maxLat: Double,
        minLng: Double,
        maxLng: Double,
        zoomLevel: Double
    ) async {
        isLoading = true
        defer { isLoading = false }

        do {
            // Determine limit based on zoom level
            let limit: Int
            if zoomLevel < 0.01 {
                limit = 100
            } else if zoomLevel < 0.1 {
                limit = 500
            } else if zoomLevel < 1.0 {
                limit = 2000
            } else {
                limit = 5000
            }

            // Read from the redacting `posts_feed` view (flat author columns) instead of
            // joining `profiles` directly: the view blanks the author identity for
            // is_anonymous posts so the real user_id / profile never reaches the client.
            let selectColumns = "id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at,display_name,avatar_url,userid,is_private"

            let response = try await supabaseClient
                .from("posts_feed")
                .select(selectColumns)
                .gte("latitude", value: minLat)
                .lte("latitude", value: maxLat)
                .gte("longitude", value: minLng)
                .lte("longitude", value: maxLng)
                // マップは失効前の投稿のみ。失効行は削除されず残る（プロフィール
                // 表示用）ため、サーバー側で絞らないと転送量が増え続ける
                .gt("expires_at", value: ISO8601DateFormatter().string(from: Date()))
                .order("created_at", ascending: false)
                .limit(limit)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            struct PostWithProfile: Decodable {
                let id: UUID
                let user_id: UUID
                let content: String
                let image_url: String?
                let location_name: String?
                let latitude: Double
                let longitude: Double
                let is_public: Bool?
                let is_anonymous: Bool?
                let created_at: Date
                let expires_at: Date?
                // Flat author columns from posts_feed (NULL for anonymous posts).
                let display_name: String?
                let avatar_url: String?
                let userid: String?
                let is_private: Bool?
            }

            let postsWithProfiles = try decoder.decode([PostWithProfile].self, from: response.data)

            // Collect private user IDs
            var privateUserIds = Set<String>()
            for dbPost in postsWithProfiles {
                if dbPost.is_private == true {
                    privateUserIds.insert(dbPost.user_id.uuidString.lowercased())
                }
            }

            let allPosts = postsWithProfiles.map { dbPost -> Post in
                let name: String
                let avatar: String?
                let userid: String?
                if dbPost.is_anonymous ?? false {
                    name = "匿名ユーザー"
                    avatar = nil
                    userid = nil
                } else {
                    name = dbPost.display_name ?? "Unknown User"
                    avatar = dbPost.avatar_url
                    userid = dbPost.userid
                }
                return Post(
                    id: dbPost.id,
                    createdAt: dbPost.created_at,
                    expiresAt: dbPost.expires_at,
                    location: CLLocationCoordinate2D(
                        latitude: dbPost.latitude,
                        longitude: dbPost.longitude
                    ),
                    locationName: dbPost.location_name,
                    imageData: nil,
                    imageUrl: dbPost.image_url,
                    text: dbPost.content,
                    authorName: name,
                    authorId: (dbPost.is_anonymous ?? false) ? "anonymous" : dbPost.user_id.uuidString,
                    authorUserId: userid,
                    isPublic: dbPost.is_public ?? true,
                    isAnonymous: dbPost.is_anonymous ?? false,
                    authorAvatarUrl: avatar
                )
            }

            // Filter out private account posts from non-followed users
            self.posts = filterBlockedPosts(await filterPrivateAccountPosts(allPosts, privateUserIds: privateUserIds))
        } catch {
            if Task.isCancelled {
                secureLogger.info("fetchPostsInBounds cancelled")
                return
            }

            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }

            secureLogger.error("Failed to fetch posts in bounds: \(nsError.localizedDescription)")
            self.error = "投稿の取得に失敗しました"
        }
    }

    //###########################################################################
    // MARK: - Fetch All Posts
    // Function: fetchPosts
    // Overview: Fetch recent posts with retry logic
    // Processing: Retry up to 3 times → Degrade payload on retries → Decode → Update posts
    //###########################################################################

    func fetchPosts() async {
        isLoading = true
        defer { isLoading = false }

        secureLogger.info("Fetching posts from database")

        let maxAttempts = 3
        var lastError: NSError?

        for attempt in 1...maxAttempts {
            do {
                let liteMode = attempt > 1
                // Read from the redacting posts_feed view (flat author columns; blanked for
                // anonymous posts). Lite mode drops the author columns to shrink the payload.
                let selectColumns = liteMode
                    ? "id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at"
                    : "id,user_id,content,image_url,location_name,latitude,longitude,is_public,is_anonymous,created_at,expires_at,display_name,avatar_url,userid,is_private"
                let limit = liteMode ? 20 : 50

                let response = try await supabaseClient
                    .from("posts_feed")
                    .select(selectColumns)
                    // マップ用フィードは失効前のみ（失効行はプロフィール専用）
                    .gt("expires_at", value: ISO8601DateFormatter().string(from: Date()))
                    .order("created_at", ascending: false)
                    .limit(limit)
                    .execute()

                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601

                struct FeedPost: Decodable {
                    let id: UUID
                    let user_id: UUID
                    let content: String
                    let image_url: String?
                    let location_name: String?
                    let latitude: Double
                    let longitude: Double
                    let is_public: Bool?
                    let is_anonymous: Bool?
                    let created_at: Date
                    let expires_at: Date?
                    // Flat author columns from posts_feed (NULL for anonymous posts / lite mode).
                    let display_name: String?
                    let avatar_url: String?
                    let userid: String?
                    let is_private: Bool?
                }
                let dbPosts = try decoder.decode([FeedPost].self, from: response.data)

                var privateUserIds = Set<String>()
                for dbPost in dbPosts {
                    if dbPost.is_private == true {
                        privateUserIds.insert(dbPost.user_id.uuidString.lowercased())
                    }
                }

                let allPosts = dbPosts.map { dbPost -> Post in
                    let name: String
                    let avatar: String?
                    let userid: String?
                    if dbPost.is_anonymous ?? false {
                        name = "匿名ユーザー"
                        avatar = nil
                        userid = nil
                    } else if let displayName = dbPost.display_name {
                        name = displayName
                        avatar = dbPost.avatar_url
                        userid = dbPost.userid
                    } else {
                        name = "ユーザー"
                        avatar = nil
                        userid = nil
                    }
                    return Post(
                        id: dbPost.id,
                        createdAt: dbPost.created_at,
                        expiresAt: dbPost.expires_at,
                        location: CLLocationCoordinate2D(
                            latitude: dbPost.latitude,
                            longitude: dbPost.longitude
                        ),
                        locationName: dbPost.location_name,
                        imageData: nil,
                        imageUrl: dbPost.image_url,
                        text: dbPost.content,
                        authorName: name,
                        authorId: (dbPost.is_anonymous ?? false) ? "anonymous" : dbPost.user_id.uuidString,
                        authorUserId: userid,
                        isPublic: dbPost.is_public ?? true,
                        isAnonymous: dbPost.is_anonymous ?? false,
                        authorAvatarUrl: avatar
                    )
                }

                self.posts = filterBlockedPosts(await filterPrivateAccountPosts(allPosts, privateUserIds: privateUserIds))

                secureLogger.info("Successfully fetched \(posts.count) posts (attempt #\(attempt))")
                return
            } catch {
                let nsErr = error as NSError
                lastError = nsErr
                let isTimeout = nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorTimedOut
                let isNetwork = nsErr.domain == NSURLErrorDomain

                if attempt < maxAttempts && (isTimeout || isNetwork) {
                    let delay = UInt64(500_000_000) * UInt64(attempt)
                    try? await Task.sleep(nanoseconds: delay)
                    continue
                } else {
                    break
                }
            }
        }

        if lastError != nil {
            self.error = "投稿の取得に失敗しました"
            secureLogger.error("fetchPosts failed after \(maxAttempts) attempts")
        }
    }

    //###########################################################################
    // MARK: - Create Post Operation
    // Function: createPost
    // Overview: Create a new post with optional image upload
    // Processing: Validate session → Upload image → Insert to DB → Update local array
    //###########################################################################

    func createPost(
        content: String,
        imageData: Data?,
        latitude: Double,
        longitude: Double,
        locationName: String?,
        isAnonymous: Bool = false
    ) async -> Bool {
        isLoading = true
        defer { isLoading = false }

        secureLogger.info("Creating post using direct insert")

        do {
            // セッションから直接ユーザーIDを取得（フォールバックなし）
            let currentUserId: UUID
            do {
                let session = try await supabaseClient.auth.session
                currentUserId = session.user.id
            } catch {
                secureLogger.error("No authenticated session for post creation")
                self.error = "認証エラー：再度ログインしてください"
                return false
            }

            var imageUrl: String? = nil
            if let imageData = imageData {
                // Anonymous posts must NOT store the image under the real user-id folder:
                // the public object URL would otherwise embed the author's uid and defeat
                // anonymity. Use a shared, non-identifying `anon/` prefix for those.
                let fileName = isAnonymous
                    ? "anon/post_\(UUID().uuidString).jpg"
                    : "\(currentUserId.uuidString)/post_\(UUID().uuidString).jpg"

                do {
                    _ = try await supabaseClient.storage
                        .from("posts")
                        .upload(fileName, data: imageData)

                    imageUrl = try supabaseClient.storage
                        .from("posts")
                        .getPublicURL(path: fileName)
                        .absoluteString

                } catch {
                    self.error = "画像のアップロードに失敗しました"
                    return false
                }
            }

            // 投稿の有効期限を1週間後に設定
            let expiresAt = Date().addingTimeInterval(7 * 24 * 60 * 60)
            let expiresAtString = ISO8601DateFormatter().string(from: expiresAt)

            // 位置情報を粗化（小数3桁 ≈ 110m）してから保存する。GPS そのままだと
            // 投稿者の正確な居場所（自宅など）が DB・公開APIに残ってしまうため、
            // 書き込み時点で精度を落とす（データ最小化）。地図ピンは街区レベルを維持。
            let coarseLatitude = (latitude * 1000).rounded() / 1000
            let coarseLongitude = (longitude * 1000).rounded() / 1000

            var postData: [String: AnyJSON] = [
                "user_id": .string(currentUserId.uuidString),
                "content": .string(content),
                "image_url": imageUrl.map { .string($0) } ?? .null,
                "location_name": locationName.map { .string($0) } ?? .null,
                "latitude": .double(coarseLatitude),
                "longitude": .double(coarseLongitude),
                "is_public": .bool(true),  // 常に公開（匿名でも投稿内容は公開）
                "expires_at": .string(expiresAtString)
            ]

            postData["is_anonymous"] = .bool(isAnonymous)

            _ = try await supabaseClient
                .from("posts")
                .insert(postData)
                .execute()
            Analytics.log(.postCreated, ["kind": imageUrl == nil ? "text" : "photo"])

            // 成功したら新しい投稿をローカル配列に追加

            // プロフィール情報を取得してアバターURLと表示名、useridを取得
            var avatarUrl: String? = nil
            var displayName: String = "ユーザー"
            var userid: String? = nil
            if !isAnonymous {
                do {
                    let profileResponse = try await supabaseClient
                        .from("profiles")
                        .select("avatar_url,display_name,userid")
                        .eq("id", value: currentUserId.uuidString)
                        .single()
                        .execute()

                    let data = profileResponse.data
                    if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        if let url = json["avatar_url"] as? String {
                            avatarUrl = url
                        }
                        if let name = json["display_name"] as? String {
                            displayName = name
                        }
                        if let uid = json["userid"] as? String {
                            userid = uid
                        }
                    }
                } catch {
                    // Failed to fetch profile data, continue with defaults
                }
            }

            let newPost = Post(
                createdAt: Date(),
                expiresAt: nil,  // 有効期限なし
                location: CLLocationCoordinate2D(latitude: coarseLatitude, longitude: coarseLongitude),
                locationName: locationName,
                imageData: imageData,
                imageUrl: imageUrl,
                text: content,
                authorName: isAnonymous ? "匿名ユーザー" : displayName,
                authorId: isAnonymous ? "anonymous" : currentUserId.uuidString,
                authorUserId: isAnonymous ? nil : userid,  // 匿名の場合はuseridもnilに
                isPublic: true,  // 常に公開（匿名でも投稿内容は表示）
                isAnonymous: isAnonymous,
                authorAvatarUrl: isAnonymous ? nil : avatarUrl  // 匿名の場合はアバターURLもnilに
            )

            posts.insert(newPost, at: 0)

            return true

        } catch {
            let errorMessage = error.localizedDescription
            secureLogger.error("Failed to create post: \(errorMessage)")

            // ユーザーには汎用メッセージのみ表示（内部エラー詳細を露出しない）
            if errorMessage.contains("session") || errorMessage.contains("auth") {
                self.error = "認証エラー：再度ログインしてください"
            } else {
                self.error = "投稿の作成に失敗しました"
            }
            return false
        }
    }

    //###########################################################################
    // MARK: - Delete Post Operation
    // Function: deletePost
    // Overview: Delete a post by ID
    // Processing: Execute delete query → Remove from local array
    //###########################################################################

    func deletePost(_ postId: UUID) async -> Bool {
        isLoading = true
        defer { isLoading = false }

        let postIdString = postId.uuidString.lowercased()
        secureLogger.info("Deleting post: \(postIdString)")

        do {
            _ = try await supabaseClient
                .from("posts")
                .delete()
                .eq("id", value: postIdString)
                .select()
                .execute()

            // ローカル配列からも削除
            posts.removeAll { $0.id == postId }

            secureLogger.info("Post deleted successfully: \(postIdString)")
            return true

        } catch {
            secureLogger.error("Failed to delete post: \(error.localizedDescription)")
            self.error = "投稿の削除に失敗しました"
            return false
        }
    }

    //###########################################################################
    // MARK: - Helper Methods
    // Function: mapDatabasePostToPost
    // Overview: Map DatabasePost to Post model
    // Processing: Extract fields → Handle anonymous flag → Return Post
    //###########################################################################

    // `internal` (not `private`) so the DatabasePost -> Post mapping (anonymous handling,
    // nil profile/avatar fallback, optional flags) can be unit-tested via @testable.
    func mapDatabasePostToPost(_ dbPost: DatabasePost) -> Post {
        let name: String
        let avatar: String?
        let userid: String?
        if dbPost.is_anonymous ?? false {
            name = "匿名ユーザー"
            avatar = nil
            userid = nil
        } else if let prof = dbPost.profiles {
            name = prof.display_name ?? "ユーザー"
            avatar = prof.avatar_url
            userid = prof.userid
        } else {
            name = "ユーザー"
            avatar = nil
            userid = nil
        }
        return Post(
            id: dbPost.id,
            createdAt: dbPost.created_at,
            expiresAt: dbPost.expires_at,
            location: CLLocationCoordinate2D(
                latitude: dbPost.latitude,
                longitude: dbPost.longitude
            ),
            locationName: dbPost.location_name,
            imageData: nil,
            imageUrl: dbPost.image_url,
            text: dbPost.content,
            authorName: name,
            authorId: (dbPost.is_anonymous ?? false) ? "anonymous" : dbPost.user_id.uuidString,
            authorUserId: userid,
            isPublic: dbPost.is_public ?? true,
            isAnonymous: dbPost.is_anonymous ?? false,
            authorAvatarUrl: avatar
        )
    }
}
