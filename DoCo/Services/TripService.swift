//======================================================================
// MARK: - TripService.swift
// Purpose: Group trip maps — create a trip with friends, attach your posts,
//          and see everyone's posts from the trip on one map
// Path: DoCo/Services/TripService.swift
//======================================================================

import Foundation
import CoreLocation
import Supabase

//###########################################################################
// MARK: - Models
//###########################################################################

struct Trip: Identifiable, Hashable, Decodable {
    let id: UUID
    let ownerId: UUID
    let name: String
    let startsOn: Date
    let endsOn: Date

    enum CodingKeys: String, CodingKey {
        case id, name
        case ownerId = "owner_id"
        case startsOn = "starts_on"
        case endsOn = "ends_on"
    }

    init(id: UUID = UUID(), ownerId: UUID, name: String, startsOn: Date, endsOn: Date) {
        self.id = id; self.ownerId = ownerId; self.name = name; self.startsOn = startsOn; self.endsOn = endsOn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        ownerId = try c.decode(UUID.self, forKey: .ownerId)
        name = try c.decode(String.self, forKey: .name)
        startsOn = try Trip.day(c.decode(String.self, forKey: .startsOn))
        endsOn = try Trip.day(c.decode(String.self, forKey: .endsOn))
    }

    /// Trips are whole days in the user's calendar (Postgres `date`)
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func day(_ s: String) throws -> Date {
        guard let d = dayFormatter.date(from: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad date \(s)"))
        }
        return d
    }

    /// Whether a moment falls inside the trip's days (end day inclusive)
    func contains(_ date: Date) -> Bool {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: endsOn) ?? endsOn
        return date >= startsOn && date < end
    }

    var isOngoing: Bool { contains(Date()) }
    var isOver: Bool { Date() >= (Calendar.current.date(byAdding: .day, value: 1, to: endsOn) ?? endsOn) }
}

struct TripMember: Identifiable, Hashable {
    let id: String          // user id (lowercased)
    let displayName: String
    let avatarUrl: String?
}

//###########################################################################
// MARK: - Trip Service
// Function: TripService
// Overview: All trip reads and writes. Visibility is enforced by RLS
//           (migration 013): only members see a trip and its posts; the
//           owner adds only mutual follows; members attach only their own
//           non-anonymous posts.
//###########################################################################

@MainActor
final class TripService {
    static let shared = TripService()
    private init() {}

    static let maxNameLength = 60
    static let maxDays = 90

    enum TripError: LocalizedError {
        case invalidName, invalidDates, notSignedIn
        var errorDescription: String? {
            switch self {
            case .invalidName: return "Give the trip a name (up to \(TripService.maxNameLength) characters)."
            case .invalidDates: return "The trip must end on or after it starts, within \(TripService.maxDays) days."
            case .notSignedIn: return "Please sign in again."
            }
        }
    }

    private var client: SupabaseClient { get async { await SupabaseManager.shared.client } }
    private let logger = SecureLogger.shared

    // MARK: - Trips

    func fetchTrips() async -> [Trip] {
        do {
            return try await client.from("trips")
                .select("id,owner_id,name,starts_on,ends_on")
                .order("starts_on", ascending: false)
                .execute().value
        } catch {
            logger.error("TripService.fetchTrips: \(error.localizedDescription)")
            return []
        }
    }

    /// Creates the trip (the owner becomes a member by trigger), then adds members
    func createTrip(name rawName: String, startsOn: Date, endsOn: Date, memberIds: [String]) async throws -> Trip {
        let name = InputValidator.sanitizeText(rawName, maxLength: Self.maxNameLength)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TripError.invalidName }
        let days = Calendar.current.dateComponents([.day], from: startsOn, to: endsOn).day ?? -1
        guard days >= 0, days <= Self.maxDays else { throw TripError.invalidDates }
        guard AuthManager.shared.isAuthenticated else { throw TripError.notSignedIn }

        struct NewTrip: Encodable { let name: String; let starts_on: String; let ends_on: String }
        let trip: Trip = try await client.from("trips")
            .insert(NewTrip(name: name,
                            starts_on: Trip.dayFormatter.string(from: startsOn),
                            ends_on: Trip.dayFormatter.string(from: endsOn)),
                    returning: .representation)
            .select("id,owner_id,name,starts_on,ends_on")
            .single()
            .execute().value

