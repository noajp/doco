//======================================================================
// MARK: - RegionCatalog.swift
// Purpose: Which prefecture / country a coordinate is in, for filling in
//          the places a user has been on My Map
// Path: DoCo/Core/Location/RegionCatalog.swift
//======================================================================

import Foundation
import CoreLocation

//###########################################################################
// MARK: - Region
// Function: Region
// Overview: One fillable area — a Japanese prefecture or a country — with
//           its simplified outline (bundled regions.json, Natural Earth,
//           public domain)
//###########################################################################

struct Region: Identifiable, Hashable {
    enum Kind: String, Decodable { case prefecture, country }

    let id: String          // ISO 3166-2 for prefectures (JP-13), ISO 3166-1 alpha-2 for countries
    let kind: Kind
    let name: String
    let nameJa: String
    /// Rings as [longitude, latitude] pairs. Outer rings and holes are both
    /// listed; containment uses the even-odd rule across all of them.
    let rings: [[CLLocationCoordinate2D]]
    fileprivate let bounds: (minLat: Double, maxLat: Double, minLng: Double, maxLng: Double)

    static func == (lhs: Region, rhs: Region) -> Bool { lhs.id == rhs.id && lhs.kind == rhs.kind }
    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(kind) }
}

//###########################################################################
// MARK: - Region Catalog
// Function: RegionCatalog
// Overview: Loads the bundled outlines once and answers "where is this?"
// Processing: bounding-box reject → even-odd point-in-polygon → if nothing
//             contains the point, the nearest outline vertex within a small
//             tolerance (simplified coastlines cut off seaside posts)
//###########################################################################

final class RegionCatalog {
    static let shared = RegionCatalog()

    /// 47 for Japan; used for the "n/47" count
    static let prefectureCount = 47

    private(set) lazy var regions: [Region] = Self.load()
    private lazy var prefectures = regions.filter { $0.kind == .prefecture }
    private lazy var countries = regions.filter { $0.kind == .country }

    private init() {}

    func prefecture(at coordinate: CLLocationCoordinate2D) -> Region? {
        locate(coordinate, in: prefectures, tolerance: 0.03)
    }

    func country(at coordinate: CLLocationCoordinate2D) -> Region? {
        locate(coordinate, in: countries, tolerance: 0.1)
    }

    // MARK: - Lookup

    private func locate(_ c: CLLocationCoordinate2D, in candidates: [Region], tolerance: Double) -> Region? {
        if let hit = candidates.first(where: { contains($0, c) }) { return hit }

        var best: (region: Region, distance: Double)?
        for region in candidates where near(region.bounds, c, tolerance) {
            for ring in region.rings {
                for v in ring {
                    let d = hypot(v.latitude - c.latitude, v.longitude - c.longitude)
                    if d <= tolerance, d < (best?.distance ?? .infinity) { best = (region, d) }
                }
            }
        }
        return best?.region
    }

    private func contains(_ region: Region, _ c: CLLocationCoordinate2D) -> Bool {
        guard near(region.bounds, c, 0) else { return false }
        var inside = false
        for ring in region.rings {
            var j = ring.count - 1
            for i in 0..<ring.count {
                let a = ring[i], b = ring[j]
                if (a.latitude > c.latitude) != (b.latitude > c.latitude),
                   c.longitude < (b.longitude - a.longitude) * (c.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                    inside.toggle()
                }
                j = i
            }
        }
        return inside
    }

    private func near(_ b: (minLat: Double, maxLat: Double, minLng: Double, maxLng: Double),
                      _ c: CLLocationCoordinate2D, _ pad: Double) -> Bool {
        c.latitude >= b.minLat - pad && c.latitude <= b.maxLat + pad &&
        c.longitude >= b.minLng - pad && c.longitude <= b.maxLng + pad
    }

    // MARK: - Loading

    private struct File: Decodable {
        struct Entry: Decodable {
            let id: String
            let kind: Region.Kind
            let name: String
            let nameJa: String
            let rings: [[[Double]]]
        }
        let regions: [Entry]
    }

    private static func load() -> [Region] {
        guard let url = Bundle.main.url(forResource: "regions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            SecureLogger.shared.error("RegionCatalog: regions.json missing or unreadable")
            return []
        }
        return file.regions.map { entry in
            let rings = entry.rings.map { ring in
                ring.compactMap { pair in
                    pair.count == 2 ? CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]) : nil
                }
            }
            let all = rings.joined()
            let bounds = (
                minLat: all.map(\.latitude).min() ?? 0, maxLat: all.map(\.latitude).max() ?? 0,
                minLng: all.map(\.longitude).min() ?? 0, maxLng: all.map(\.longitude).max() ?? 0
            )
            return Region(id: entry.id, kind: entry.kind, name: entry.name, nameJa: entry.nameJa,
                          rings: rings, bounds: bounds)
        }
    }
}

//###########################################################################
// MARK: - Visited Regions
// Function: VisitedRegions
// Overview: What a set of posts has filled in. Computed on device from the
//           posts themselves, so past posts count without any backfill.
//###########################################################################

struct VisitedRegions {
    let prefectures: [Region]
    /// Countries other than Japan (Japan is shown by its prefectures)
    let countries: [Region]
    let visitedJapan: Bool

    init(posts: [Post], catalog: RegionCatalog = .shared) {
        var prefectures: [String: Region] = [:]
        var countries: [String: Region] = [:]
        var japan = false
        for post in posts {
            if let country = catalog.country(at: post.location) {
                if country.id == "JP" {
                    japan = true
                    if let p = catalog.prefecture(at: post.location) { prefectures[p.id] = p }
                } else {
                    countries[country.id] = country
                }
            } else if let p = catalog.prefecture(at: post.location) {
                // Offshore island the country outline misses, but a prefecture catches
                japan = true
                prefectures[p.id] = p
            }
        }
        self.prefectures = prefectures.values.sorted { $0.id < $1.id }
        self.countries = countries.values.sorted { $0.name < $1.name }
        self.visitedJapan = japan
    }

    /// Countries including Japan
    var countryCount: Int { countries.count + (visitedJapan ? 1 : 0) }
}
