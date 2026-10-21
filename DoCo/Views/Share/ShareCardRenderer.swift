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

    /// Instagram Stories draws its own UI over roughly the top 14% and bottom
    /// 20% of a 9:16 image, so the brand and QR code stay out of those bands
    static let storiesSafeTop: CGFloat = 90
    static let storiesSafeBottom: CGFloat = 128

    // MARK: - My Map card

    @MainActor
    static func myMapCard(visited: VisitedRegions, locations: [CLLocationCoordinate2D], postCount: Int) async -> UIImage? {
        let regions = visited.prefectures + visited.countries
        // Framed on where the posts are, not on the painted regions' boxes:
        // Tokyo's box reaches Minamitorishima and France's reaches Réunion
        let mapImage = await snapshot(
            region: framing(for: locations),
            size: CGSize(width: 330, height: 228),
            paint: regions
        )
        guard !Task.isCancelled else { return nil }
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
        async let downloaded = loadImage(post.imageData == nil ? post.imageUrl : nil)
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
        let mapImage = await snapshot(region: area, size: CGSize(width: 330, height: 80), paint: [])
        let fetched = await downloaded
        let photo = post.imageData.flatMap(UIImage.init(data:)) ?? fetched
        guard !Task.isCancelled else { return nil }
        let card = PostShareCard(
            text: post.text,
            placeName: post.locationName,
            date: post.createdAt,
            photo: photo,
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

    /// Frames the posts. Longitudes are unwrapped across the antimeridian
    /// (a Tokyo + Hawaii user is framed over the Pacific, not the Atlantic),
    /// with a minimum span so a single city still shows its prefecture, and
    /// clamped so MapKit is never asked for more than it can draw.
    static func framing(for locations: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let japan = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 36.5, longitude: 137.5),
            span: MKCoordinateSpan(latitudeDelta: 18, longitudeDelta: 18)
        )
        guard !locations.isEmpty else { return japan }

        // Snap to a 0.5° (~50 km) grid first. Framed on exact coordinates, a
        // single post sits at the image centre and the outermost posts at known
        // offsets, which would put someone's home on a shared card.
        let grid = 0.5
        let snapped = locations.map {
            CLLocationCoordinate2D(latitude: ($0.latitude / grid).rounded() * grid,
                                   longitude: ($0.longitude / grid).rounded() * grid)
        }
        let lats = snapped.map(\.latitude)
        let plain = snapped.map(\.longitude)
        let shifted = plain.map { $0 < 0 ? $0 + 360 : $0 }
        func span(_ v: [Double]) -> Double { (v.max() ?? 0) - (v.min() ?? 0) }
        let lngs = span(shifted) < span(plain) ? shifted : plain

        var centerLng = ((lngs.min()! + lngs.max()!) / 2)
        if centerLng > 180 { centerLng -= 360 }
        let lngSpan = min(max(span(lngs) * 1.4, 3), 180)
        let latSpan = min(max(span(lats) * 1.4, 3), 150)
        let half = latSpan / 2
        let centerLat = min(max((lats.min()! + lats.max()!) / 2, -85 + half), 85 - half)

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLat, longitude: centerLng),
            span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lngSpan)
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
        VStack(alignment: .leading, spacing: 12) {
            Text("My Map")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.white)

            MapImage(image: mapImage, height: 228)

            HStack(spacing: 28) {
                stat("\(prefectureCount)", unit: "/\(RegionCatalog.prefectureCount)", label: "都道府県")
                stat("\(countryCount)", unit: "", label: "か国")
                stat("\(postCount)", unit: "", label: "投稿")
            }

            Spacer(minLength: 0)
            CardFooter(qrCode: qrCode)
        }
        .padding(.horizontal, 15)
        .padding(.top, ShareCardRenderer.storiesSafeTop)
        .padding(.bottom, ShareCardRenderer.storiesSafeBottom)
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
        VStack(alignment: .leading, spacing: 10) {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 190)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }

            if !text.isEmpty {
                Text(text)
                    .font(.system(size: photo == nil ? 26 : 17, weight: photo == nil ? .semibold : .regular))
                    .foregroundColor(.white)
                    .lineLimit(photo == nil ? 6 : 2)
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
            MapImage(image: mapImage, height: 80)
            CardFooter(qrCode: qrCode)
        }
        .padding(.horizontal, 15)
        .padding(.top, ShareCardRenderer.storiesSafeTop)
        .padding(.bottom, ShareCardRenderer.storiesSafeBottom)
        .background(MinimalDesign.Colors.background)
    }
}
