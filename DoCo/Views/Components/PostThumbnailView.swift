//======================================================================
// MARK: - PostThumbnailView.swift
// Function: Small Square Photo Thumbnail for Zoomed Out Map View
// Overview: Compact photo representation that expands on tap
// Processing: Render square thumbnail -> Handle tap -> Zoom to location
//======================================================================

import SwiftUI
import UIKit
import CoreLocation

//###########################################################################
// MARK: - Post Thumbnail View
// Function: PostThumbnailView
// Overview: Small square thumbnail for photo posts at medium zoom levels
// Processing: Load image -> Render square thumbnail -> Handle tap -> Zoom in
//###########################################################################

struct PostThumbnailView: View {
    let post: Post
    let thumbnailSize: CGFloat
    let onTap: () -> Void

    private let cornerRadius: CGFloat = 8

    init(post: Post, size: CGFloat = 60, onTap: @escaping () -> Void) {
        self.post = post
        self.thumbnailSize = size
        self.onTap = onTap
    }

    //###########################################################################
    // MARK: - Body
    // Function: Main view rendering
    // Processing: Check image source -> Render thumbnail -> Apply styling
    //###########################################################################

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Background with glass effect
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.ultraThinMaterial)
                    .frame(width: thumbnailSize + 4, height: thumbnailSize + 4)

                // Image content
                if let imageData = post.imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius - 2))
                } else if let imageUrl = post.imageUrl {
                    AsyncImage(url: URL(string: imageUrl)) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: thumbnailSize, height: thumbnailSize)
                                .clipShape(RoundedRectangle(cornerRadius: cornerRadius - 2))
                        case .failure:
                            placeholderView
                        case .empty:
                            ProgressView()
                                .frame(width: thumbnailSize, height: thumbnailSize)
                        @unknown default:
                            placeholderView
                        }
                    }
                    .id("\(post.id)-thumbnail")
                } else {
                    placeholderView
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(PlainButtonStyle())
    }

    //###########################################################################
    // MARK: - Placeholder View
    // Function: Fallback view when image fails to load
    // Processing: Display gray placeholder with photo icon
    //###########################################################################

    private var placeholderView: some View {
        RoundedRectangle(cornerRadius: cornerRadius - 2)
            .fill(Color.gray.opacity(0.3))
            .frame(width: thumbnailSize, height: thumbnailSize)
            .overlay(
                Image(systemName: "photo")
                    .font(.system(size: 16))
                    .foregroundColor(.white.opacity(0.5))
            )
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color.gray
        VStack(spacing: 20) {
            // Photo post thumbnail (simulated with URL)
            PostThumbnailView(
                post: Post(
                    id: UUID(),
                    createdAt: Date(),
                    expiresAt: Date().addingTimeInterval(86400),
                    location: .init(latitude: 35.6762, longitude: 139.6503),
                    imageUrl: "https://picsum.photos/200",
                    text: "",
                    authorName: "TestUser",
                    authorId: "user1",
                    likeCount: 5,
                    commentCount: 2,
                    isPublic: true,
                    isAnonymous: false
                )
            ) {
                // tapped
            }

            // Photo + text post thumbnail
            PostThumbnailView(
                post: Post(
                    id: UUID(),
                    createdAt: Date(),
                    expiresAt: Date().addingTimeInterval(86400),
                    location: .init(latitude: 35.6762, longitude: 139.6503),
                    imageUrl: "https://picsum.photos/201",
                    text: "Check out this view!",
                    authorName: "TestUser2",
                    authorId: "user2",
                    likeCount: 10,
                    commentCount: 3,
                    isPublic: true,
                    isAnonymous: false
                )
            ) {
                // tapped
            }
        }
    }
}
