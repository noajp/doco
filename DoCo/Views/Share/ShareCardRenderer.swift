//======================================================================
// MARK: - ShareCardRenderer.swift
// Purpose: Turn My Map or a single post into a vertical image card for
//          Instagram Stories / X / LINE, with a way back to the App Store
// Path: DoCo/Views/Share/ShareCardRenderer.swift
//======================================================================

import SwiftUI
import MapKit
import CoreImage.CIFilterBuiltins

//###########################################################################
// MARK: - Share Card Renderer
// Function: ShareCardRenderer
// Overview: Builds 1080×1920 card images. Privacy rule: a card never shows a
//           post's exact position — My Map paints whole prefectures and
//           countries with no pins, and a post card shows a city-wide map
//           with no pin, plus the place name.
// Processing: MKMapSnapshotter (SwiftUI Map cannot be rendered offscreen) →
//             draw regions onto the snapshot → compose the card with
//             ImageRenderer
//###########################################################################

enum ShareCardRenderer {

    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6757533171")!
    static let shareMessage = "DoCoで行った場所を記録中"

    /// Card size in points; rendered at 3x → 1080×1920 px
    static let cardSize = CGSize(width: 360, height: 640)

    // MARK: - My Map card

    @MainActor
    static func myMapCard(visited: VisitedRegions, postCount: Int) async -> UIImage? {
        let regions = visited.prefectures + visited.countries
        let mapImage = await snapshot(
            region: framing(for: regions),
            size: CGSize(width: 330, height: 400),
            paint: regions
        )
        let card = MyMapShareCard(
            mapImage: mapImage,
            prefectureCount: visited.prefectures.count,
            countryCount: visited.countryCount,
            postCount: postCount,
            qrCode: qrCode(for: appStoreURL)
        )
        return render(card)
    }

    // MARK: - Post card

