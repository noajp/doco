//======================================================================
// MARK: - FloorMapModels.swift
// Purpose: フロアマップのデータ（お店・階・棚・商品の場所・いいね）
// Path: DoCo/Features/FloorMap/FloorMapModels.swift
//======================================================================
import Foundation

// MARK: - Grid

/// 床のマス目 1つ。床の広さは BuilderGrid（10×10）と共通
struct GridCell: Hashable, Codable {
    var column: Int
    var row: Int

    var isInside: Bool {
        (0..<BuilderGrid.columns).contains(column) && (0..<BuilderGrid.rows).contains(row)
    }

    /// 上下左右の、床の中にあるマス
    var neighbors: [GridCell] {
        [GridCell(column: column + 1, row: row), GridCell(column: column - 1, row: row),
         GridCell(column: column, row: row + 1), GridCell(column: column, row: row - 1)].filter(\.isInside)
    }

    func distance(to other: GridCell) -> Int { abs(column - other.column) + abs(row - other.row) }

    /// 床からはみ出した位置を、いちばん近い床の端に寄せる
    var clamped: GridCell {
        GridCell(column: min(max(column, 0), BuilderGrid.columns - 1), row: min(max(row, 0), BuilderGrid.rows - 1))
    }
}

/// マス目の上の長方形
struct GridRect: Equatable, Codable {
    var column: Int
    var row: Int
    var width: Int
    var depth: Int

    init(column: Int, row: Int, width: Int, depth: Int) {
        self.column = column
        self.row = row
        self.width = width
        self.depth = depth
    }

    /// 2つのマスを対角の角にした長方形
    init(from a: GridCell, to b: GridCell) {
        self.init(column: min(a.column, b.column), row: min(a.row, b.row),
                  width: abs(a.column - b.column) + 1, depth: abs(a.row - b.row) + 1)
    }

    var isInside: Bool {
        column >= 0 && row >= 0 && width > 0 && depth > 0
            && column + width <= BuilderGrid.columns && row + depth <= BuilderGrid.rows
    }

    var cells: [GridCell] {
        (row..<(row + depth)).flatMap { r in (column..<(column + width)).map { GridCell(column: $0, row: r) } }
    }

    func contains(_ cell: GridCell) -> Bool {
        (column..<(column + width)).contains(cell.column) && (row..<(row + depth)).contains(cell.row)
    }

    func overlaps(_ other: GridRect) -> Bool {
        column < other.column + other.width && other.column < column + width
            && row < other.row + other.depth && other.row < row + depth
    }

    /// 床の中に収まるように位置だけずらす
    func movedInside(column: Int, row: Int) -> GridRect {
        GridRect(column: min(max(column, 0), BuilderGrid.columns - width),
                 row: min(max(row, 0), BuilderGrid.rows - depth), width: width, depth: depth)
    }

    /// 角にあるマス。つまみを引くときは、反対の角を固定する
    func cornerCell(_ corner: ShelfCorner) -> GridCell {
        GridCell(column: corner.isRight ? column + width - 1 : column, row: corner.isFront ? row + depth - 1 : row)
    }
}

/// 棚の四隅のつまみ（奥・手前 × 左・右）
enum ShelfCorner: CaseIterable {
    case backLeft, backRight, frontLeft, frontRight
    var isRight: Bool { self == .backRight || self == .frontRight }
    var isFront: Bool { self == .frontLeft || self == .frontRight }
    var opposite: ShelfCorner {
        switch self {
        case .backLeft: return .frontRight
        case .backRight: return .frontLeft
        case .frontLeft: return .backRight
        case .frontRight: return .backLeft
        }
    }
}

// MARK: - Shelf

/// 1つの棚は、大きさが自由な1つの長方形。隣にくっつけても別の棚のまま
struct Shelf: Identifiable, Equatable, Codable {
    var id = UUID()
    var rect: GridRect
    /// お店の看板どおりの名前（自由入力・任意）
    var name = ""
    var genre: ShelfGenre?

    /// 名札やピンを出す、真ん中のマス
    var centerCell: GridCell {
        GridCell(column: rect.column + (rect.width - 1) / 2, row: rect.row + (rect.depth - 1) / 2)
    }

