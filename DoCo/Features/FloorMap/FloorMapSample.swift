//======================================================================
// MARK: - FloorMapSample.swift
// Purpose: DOCO_PREVIEW=floorsample とプレビューで使う見本の店（DEBUG のみ）
// Path: DoCo/Features/FloorMap/FloorMapSample.swift
//======================================================================
#if DEBUG
import SwiftUI

enum FloorMapSample {
    static let placeKey = "sample"
    static let you = FloorMapUser(id: "sample-you", name: "")
    static let yu = FloorMapUser(id: "sample-yu", name: "ゆうさん")
    static let mio = FloorMapUser(id: "sample-mio", name: "みおさん")

    static func plan(now: Date = Date()) -> FloorPlan {
        func shelf(_ column: Int, _ row: Int, _ width: Int, _ depth: Int, _ name: String, _ genre: ShelfGenre?) -> Shelf {
            Shelf(rect: GridRect(column: column, row: row, width: width, depth: depth), name: name, genre: genre)
        }
        let battery = shelf(6, 5, 3, 1, "電池・電球", .electronics)
        let cotton = shelf(1, 5, 3, 1, "衛生用品", .medicine)
        let milk = shelf(0, 2, 1, 6, "乳製品", .dairy)
        let first = FloorLevel(level: 1, name: "食品", shelves: [
            shelf(0, 0, 4, 1, "青果", .produce), shelf(4, 0, 3, 1, "精肉", .meatFish), shelf(7, 0, 3, 1, "鮮魚", .meatFish),
            milk, shelf(3, 3, 5, 1, "お菓子", .snacks), shelf(3, 5, 5, 1, "飲み物", .drinks), shelf(7, 8, 2, 1, "レジ", nil)
        ], builder: yu, builderLikes: 128)
        let second = FloorLevel(level: 2, name: "日用品", shelves: [
            shelf(1, 1, 3, 2, "洗剤", .cleaning), shelf(6, 1, 3, 2, "文具", .stationery), cotton, battery
        ], builder: mio, builderLikes: 41)
        func item(_ name: String, _ shelf: Shelf, _ cell: GridCell, _ tier: ShelfTier, _ by: FloorMapUser, days: Double, likes: Int) -> ShelfItem {
            ShelfItem(shelfID: shelf.id, name: name, cell: cell, tier: tier, registeredBy: by,
                      registeredAt: now.addingTimeInterval(-days * 86_400), likes: likes)
        }
        return FloorPlan(placeKey: placeKey, storeName: "まちのスーパー 吉祥寺店", genreSet: .grocery, floors: [first, second], items: [
            item("単三電池", battery, GridCell(column: 7, row: 5), .middle, yu, days: 3, likes: 42),
            item("綿棒", cotton, GridCell(column: 1, row: 5), .lower, mio, days: 1, likes: 25),
            item("牛乳", milk, GridCell(column: 0, row: 5), .upper, yu, days: 2, likes: 61)
        ])
    }

    /// 起動のたびに見本へ戻す。本物の店の保存先とは分ける
    static func view() -> FloorMapView {
        let store = FloorPlanStore(directory: .temporaryDirectory.appending(path: "FloorPlanSample", directoryHint: .isDirectory))
        try? store.save(plan())
        var place = FloorMapPlace(id: placeKey, name: "まちのスーパー 吉祥寺店")
        place.feature = nil
        return FloorMapView(place: place, user: you, store: store)
    }
}

#Preview { FloorMapSample.view() }
#endif