    @MainActor
    static func postCard(for post: Post) async -> UIImage? {
        async let photo = loadImage(post.imageUrl)
        // ~10 km across, centred on a ~5 km grid point rather than the post: the
        // middle of the image must not point at where the post was made
        let grid = 0.05
        let center = CLLocationCoordinate2D(
            latitude: (post.location.latitude / grid).rounded() * grid,
            longitude: (post.location.longitude / grid).rounded() * grid
        )
        let area = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.09, longitudeDelta: 0.09)
        )
        let mapImage = await snapshot(region: area, size: CGSize(width: 330, height: 150), paint: [])
        let card = PostShareCard(
            text: post.text,
            placeName: post.locationName,
            date: post.createdAt,
            photo: await photo,
            mapImage: mapImage,
            qrCode: qrCode(for: appStoreURL)
        )
        return render(card)
    }

    // MARK: - Rendering

    @MainActor
    private static func render<Content: View>(_ view: Content) -> UIImage? {
        let renderer = ImageRenderer(content: view.frame(width: cardSize.width, height: cardSize.height))
        renderer.scale = 3
        return renderer.uiImage
    }

    /// Map snapshot in the app's dark style, with visited regions painted in DoCo red
    private static func snapshot(region: MKCoordinateRegion, size: CGSize, paint regions: [Region]) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.scale = 3
        options.mapType = .mutedStandard
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)

        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        guard !regions.isEmpty else { return snapshot.image }

        let fill = UIColor(MinimalDesign.Colors.accentRed).withAlphaComponent(0.45)
        let stroke = UIColor(MinimalDesign.Colors.accentRed).withAlphaComponent(0.9)
        return UIGraphicsImageRenderer(size: snapshot.image.size, format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = snapshot.image.scale
            return format
        }()).image { _ in
            snapshot.image.draw(at: .zero)
            for region in regions {
                for ring in region.rings where ring.count > 2 {
                    let path = UIBezierPath()
                    path.move(to: snapshot.point(for: ring[0]))
                    for coordinate in ring.dropFirst() { path.addLine(to: snapshot.point(for: coordinate)) }
                    path.close()
                    fill.setFill(); path.fill()
                    stroke.setStroke(); path.lineWidth = 0.6; path.stroke()
                }
            }
        }
    }

    /// Frames every painted region; falls back to Japan when nothing is painted
    private static func framing(for regions: [Region]) -> MKCoordinateRegion {
        let japan = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 36.5, longitude: 137.5),
            span: MKCoordinateSpan(latitudeDelta: 18, longitudeDelta: 18)
        )
        guard !regions.isEmpty else { return japan }
        let minLat = regions.map(\.bounds.minLat).min()!, maxLat = regions.map(\.bounds.maxLat).max()!
        let minLng = regions.map(\.bounds.minLng).min()!, maxLng = regions.map(\.bounds.maxLng).max()!
        // A region spanning the antimeridian (Russia, Fiji, the US with Alaska)
        // has a ~360° box; frame the world rather than a nonsense span
        guard maxLng - minLng < 180 else {
            return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 30, longitude: 140),
                                      span: MKCoordinateSpan(latitudeDelta: 140, longitudeDelta: 300))
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: MKCoordinateSpan(latitudeDelta: min(max((maxLat - minLat) * 1.3, 1.5), 170),
                                   longitudeDelta: min(max((maxLng - minLng) * 1.3, 1.5), 350))
        )
    }

    private static func loadImage(_ urlString: String?) async -> UIImage? {
        guard let urlString, let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }

    private static func qrCode(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

//###########################################################################
// MARK: - Card Views
// Function: MyMapShareCard / PostShareCard
// Overview: The card layouts. Rendered offscreen only, so sizes are fixed.
//###########################################################################

private struct CardFooter: View {
    let qrCode: UIImage?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("DoCo")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("行った場所が地図に残る")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
            if let qrCode {
                Image(uiImage: qrCode)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 54, height: 54)
                    .padding(4)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

private struct MapImage: View {
    let image: UIImage?
    let height: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                MinimalDesign.Colors.secondaryBackground
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct MyMapShareCard: View {
    let mapImage: UIImage?
    let prefectureCount: Int
    let countryCount: Int
    let postCount: Int
    let qrCode: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("My Map")
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(.white)
                .padding(.top, 8)

            MapImage(image: mapImage, height: 400)

            HStack(spacing: 28) {
                stat("\(prefectureCount)", unit: "/\(RegionCatalog.prefectureCount)", label: "都道府県")
                stat("\(countryCount)", unit: "", label: "か国")
                stat("\(postCount)", unit: "", label: "投稿")
            }

            Spacer(minLength: 0)
            CardFooter(qrCode: qrCode)
        }
        .padding(15)
        .background(MinimalDesign.Colors.background)
    }

    private func stat(_ value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(size: 34, weight: .bold))
                Text(unit).font(.system(size: 15, weight: .semibold)).foregroundColor(.white.opacity(0.6))
            }
            Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.6))
        }
        .foregroundColor(.white)
    }
}

struct PostShareCard: View {
    let text: String
    let placeName: String?
    let date: Date
    let photo: UIImage?
    let mapImage: UIImage?
    let qrCode: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }

            if !text.isEmpty {
                Text(text)
                    .font(.system(size: photo == nil ? 26 : 17, weight: photo == nil ? .semibold : .regular))
                    .foregroundColor(.white)
                    .lineLimit(photo == nil ? 9 : 3)
            }

            HStack(spacing: 6) {
                if let placeName {
                    Label(placeName, systemImage: "mappin.and.ellipse")
                        .lineLimit(1)
                }
                Text(date.formatted(date: .abbreviated, time: .omitted))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white.opacity(0.7))

            Spacer(minLength: 0)
            MapImage(image: mapImage, height: 120)
            CardFooter(qrCode: qrCode)
        }
        .padding(15)
        .background(MinimalDesign.Colors.background)
    }
}
