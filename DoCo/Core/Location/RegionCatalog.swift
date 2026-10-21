//======================================================================
// MARK: - RegionCatalog.swift
// Purpose: Which prefecture / country a coordinate is in, for filling in
//          the places a user has been on My Map
// Path: DoCo/Core/Location/RegionCatalog.swift
//======================================================================

import Foundation
import CoreLocation
import os

// The target defaults to MainActor isolation. Everything here is pure data and
// math that My Map runs off the main thread, so it is explicitly nonisolated.

//###########################################################################
// MARK: - Region
// Function: Region
// Overview: One fillable area — a Japanese prefecture or a country — with
//           its simplified outline (bundled regions.json, Natural Earth,
//           public domain; countries from the Japan point-of-view edition)
//###########################################################################

nonisolated struct Region: Identifiable, Hashable, Sendable {
    enum Kind: String, Decodable, Sendable { case prefecture, country }

    /// ISO 3166-2 for prefectures (JP-13), Natural Earth ADM0_A3 for countries (JPN, TWN)
    let id: String
    let kind: Kind
    let name: String
    let nameJa: String
    /// Outer rings, drawn as filled polygons
    let rings: [[CLLocationCoordinate2D]]
    /// Holes (enclaves such as Lesotho in South Africa). Used for containment
    /// only; MapPolygon on iOS 17 cannot cut holes, so they are not drawn.
    let holes: [[CLLocationCoordinate2D]]
    let bounds: Bounds

    struct Bounds: Hashable, Sendable {
        let minLat, maxLat, minLng, maxLng: Double
        var area: Double { (maxLat - minLat) * (maxLng - minLng) }
    }

    static func == (lhs: Region, rhs: Region) -> Bool { lhs.id == rhs.id && lhs.kind == rhs.kind }
    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(kind) }
}

//###########################################################################
// MARK: - Region Catalog
// Function: RegionCatalog
// Overview: Loads the bundled outlines once (thread-safe static let) and
//           answers "where is this?"
// Processing: countries smallest-first so Hong Kong wins over China →
//             even-odd point-in-polygon → otherwise nearest edge within a
//             tolerance, since simplified coastlines cut off seaside posts.
//             Inside Japan the nearest prefecture always wins, so a post on
//             a small island or in a bay still paints something.
//###########################################################################

