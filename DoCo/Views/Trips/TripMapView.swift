//======================================================================
// MARK: - TripMapView.swift
// Purpose: One trip, everyone's posts on one map, joined in time order as
//          the route; attach yours
// Path: DoCo/Views/Trips/TripMapView.swift
//======================================================================

import SwiftUI
import MapKit

//###########################################################################
// MARK: - Trip Map View
// Function: TripMapView
// Overview: Members see all attached posts (RLS). Pins are the posts, and
//           a line joins them in time order so the trip reads as a route.
//###########################################################################

struct TripMapView: View {
    let trip: Trip
    /// Called when the trip is deleted or left, so the list can drop it
    var onRemoved: (Trip) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var posts: [Post] = []
    @State private var members: [TripMember] = []
    /// DEBUG preview only: show these instead of loading
    var previewPosts: [Post]? = nil
    var previewMembers: [TripMember]? = nil
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedPost: Post?
    @State private var isLoading = true
    @State private var showingAddPosts = false
    @State private var showingMembers = false
    @State private var confirmingRemoval = false
    @State private var errorMessage: String?

    private var myId: String { AuthManager.shared.currentUser?.id.lowercased() ?? "" }
    private var isOwner: Bool { trip.ownerId.uuidString.lowercased() == myId }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition) {
                if posts.count > 1 {
                    MapPolyline(coordinates: posts.map(\.location))
                        .stroke(MinimalDesign.Colors.accentRed.opacity(0.8),
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))
                }
                ForEach(posts) { post in
                    Annotation("", coordinate: post.location) {
                        pin(for: post)
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea(edges: .bottom)

            VStack(spacing: 10) {
                if let post = selectedPost {
                    TripPostCard(post: post,
                                 canDetach: post.userId.lowercased() == myId || isOwner,
                                 onDetach: { Task { await detach(post) } },
                                 onClose: { selectedPost = nil })
                } else if !isLoading && posts.isEmpty {
                    Text("No posts on this trip yet. Add the ones you made during it.")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
                Button { showingAddPosts = true } label: {
                    Label("Add my posts", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.white, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
            .environment(\.colorScheme, .dark)
        }
        .overlay(alignment: .top) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Color.red.opacity(0.8), in: Capsule())
                    .padding(.top, 8)
                    .onTapGesture { self.errorMessage = nil }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: selectedPost?.id)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(trip.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("\(TripDates.text(trip)) · \(members.count) \(members.count == 1 ? "member" : "members")")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showingMembers = true } label: { Label("Members", systemImage: "person.2") }
                    Button(role: .destructive) { confirmingRemoval = true } label: {
                        Label(isOwner ? "Delete trip" : "Leave trip",
                              systemImage: isOwner ? "trash" : "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                }
            }
        }
        .confirmationDialog(isOwner ? "Delete this trip for everyone?" : "Leave this trip?",
                            isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button(isOwner ? "Delete trip" : "Leave trip", role: .destructive) {
                Task { await removeTrip() }
            }
        } message: {
            Text(isOwner
                 ? "The trip and its map are removed for all members. Your posts themselves are not deleted."
                 : "Your posts are taken off this trip. They stay on your own map.")
        }
        .sheet(isPresented: $showingAddPosts) {
            AddPostsToTripView(trip: trip, attached: Set(posts.map(\.id))) {
                Task { await reload() }
            }
        }
        .sheet(isPresented: $showingMembers) {
            TripMembersView(members: members, ownerId: trip.ownerId.uuidString.lowercased())
        }
        .task { await reload() }
    }

    @ViewBuilder
    private func pin(for post: Post) -> some View {
        let select = { selectedPost = post }
        Group {
            if post.imageUrl != nil {
                PostThumbnailView(post: post, size: 44, onTap: select)
            } else {
                PostDotView(post: post, onTap: select)
            }
        }
        .scaleEffect(selectedPost?.id == post.id ? 1.2 : 1)
    }

    private func reload() async {
        if let previewPosts {
            posts = previewPosts
            members = previewMembers ?? []
            isLoading = false
            if !posts.isEmpty { cameraPosition = .region(MyMapFraming.region(for: posts.map(\.location))) }
            return
        }
        async let loadedPosts = TripService.shared.fetchPosts(of: trip)
        async let loadedMembers = TripService.shared.fetchMembers(of: trip)
        do {
            posts = try await loadedPosts
        } catch {
            SecureLogger.shared.error("TripMapView.reload: \(error.localizedDescription)")
            errorMessage = "Couldn't load this trip. Pull back and try again."
        }
        members = await loadedMembers
        isLoading = false
        if !posts.isEmpty {
            cameraPosition = .region(MyMapFraming.region(for: posts.map(\.location)))
        }
    }

    private func detach(_ post: Post) async {
        do {
            try await TripService.shared.detach(post, from: trip)
            posts.removeAll { $0.id == post.id }
            selectedPost = nil
        } catch {
            errorMessage = "Couldn't remove the post. Please try again."
        }
    }

    private func removeTrip() async {
        do {
            if isOwner { try await TripService.shared.deleteTrip(trip) } else { try await TripService.shared.leaveTrip(trip) }
            onRemoved(trip)
            dismiss()
        } catch {
            errorMessage = (error as? TripService.TripError)?.localizedDescription
                ?? (isOwner ? "Couldn't delete the trip." : "Couldn't leave the trip.")
        }
    }
}

//###########################################################################
// MARK: - Framing
// Function: MyMapFraming
// Overview: Region that shows every coordinate, with a small minimum span
//###########################################################################

enum MyMapFraming {
    static func region(for locations: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let lats = locations.map(\.latitude), lngs = locations.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2,
                                            longitude: (lngs.min()! + lngs.max()!) / 2)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(
            latitudeDelta: min(max((lats.max()! - lats.min()!) * 1.6, 0.03), 150),
            longitudeDelta: min(max((lngs.max()! - lngs.min()!) * 1.6, 0.03), 300)))
    }
}

