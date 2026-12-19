//======================================================================
// MARK: - StoreMapModels.swift
// Purpose: 売場マップ（店内の間取り・棚・商品の場所）のモデル
// Path: DoCo/Features/StoreMap/StoreMapModels.swift
//======================================================================
import SwiftUI
import CoreLocation

// MARK: - Grid

/// 間取りはマス目で持つ。店の間取りも、みんなが作る間取りも同じ形
enum BuilderGrid {
    static let columns = 10
    static let rows = 10
}

// MARK: - Parts

/// 間取りの部品。マイクラのようにマス目に並べて店内を埋めていく
enum BuilderPartKind: String, CaseIterable, Identifiable {
    case shelfH, shelfV, fridge, register, wall, entrance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelfH: return "棚（横）"
        case .shelfV: return "棚（縦）"
        case .fridge: return "冷蔵"
        case .register: return "レジ"
        case .wall: return "壁"
        case .entrance: return "入口"
        }
    }

    /// 置いたときの短い表示
    var shortLabel: String {
        switch self {
        case .shelfH, .shelfV: return "棚"
        case .fridge: return "冷蔵"
        case .register: return "レジ"
        case .wall: return ""
        case .entrance: return "入口"
        }
    }

    /// マス目の大きさ
    var columns: Int {
        switch self {
        case .shelfH, .fridge: return 3
        case .shelfV, .wall: return 1
        case .register, .entrance: return 2
        }
    }

    var rows: Int { self == .shelfV ? 3 : 1 }

    /// ミニチュアの箱の高さ（1マスの幅に対する比）
    var heightRatio: CGFloat {
        switch self {
        case .shelfH, .shelfV: return 1.0
        case .fridge: return 1.15
        case .register: return 0.55
        case .wall: return 1.5
        case .entrance: return 0.08
        }
    }

    /// 商品を登録できる部品か
    var isShelf: Bool { self == .shelfH || self == .shelfV || self == .fridge }
}

/// マス目に置いた部品1つ
struct BuilderPart: Identifiable, Equatable {
    let id: UUID
    let kind: BuilderPartKind
    var column: Int
    var row: Int
    var name: String

    init(kind: BuilderPartKind, column: Int, row: Int, name: String = "") {
        self.id = UUID()
        self.kind = kind
        self.column = column
        self.row = row
        self.name = name
    }

    var label: String { name.isEmpty ? kind.shortLabel : name }

    func covers(column c: Int, row r: Int) -> Bool {
        c >= column && c < column + kind.columns && r >= row && r < row + kind.rows
    }
}

// MARK: - Floor

struct StoreFloor: Identifiable, Equatable {
    let id: String       // "1F" など
    let name: String     // "食品" など
    var parts: [BuilderPart]

    /// 商品を登録できる棚（奥から手前、左から右の順）。この並びの番号が通路番号になる
    var shelves: [BuilderPart] {
        parts.filter { $0.kind.isShelf }.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    }

    var entrance: BuilderPart? { parts.first { $0.kind == .entrance } }

    /// 標準の店：奥の壁、左右2列の棚×4段、レジ、入口
    static func standard(id: String, name: String, entranceLabel: String, shelfNames: [String],
                         fridgeAt: Int? = nil) -> StoreFloor {
        var parts = (0..<BuilderGrid.columns).map { BuilderPart(kind: .wall, column: $0, row: 0) }
        for (i, n) in shelfNames.enumerated() {
            parts.append(BuilderPart(kind: i == fridgeAt ? .fridge : .shelfH,
                                     column: i % 2 == 0 ? 1 : 6, row: 2 + (i / 2) * 2, name: n))
        }
        parts.append(BuilderPart(kind: .register, column: 1, row: BuilderGrid.rows - 1))
        parts.append(BuilderPart(kind: .entrance, column: 4, row: BuilderGrid.rows - 1, name: entranceLabel))
        return StoreFloor(id: id, name: name, parts: parts)
    }
}

// MARK: - Item Location

/// 「この商品はこの棚にある」という1件の登録
struct ItemLocation: Identifiable, Equatable {
    let id = UUID()
    let storeID: String
    let name: String
    let floorID: String
    let shelfIndex: Int      // StoreFloor.shelves の何番目か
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
