//======================================================================
// MARK: - PostDotView.swift
// Function: Glass Effect Dot for Posts at Medium Zoom Level
// Overview: Semi-transparent droplet-shaped dot with liquid glass effect
// Processing: Render glass circle -> Display at medium zoom -> Tap to zoom in
//======================================================================

import SwiftUI
import CoreLocation

//###########################################################################
// MARK: - Post Dot View
// Function: PostDotView
// Overview: Minimal dot representation for posts at medium zoom levels
// Processing: Render liquid glass effect circle -> Handle tap -> Trigger zoom animation
//###########################################################################

struct PostDotView: View {
    let post: Post
    let onTap: () -> Void

    private let dotSize: CGFloat = 28

    //###########################################################################
    // MARK: - Content Properties
    // Function: Determine dot appearance based on post content
    // Processing: Check for image content -> Set appropriate icon
    //###########################################################################

    private var hasImage: Bool {
        post.imageData != nil || post.imageUrl != nil
    }

    //###########################################################################
    // MARK: - Body
    // Function: Main view rendering
    // Processing: Render liquid glass droplet button -> Handle tap
    //###########################################################################

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Circle()
                    .fill(Color.white)
                    .frame(width: dotSize, height: dotSize)
                    .shadow(color: .black.opacity(0.2), radius: 3, x: 0, y: 1)

                Image(systemName: "message")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(.black.opacity(0.7))
            }
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color.gray
        VStack(spacing: 20) {
            // Text-only post dot
            PostDotView(
                post: Post(
                    id: UUID(),
                    createdAt: Date(),
                    expiresAt: Date().addingTimeInterval(86400),
                    location: .init(latitude: 35.6762, longitude: 139.6503),
                    text: "Hello world",
                    authorName: "TestUser",
                    authorId: "user1",
                    likeCount: 0,
                    commentCount: 0,
                    isPublic: true,
                    isAnonymous: false
                )
            ) {
                // tapped
            }

            // Anonymous post dot
            PostDotView(
                post: Post(
                    id: UUID(),
                    createdAt: Date(),
                    expiresAt: Date().addingTimeInterval(86400),
                    location: .init(latitude: 35.6762, longitude: 139.6503),
                    text: "Anonymous message",
                    authorName: "Anonymous",
                    authorId: "anon",
                    likeCount: 0,
                    commentCount: 0,
                    isPublic: true,
                    isAnonymous: true
                )
            ) {
                // tapped
            }
        }
    }
}