nonisolated final class RegionCatalog: Sendable {
    static let shared = RegionCatalog()

    /// 47 for Japan; used for the "n/47" count
    static let prefectureCount = 47
    static let japanID = "JPN"

    let prefectures: [Region]
    /// Sorted by bounding-box area, smallest first
    let countries: [Region]

    private static let log = Logger(subsystem: "DoCo", category: "RegionCatalog")

    private init() {
        let all = Self.load()
        prefectures = all.filter { $0.kind == .prefecture }
        countries = all.filter { $0.kind == .country }.sorted { $0.bounds.area < $1.bounds.area }
    }

    /// Country, and for Japan the prefecture, at a coordinate
    func locate(_ c: CLLocationCoordinate2D) -> (country: Region?, prefecture: Region?) {
        let country = countries.first(where: { contains($0, c) })
            ?? nearest(c, in: countries, tolerance: 0.25)
        // Japan's country outline drops remote islands (Ogasawara, Izu, Kerama) that
        // the prefecture outlines keep, so with no country match a nearby prefecture
        // still decides. A foreign coastal post already matched its own country.
        let prefectureCandidate = prefectures.first(where: { contains($0, c) })
            ?? (country == nil ? nearest(c, in: prefectures, tolerance: 0.3) : nil)
        let inJapan = country?.id == Self.japanID || (country == nil && prefectureCandidate != nil)
        guard inJapan else { return (country, nil) }
        let prefecture = prefectureCandidate ?? nearest(c, in: prefectures, tolerance: nil)
        return (country ?? countries.first(where: { $0.id == Self.japanID }), prefecture)
    }

    // MARK: - Geometry

    private func contains(_ region: Region, _ c: CLLocationCoordinate2D) -> Bool {
        let b = region.bounds
        guard c.latitude >= b.minLat, c.latitude <= b.maxLat,
              c.longitude >= b.minLng, c.longitude <= b.maxLng else { return false }
        var inside = false
        for ring in region.rings + region.holes where ring.count > 2 {
            var j = ring.count - 1
            for i in 0..<ring.count {
                let a = ring[i], p = ring[j]
                if (a.latitude > c.latitude) != (p.latitude > c.latitude),
                   c.longitude < (p.longitude - a.longitude) * (c.latitude - a.latitude) / (p.latitude - a.latitude) + a.longitude {
                    inside.toggle()
                }
                j = i
            }
        }
        return inside
    }

    /// Nearest outline edge, distances in degrees of latitude with longitude
    /// scaled by cos(latitude). `tolerance == nil` means no limit.
    private func nearest(_ c: CLLocationCoordinate2D, in candidates: [Region], tolerance: Double?) -> Region? {
        let k = max(cos(c.latitude * .pi / 180), 0.01)
        var best: (region: Region, distance: Double)?
        for region in candidates {
            if let tolerance {
                let b = region.bounds, padLng = tolerance / k
                guard c.latitude >= b.minLat - tolerance, c.latitude <= b.maxLat + tolerance,
                      c.longitude >= b.minLng - padLng, c.longitude <= b.maxLng + padLng else { continue }
            }
            for ring in region.rings where ring.count > 1 {
                var j = ring.count - 1
                for i in 0..<ring.count {
                    let d = Self.distance(c, ring[j], ring[i], k)
                    if d < (best?.distance ?? .infinity) { best = (region, d) }
                    j = i
                }
            }
        }
        guard let best else { return nil }
        if let tolerance, best.distance > tolerance { return nil }
        return best.region
    }

    private static func distance(_ p: CLLocationCoordinate2D, _ a: CLLocationCoordinate2D,
                                 _ b: CLLocationCoordinate2D, _ k: Double) -> Double {
        let px = p.longitude * k, py = p.latitude
        let ax = a.longitude * k, ay = a.latitude
        let dx = b.longitude * k - ax, dy = b.latitude - ay
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared == 0 ? 0 : max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / lengthSquared))
        return hypot(px - (ax + t * dx), py - (ay + t * dy))
    }

    // MARK: - Loading

    private struct File: Decodable {
        struct Entry: Decodable {
            let id: String
            let kind: Region.Kind
            let name: String
            let nameJa: String
            let rings: [[[Double]]]
            let holes: [[[Double]]]
        }
        let regions: [Entry]
    }

    private static func load() -> [Region] {
        guard let url = Bundle.main.url(forResource: "regions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            log.error("regions.json missing or unreadable")
            return []
        }
        func coordinates(_ rings: [[[Double]]]) -> [[CLLocationCoordinate2D]] {
            rings.map { ring in
                ring.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
            }
        }
        return file.regions.map { entry in
            let rings = coordinates(entry.rings)
            let all = rings.joined()
            let bounds = Region.Bounds(
                minLat: all.map(\.latitude).min() ?? 0, maxLat: all.map(\.latitude).max() ?? 0,
                minLng: all.map(\.longitude).min() ?? 0, maxLng: all.map(\.longitude).max() ?? 0
            )
            return Region(id: entry.id, kind: entry.kind, name: entry.name, nameJa: entry.nameJa,
                          rings: rings, holes: coordinates(entry.holes), bounds: bounds)
        }
    }
}

//###########################################################################
// MARK: - Visited Regions
// Function: VisitedRegions
// Overview: What a set of post locations has filled in. Computed on device
//           from the posts themselves, so past posts count without backfill.
//###########################################################################

nonisolated struct VisitedRegions: Sendable {
    let prefectures: [Region]
    /// Countries other than Japan (Japan is shown by its prefectures)
    let countries: [Region]
    let visitedJapan: Bool

    init(locations: [CLLocationCoordinate2D], catalog: RegionCatalog = .shared) {
        var prefectures: [String: Region] = [:]
        var countries: [String: Region] = [:]
        var japan = false
        for location in locations {
            let (country, prefecture) = catalog.locate(location)
            if let prefecture {
                japan = true
                prefectures[prefecture.id] = prefecture
            } else if let country {
                if country.id == RegionCatalog.japanID { japan = true } else { countries[country.id] = country }
            }
        }
        self.prefectures = prefectures.values.sorted { $0.id < $1.id }
        self.countries = countries.values.sorted { $0.name < $1.name }
        self.visitedJapan = japan
    }

    /// Countries including Japan
    var countryCount: Int { countries.count + (visitedJapan ? 1 : 0) }
}