//###########################################################################
// MARK: - Trip Post Card
//###########################################################################

struct TripPostCard: View {
    let post: Post
    let canDetach: Bool
    let onDetach: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let imageUrl = post.imageUrl, let url = URL(string: imageUrl) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.1)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(post.authorName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                if !post.text.isEmpty {
                    Text(post.text)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .lineLimit(3)
                }
                HStack(spacing: 6) {
                    if let name = post.locationName { Text(name).lineLimit(1) }
                    Text(post.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Close")
                if canDetach {
                    Button(action: onDetach) {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.7))
                            .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Remove from trip")
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

//###########################################################################
// MARK: - Add Posts To Trip
// Function: AddPostsToTripView
// Overview: Pick from your own posts made during the trip's days
//###########################################################################

struct AddPostsToTripView: View {
    let trip: Trip
    let attached: Set<UUID>
    let onAdded: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [Post] = []
    @State private var selected: Set<UUID> = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if candidates.isEmpty {
                    Text("None of your posts from \(TripDates.text(trip)) are left to add. Posts you make during the trip will show up here.")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(32)
                } else {
                    List(candidates) { post in
                        Button {
                            if selected.contains(post.id) { selected.remove(post.id) } else { selected.insert(post.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected.contains(post.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selected.contains(post.id) ? MinimalDesign.Colors.accentRed : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(post.text.isEmpty ? (post.imageUrl != nil ? "Photo" : "Post") : post.text)
                                        .lineLimit(2)
                                        .foregroundColor(.primary)
                                    Text([post.locationName, post.createdAt.formatted(date: .abbreviated, time: .shortened)]
                                            .compactMap { $0 }.joined(separator: " · "))
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let errorMessage {
                    Text(errorMessage).font(.system(size: 13)).foregroundColor(.red).padding(8)
                }
            }
            .navigationTitle("Add my posts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Add") { Task { await save() } }
                            .fontWeight(.semibold)
                            .disabled(selected.isEmpty)
                    }
                }
            }
            .task {
                candidates = await TripService.shared.attachableOwnPosts(for: trip, excluding: attached)
                isLoading = false
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await TripService.shared.attach(candidates.filter { selected.contains($0.id) }, to: trip)
            onAdded()
            dismiss()
        } catch {
            SecureLogger.shared.error("AddPostsToTripView.save: \(error.localizedDescription)")
            errorMessage = "Couldn't add the posts. Please try again."
        }
    }
}

//###########################################################################
// MARK: - Trip Members
//###########################################################################

struct TripMembersView: View {
    let members: [TripMember]
    let ownerId: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(members) { member in
                HStack {
                    Text(member.displayName)
                    Spacer()
                    if member.id == ownerId {
                        Text("Organiser").font(.system(size: 12)).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Members")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#if DEBUG
enum TripPreviewData {
    static let trip = Trip(ownerId: UUID(), name: "Kyoto weekend",
                           startsOn: Date().addingTimeInterval(-3 * 86_400), endsOn: Date().addingTimeInterval(-1 * 86_400))
    static let members = [
        TripMember(id: "a", displayName: "Takanori", avatarUrl: nil),
        TripMember(id: "b", displayName: "Aiko", avatarUrl: nil),
        TripMember(id: "c", displayName: "Ryo", avatarUrl: nil),
    ]
    static let posts: [Post] = {
        let base = Date().addingTimeInterval(-3 * 86_400)
        func p(_ t: String, _ who: String, _ place: String, _ lat: Double, _ lng: Double, _ h: Double, photo: Bool) -> Post {
            Post(createdAt: base.addingTimeInterval(h * 3600),
                 location: CLLocationCoordinate2D(latitude: lat, longitude: lng), locationName: place,
                 imageUrl: photo ? "https://picsum.photos/seed/\(place)/200" : nil, text: t,
                 authorName: who, authorId: UUID().uuidString)
        }
        return [
            p("Arrived!", "Takanori", "Kyoto Station", 34.985, 135.758, 2, photo: true),
            p("Matcha everything", "Aiko", "Gion", 35.004, 135.775, 5, photo: true),
            p("Torii tunnel", "Ryo", "Fushimi Inari", 34.967, 135.773, 26, photo: true),
            p("Bamboo forest at dawn", "Aiko", "Arashiyama", 35.017, 135.671, 30, photo: true),
            p("Last dinner", "Takanori", "Pontocho", 35.006, 135.770, 50, photo: false),
        ]
    }()
}
#endif
