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

    var hasLayout: Bool { floors != nil }
}

// MARK: - Layout Template

/// 間取りの型。自由に描かせず、型と棚の数だけ選んでもらう
enum FloorTemplate: String, CaseIterable, Identifiable {
    case rows, columns, convenience

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rows: return "横に通路"
        case .columns: return "縦に通路"
        case .convenience: return "コンビニ型"
        }
    }

    var symbol: String {
        switch self {
        case .rows: return "line.3.horizontal"
        case .columns: return "rectangle.split.3x1"
        case .convenience: return "square.dashed.inset.filled"
        }
    }

    static let shelfRange = 4...10

    /// 型と棚の数から棚の配置を作る（座標は FloorPlanGeometry 基準）
    func makeShelves(count: Int, names: [String]) -> [StoreShelf] {
        let n = min(max(count, Self.shelfRange.lowerBound), Self.shelfRange.upperBound)
        func name(_ i: Int) -> String { i < names.count ? names[i] : "" }

        switch self {
        case .rows:
            return Self.rowShelves(count: n) { name($0) }
        case .columns:
            let spacing = n > 1 ? 238.0 / Double(n - 1) : 0
            let width = min(26.0, floor(spacing) - 8)
            return (0..<n).map { i in
                StoreShelf(id: i, number: i + 1, name: name(i),
                           frame: CGRect(x: 20 + Double(i) * spacing, y: 50, width: width, height: 250),
                           isVertical: true)
            }
        case .convenience:
            // 壁沿いの3本（奥・左・右）＋ 中央のゴンドラ
            let walls: [(CGRect, Bool)] = [
                (CGRect(x: 14, y: 44, width: 276, height: 22), false),
                (CGRect(x: 14, y: 80, width: 22, height: 220), true),
                (CGRect(x: 268, y: 80, width: 22, height: 220), true)
            ]
            return (0..<n).map { i in
                let (frame, vertical): (CGRect, Bool)
                if i < walls.count {
                    (frame, vertical) = walls[i]
                } else {
                    let k = i - walls.count
                    frame = CGRect(x: k % 2 == 0 ? 44 : 158, y: 92 + Double(k / 2) * 52, width: 96, height: 22)
                    vertical = false
                }
                return StoreShelf(id: i, number: i + 1, name: name(i), frame: frame, isVertical: vertical)
            }
        }
    }

    /// 左右2列で上から並べる標準の配置
    static func rowShelves(count: Int, numberOffset: Int = 0, name: (Int) -> String) -> [StoreShelf] {
        (0..<count).map { i in
            StoreShelf(id: i, number: numberOffset + i + 1, name: name(i),
                       frame: CGRect(x: i % 2 == 0 ? 14 : 164, y: 50 + Double(i / 2) * 55, width: 120, height: 26),
                       isVertical: false)
        }
    }
}
