//======================================================================
// MARK: - StoreMapModels.swift
// Purpose: 売場マップ（店内の間取り・棚・商品の場所）のモデル
// Path: DoCo/Features/StoreMap/StoreMapModels.swift
//======================================================================
import SwiftUI
import CoreLocation

// MARK: - Plan Geometry

/// 間取りの座標系。間取りパネルはこのサイズを基準に描き、表示時に拡大縮小する
enum FloorPlanGeometry {
    static let size = CGSize(width: 304, height: 414)
    /// ルートの出発点（入口・エスカレーター）
    static let start = CGPoint(x: 149, y: 380)
}

// MARK: - Shelf

/// 棚（通路）1本。看板の文字をそのまま名前に使う
struct StoreShelf: Identifiable, Equatable {
    let id: Int          // フロア内での並び順
    let number: Int      // 通路番号（看板の番号）
    var name: String     // 看板の文字（空 = まだ名前なし）
    let frame: CGRect    // 間取り座標系での位置
    let isVertical: Bool

    var label: String {
        name.isEmpty ? "通路\(number)" : "\(number) \(name)"
    }

    /// 「16番「電池・電球」」のような表示
    var spokenLabel: String {
        name.isEmpty ? "通路\(number)" : "\(number)番「\(name)」"
    }
}

// MARK: - Floor

struct StoreFloor: Identifiable, Equatable {
    let id: String       // "1F" など
    let name: String     // "食品" など
    let startLabel: String
    var shelves: [StoreShelf]
    /// 部品で作った間取りのレジ・入口。空なら標準のレジと出発点を描く
    var decor: [FloorDecor] = []
    /// ルートの出発点（入口・エスカレーター）
    var startPoint: CGPoint = FloorPlanGeometry.start
}

/// 棚以外の部品（レジ・入口）
struct FloorDecor: Identifiable, Equatable {
    let id = UUID()
    let kind: BuilderPartKind
    let frame: CGRect
}

// MARK: - Item Location

/// 「この商品はこの棚にある」という1件の登録
struct ItemLocation: Identifiable, Equatable {
    let id = UUID()
    let storeID: String
    let name: String
    let floorID: String
    let shelfIndex: Int
    let detail: String?      // "左側 · 中段" など（任意）
    let registeredBy: String
    let confirmedText: String
    var helpedCount: Int

    var isMine: Bool { registeredBy == StoreMapMockData.me }
}

// MARK: - Store

struct MockStore: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let tint: Color
    /// nil = まだ誰も間取りを作っていない
    var floors: [StoreFloor]?
    var itemCount: Int
    var contributorCount: Int
    /// Apple マップにもともとあるお店（タップされて初めて加わる）
    var isApplePOI = false

    var hasLayout: Bool { floors != nil }
}

// MARK: - Builder Parts

/// 間取りづくりの部品。マイクラのようにマス目に並べて店内を埋めていく
enum BuilderPartKind: String, CaseIterable, Identifiable {
    case shelfH, shelfV, fridge, register, entrance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelfH: return "棚（横）"
        case .shelfV: return "棚（縦）"
        case .fridge: return "冷蔵ケース"
        case .register: return "レジ"
        case .entrance: return "入口"
        }
    }

    /// 置いたときの短い表示
    var shortLabel: String {
        switch self {
        case .shelfH, .shelfV: return "棚"
        case .fridge: return "冷蔵"
        case .register: return "レジ"
        case .entrance: return "入口"
        }
    }

    /// マス目の大きさ
    var columns: Int {
        switch self {
        case .shelfH, .fridge: return 3
        case .shelfV: return 1
        case .register, .entrance: return 2
        }
    }

    var rows: Int { self == .shelfV ? 3 : 1 }

    /// 商品を登録できる部品か
    var isShelf: Bool { self == .shelfH || self == .shelfV || self == .fridge }
}

/// マス目に置いた部品1つ
struct BuilderPart: Identifiable, Equatable {
    let id = UUID()
    let kind: BuilderPartKind
    var column: Int
    var row: Int
    var name = ""

    var label: String { name.isEmpty ? kind.shortLabel : name }
}

enum BuilderGrid {
    static let columns = 10
    static let rows = 13

    /// マス目の位置を間取り座標系（FloorPlanGeometry）の枠に変える
    static func frame(column: Int, row: Int, kind: BuilderPartKind, inset: CGFloat = 0) -> CGRect {
        let cw = FloorPlanGeometry.size.width / CGFloat(columns)
        let rh = FloorPlanGeometry.size.height / CGFloat(rows)
        return CGRect(x: CGFloat(column) * cw, y: CGFloat(row) * rh,
                      width: CGFloat(kind.columns) * cw, height: CGFloat(kind.rows) * rh)
            .insetBy(dx: inset, dy: inset)
    }
}

// MARK: - Shelf Layout

enum ShelfLayout {
    /// 左右2列で上から並べる標準の配置
    static func rowShelves(count: Int, numberOffset: Int = 0, name: (Int) -> String) -> [StoreShelf] {
        (0..<count).map { i in
            StoreShelf(id: i, number: numberOffset + i + 1, name: name(i),
                       frame: CGRect(x: i % 2 == 0 ? 14 : 164, y: 50 + Double(i / 2) * 55, width: 120, height: 26),
                       isVertical: false)
        }
    }
}