        if !memberIds.isEmpty {
            struct NewMember: Encodable { let trip_id: UUID; let user_id: String }
            try await client.from("trip_members")
                .insert(memberIds.map { NewMember(trip_id: trip.id, user_id: $0) }, returning: .minimal)
                .execute()
        }
        Analytics.log(.groupCreated, ["members": "\(memberIds.count + 1)"])
        return trip
    }

    func deleteTrip(_ trip: Trip) async throws {
        try await client.from("trips").delete().eq("id", value: trip.id.uuidString).execute()
    }

    func leaveTrip(_ trip: Trip) async throws {
        guard let me = AuthManager.shared.currentUser?.id else { throw TripError.notSignedIn }
        try await client.from("trip_members").delete()
            .eq("trip_id", value: trip.id.uuidString)
            .eq("user_id", value: me.lowercased())
            .execute()
    }

    // MARK: - Members

    func fetchMembers(of trip: Trip) async -> [TripMember] {
        do {
            struct Row: Decodable { let user_id: String }
            let rows: [Row] = try await client.from("trip_members")
                .select("user_id").eq("trip_id", value: trip.id.uuidString)
                .order("joined_at").execute().value
            let ids = rows.map { $0.user_id.lowercased() }
            guard !ids.isEmpty else { return [] }
            struct Profile: Decodable { let id: String; let display_name: String?; let avatar_url: String? }
            let profiles: [Profile] = try await client.from("profiles")
                .select("id,display_name,avatar_url").in("id", values: ids).execute().value
            let byId = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id.lowercased(), $0) })
            return ids.map { id in
                TripMember(id: id, displayName: byId[id]?.display_name ?? "Member", avatarUrl: byId[id]?.avatar_url)
            }
        } catch {
            logger.error("TripService.fetchMembers: \(error.localizedDescription)")
            return []
        }
    }

    /// People the owner may add: those who follow you and whom you follow back
    func fetchMutualFollows() async -> [UserProfile] {
        guard let me = AuthManager.shared.currentUser?.id else { return [] }
        async let followers = SupabaseService.shared.getFollowers(userId: me)
        async let following = SupabaseService.shared.getFollowing(userId: me)
        let followerIds = Set(await followers.map { $0.id.lowercased() })
        return await following
            .filter { followerIds.contains($0.id.lowercased()) }
            .sorted { ($0.displayName ?? "") < ($1.displayName ?? "") }
    }

    // MARK: - Posts

    /// Every post attached to the trip, with author names (via posts_feed)
    func fetchPosts(of trip: Trip) async -> [Post] {
        do {
            struct Link: Decodable { let post_id: String }
            let links: [Link] = try await client.from("trip_posts")
                .select("post_id").eq("trip_id", value: trip.id.uuidString).execute().value
            let ids = links.map(\.post_id)
            guard !ids.isEmpty else { return [] }

            struct Row: Decodable {
                let id: UUID
                let user_id: UUID
                let content: String?
                let image_url: String?
                let location_name: String?
                let latitude: Double
                let longitude: Double
                let created_at: Date
                let expires_at: Date?
                let display_name: String?
                let avatar_url: String?
                let userid: String?
            }
            let response = try await client.from("posts_feed")
                .select("id,user_id,content,image_url,location_name,latitude,longitude,created_at,expires_at,display_name,avatar_url,userid")
                .in("id", values: ids)
                .order("created_at", ascending: true)
                .execute()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([Row].self, from: response.data).map { row in
                Post(
                    id: row.id,
                    createdAt: row.created_at,
                    expiresAt: row.expires_at,
                    location: CLLocationCoordinate2D(latitude: row.latitude, longitude: row.longitude),
                    locationName: row.location_name,
                    imageUrl: row.image_url,
                    text: row.content ?? "",
                    authorName: row.display_name ?? "Member",
                    authorId: row.user_id.uuidString,
                    authorUserId: row.userid,
                    authorAvatarUrl: row.avatar_url
                )
            }
        } catch {
            logger.error("TripService.fetchPosts: \(error.localizedDescription)")
            return []
        }
    }

    /// Your own posts you could attach: made during the trip, not anonymous
    func attachableOwnPosts(for trip: Trip, excluding attached: Set<UUID>) async -> [Post] {
        await PostService.shared.fetchOwnPosts()
            .filter { !$0.isAnonymous && trip.contains($0.createdAt) && !attached.contains($0.id) }
    }

    func attach(_ posts: [Post], to trip: Trip) async throws {
        guard !posts.isEmpty else { return }
        struct Link: Encodable { let trip_id: UUID; let post_id: UUID }
        try await client.from("trip_posts")
            .insert(posts.map { Link(trip_id: trip.id, post_id: $0.id) }, returning: .minimal)
            .execute()
    }

    func detach(_ post: Post, from trip: Trip) async throws {
        try await client.from("trip_posts").delete()
            .eq("trip_id", value: trip.id.uuidString)
            .eq("post_id", value: post.id.uuidString)
            .execute()
    }
}
