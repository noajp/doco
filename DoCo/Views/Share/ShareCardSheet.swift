//======================================================================
// MARK: - ShareCardSheet.swift
// Purpose: Preview a share card and hand it to the system share sheet
// Path: DoCo/Views/Share/ShareCardSheet.swift
//======================================================================

import SwiftUI
import CoreLocation

//###########################################################################
// MARK: - Share Card Request
// Function: ShareCardRequest
// Overview: What to render — My Map or one post
//###########################################################################

enum ShareCardRequest: Identifiable {
    case myMap(VisitedRegions, locations: [CLLocationCoordinate2D])
    case post(Post)

    /// Event property: which card (never the post itself)
    var kind: String {
        switch self {
        case .myMap: return "my_map"
        case .post: return "post"
        }
    }

    var id: String {
        switch self {
        case .myMap: return "my-map"
        case .post(let post): return "post-\(post.id)"
        }
    }
}

//###########################################################################
// MARK: - Share Card Sheet
// Function: ShareCardSheet
// Overview: Renders the card, shows it, and shares the image with the App
//           Store link (Stories / X / LINE all take the image from the
//           system share sheet)
//###########################################################################

struct ShareCardSheet: View {
    let request: ShareCardRequest
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                    } else if failed {
                        Text("Couldn't create the card. Please try again.")
                            .foregroundColor(.white.opacity(0.7))
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .frame(maxHeight: .infinity)

                if let image {
                    ShareLink(
                        item: Image(uiImage: image),
                        message: Text("\(ShareCardRenderer.shareMessage) \(ShareCardRenderer.appStoreURL.absoluteString)"),
                        preview: SharePreview("DoCo", image: Image(uiImage: image))
                    ) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white, in: Capsule())
                    }
                    .simultaneousGesture(TapGesture().onEnded {
                        Analytics.log(.shareTapped, ["card": request.kind])
                    })
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MinimalDesign.Colors.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                        .foregroundColor(.white)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .task {
            Analytics.log(.shareCardOpened, ["card": request.kind])
            let rendered: UIImage?
            switch request {
            case .myMap(let visited, let locations):
                rendered = await ShareCardRenderer.myMapCard(visited: visited, locations: locations, postCount: locations.count)
            case .post(let post):
                rendered = await ShareCardRenderer.postCard(for: post)
            }
            guard !Task.isCancelled else { return }
            image = rendered
            failed = rendered == nil
        }
    }
}