    func nearestCell(to cell: GridCell) -> GridCell {
        GridCell(column: min(max(cell.column, rect.column), rect.column + rect.width - 1),
                 row: min(max(cell.row, rect.row), rect.row + rect.depth - 1))
    }
}

// MARK: - Item

enum ShelfTier: String, Codable, CaseIterable, Identifiable {
    case upper, middle, lower
    var id: String { rawValue }
    var title: String {
        switch self {
        case .upper: return "上段"
        case .middle: return "中段"
        case .lower: return "下段"
        }
    }
}

/// 「この商品はこの棚にある」という1件の登録
struct ShelfItem: Identifiable, Equatable, Codable {
    var id = UUID()
    let shelfID: UUID
    let name: String
    /// 登録した人がタップした、棚の中の位置
    var cell: GridCell
    var tier: ShelfTier?
    let registeredBy: FloorMapUser
    let registeredAt: Date
    var likes = 0
}

struct FloorMapUser: Equatable, Codable {
    let id: String
    let name: String
}

// MARK: - Floor

/// 1つの階。level は 1 = 1F、2 = 2F、-1 = B1F（0 は使わない）
struct FloorLevel: Identifiable, Equatable, Codable {
    let level: Int
    var name = ""
    var shelves: [Shelf] = []
    var entrance = GridCell(column: 4, row: BuilderGrid.rows - 1)
    /// 最初に組み立てた人。あとから誰が直しても変わらない
    let builder: FloorMapUser
    var builderLikes = 0

    var id: Int { level }
    var title: String { Self.title(for: level) }
    var entranceLabel: String { level == 1 ? "入口" : "階段" }
    var orderedShelves: [Shelf] {
        shelves.sorted { ($0.rect.row, $0.rect.column) < ($1.rect.row, $1.rect.column) }
    }

    static func title(for level: Int) -> String { level > 0 ? "\(level)F" : "B\(-level)F" }

    func shelf(at cell: GridCell) -> Shelf? { shelves.first { $0.rect.contains(cell) } }

    /// この大きさの棚を置けるか（床の中で、入口とほかの棚に重ならない）
    func fits(_ rect: GridRect, ignoring id: UUID? = nil) -> Bool {
        rect.isInside && !rect.contains(entrance) && !shelves.contains { $0.id != id && $0.rect.overlaps(rect) }
    }

    /// 看板名。名前のない棚だけ番号で呼ぶ（番号は棚を足すとずれるため、ほかでは使わない）
    func label(for shelf: Shelf) -> String {
        if !shelf.name.isEmpty { return shelf.name }
        let number = (orderedShelves.firstIndex { $0.id == shelf.id } ?? 0) + 1
        return "\(number)番の棚"
    }

    /// 入口から target のすぐ手前の通路まで、棚をよけて歩く最短の道
    func route(to target: GridCell) -> [GridCell] {
        let blocked = Set(shelves.flatMap(\.rect.cells))
        var previous: [GridCell: GridCell] = [entrance: entrance]
        var queue = [entrance]
        var index = 0
        while index < queue.count {
            let cell = queue[index]
            index += 1
            if cell.distance(to: target) == 1 {
                var path = [cell]
                while let last = path.last, let before = previous[last], before != last { path.append(before) }
                return path.reversed()
            }
            for next in cell.neighbors where previous[next] == nil && !blocked.contains(next) {
                previous[next] = cell
                queue.append(next)
            }
        }
        return []
    }
}

// MARK: - Plan

/// 保存のたびに残す、直す前の間取り
struct LayoutSnapshot: Equatable, Codable {
    let savedAt: Date
    let floors: [FloorLevel]
    let items: [ShelfItem]
}

struct FloorPlan: Equatable, Codable {
    /// お店を見分けるキー（地図上の座標から作る）
    let placeKey: String
    var storeName: String
    var genreSet: GenreSet
    var floors: [FloorLevel] = []
    var items: [ShelfItem] = []
    var history: [LayoutSnapshot] = []
    /// 「使っただけで届くいいね」を最後に送った日。キーは「階|人」
    var autoLikeDays: [String: String] = [:]

    var itemCount: Int { items.count }
    var shelfCount: Int { floors.reduce(0) { $0 + $1.shelves.count } }

    func floor(containing shelfID: UUID) -> FloorLevel? {
        floors.first { $0.shelves.contains { $0.id == shelfID } }
    }
}
