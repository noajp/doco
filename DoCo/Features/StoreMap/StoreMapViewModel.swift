//======================================================================
// MARK: - StoreMapViewModel.swift
// Purpose: 地図1枚の売場UIの状態（店を開く・検索・いいね・登録・間取りづくり）
// Path: DoCo/Features/StoreMap/StoreMapViewModel.swift
//======================================================================
import SwiftUI
import MapKit
import Observation

@Observable
final class StoreMapViewModel {

    // MARK: - Phase

    /// 下のカードに何を出すか
    enum Phase: Equatable {
        case idle                 // よく探されているもの
        case found                // 検索ヒット（いいね前・後）
        case missing              // まだ誰も登録していない
        case registering          // 見つけた棚をタップしてもらう
        case registered           // 登録できた
        case build                // 間取りづくり：部品をマス目に並べる
        case published            // 間取りを公開した直後
    }

    // MARK: - Data

    private(set) var stores: [MockStore] = StoreMapMockData.stores
    private(set) var items: [ItemLocation] = StoreMapMockData.items
    private(set) var receivedLikes = StoreMapMockData.myReceivedLikes

    // MARK: - Map

    var camera: MapCameraPosition = .camera(
        MapCamera(centerCoordinate: StoreMapMockData.center, distance: 1500, heading: 20, pitch: 60))
    /// 地図上で選ばれたもの（モックの店、または Apple マップにもともとあるお店）。
    /// ビュー側の onChange から handleSelection(_:) を呼ぶ
    var mapSelection: MapSelection<String>?

    // MARK: - Store State

    private(set) var openStoreID: String?
    var floorID = "1F"
    /// 検索語。ビュー側の onChange から searchChanged() を呼ぶ
    var query = ""
    private(set) var phase: Phase = .idle
    private(set) var foundItem: ItemLocation?
    private(set) var registeredItem: ItemLocation?
    private(set) var likesGiven = 0
    var extraDraft = ""
    private(set) var extraCount = 0

    // MARK: - Builder State

    private(set) var parts: [BuilderPart] = []
    /// タップで置くときに選んでいる部品
    private(set) var tool: BuilderPartKind?
    /// 看板の文字を入れている棚
    private(set) var editingPartID: UUID?
    var nameDraft = ""
    /// ドラッグ中の部品（新しく置く部品 or 動かしている部品）と指の位置（global）
    private(set) var drag: BuilderDrag?
    /// マス目の画面上の位置（global）。ドロップ先の計算に使う
    var planFrame: CGRect = .zero

    struct BuilderDrag: Equatable {
        let kind: BuilderPartKind
        let partID: UUID?
        var location: CGPoint
    }

    struct GhostCell: Equatable {
        let column: Int
        let row: Int
        let kind: BuilderPartKind
        let fits: Bool
    }

    // MARK: - Derived

    var openStore: MockStore? { stores.first { $0.id == openStoreID } }
    var isBuilding: Bool { phase == .build }

    var floors: [StoreFloor] {
        guard let store = openStore else { return [] }
        if isBuilding { return [StoreFloor(id: "1F", name: "売場", startLabel: "入口", shelves: [])] }
        return store.floors ?? []
    }

    var currentFloor: StoreFloor? { floors.first { $0.id == floorID } ?? floors.last }

    /// 今ハイライトする棚（検索結果 or 自分の登録）
    var target: (floorID: String, shelfIndex: Int)? {
        if let item = registeredItem { return (item.floorID, item.shelfIndex) }
        if phase == .found, let item = foundItem { return (item.floorID, item.shelfIndex) }
        return nil
    }

    var targetShelfOnCurrentFloor: StoreShelf? {
        guard let target, let floor = currentFloor, target.floorID == floor.id,
              floor.shelves.indices.contains(target.shelfIndex) else { return nil }
        return floor.shelves[target.shelfIndex]
    }

    var popularQueries: [String] {
        guard let id = openStoreID else { return [] }
        return StoreMapMockData.popularQueries[id] ?? []
    }

    var helpedCount: Int { (foundItem?.helpedCount ?? 0) + (likesGiven > 0 ? 1 : 0) }


    func whereText(_ item: ItemLocation) -> String {
        guard let floor = openStore?.floors?.first(where: { $0.id == item.floorID }),
              floor.shelves.indices.contains(item.shelfIndex) else { return item.floorID }
        let shelf = floor.shelves[item.shelfIndex]
        return [item.floorID, "\(shelf.number)番通路", item.detail].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Opening / Closing

    /// 地図でピンか Apple マップのお店が選ばれた
    func handleSelection(_ selection: MapSelection<String>?) {
        guard let selection else { return }
        if let id = selection.value {
            openStore(id)
        } else if let feature = selection.feature {
            openStore(storeID(for: feature))
        }
    }

    /// Apple マップにもともとあるお店は、まだ誰も間取りを作っていない店として扱う
    private func storeID(for feature: MapFeature) -> String {
        let c = feature.coordinate
        let id = String(format: "poi:%.5f,%.5f", c.latitude, c.longitude)
        if !stores.contains(where: { $0.id == id }) {
            let name = InputValidator.sanitizeText(feature.title ?? "このお店", maxLength: 40)
            stores.append(MockStore(id: id, name: name.isEmpty ? "このお店" : name, coordinate: c,
                                    tint: StoreMapStyle.secondary, floors: nil, itemCount: 0, contributorCount: 0,
                                    isApplePOI: true))
        }
        return id
    }

    func openStore(_ id: String?) {
        guard let id, id != openStoreID, let store = stores.first(where: { $0.id == id }) else { return }
        openStoreID = id
        phase = .idle
        floorID = store.floors?.last?.id ?? "1F"
        resetSearch()
        query = ""
        if !store.hasLayout { startBuilder() }
        withAnimation(.smooth(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: store.coordinate, distance: 520, heading: 20, pitch: 62))
        }
    }

    func closeStore() {
        let coordinate = openStore?.coordinate ?? StoreMapMockData.center
        openStoreID = nil
        mapSelection = nil
        drag = nil
        query = ""
        resetSearch()
        withAnimation(.smooth(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: coordinate, distance: 1500, heading: 20, pitch: 60))
        }
    }

    // MARK: - Search

    private func resetSearch() {
        foundItem = nil; registeredItem = nil; likesGiven = 0; extraDraft = ""; extraCount = 0
        phase = isBuilding ? phase : .idle
    }

    func searchChanged() {
        guard !isBuilding, openStoreID != nil else { return }
        resetSearch()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { phase = openStore?.itemCount == 0 && openStore?.hasLayout == true ? .published : .idle; return }
        if let hit = find(text) {
            foundItem = hit
            phase = .found
            withAnimation(.snappy) { floorID = hit.floorID }
        } else {
            phase = .missing
        }
    }

    private func find(_ text: String) -> ItemLocation? {
        items.first { $0.storeID == openStoreID && ($0.name.contains(text) || text.contains($0.name)) }
    }

    func pickPopular(_ text: String) { query = text }

    // MARK: - Likes

    /// 「あった！いいね」。何回でも押せる（デス・ストランディング式）
    func like() {
        guard let item = foundItem else { return }
        if item.isMine { likesGiven = max(likesGiven, 1); return }
        likesGiven = min(99, likesGiven + 1)
    }

    // MARK: - Register

    func startRegister() {
        registeredItem = nil
        phase = .registering
    }

    func tapShelf(_ shelf: StoreShelf) {
        switch phase {
        case .registering:
            guard let floor = currentFloor else { return }
            let name = InputValidator.sanitizeText(query, maxLength: 40)
            guard !name.isEmpty else { return }
            let item = ItemLocation(storeID: openStoreID ?? "", name: name, floorID: floor.id, shelfIndex: shelf.id,
                                    detail: nil, registeredBy: StoreMapMockData.me, confirmedText: "たった今", helpedCount: 0)
            items.append(item)
            registeredItem = item
            bumpItemCount(by: 1)
            withAnimation(.snappy) { phase = .registered }
        default:
            break
        }
    }

    /// ついで登録：同じ棚にあった他の商品を足す
    func addExtra() {
        let name = InputValidator.sanitizeText(extraDraft, maxLength: 40)
        guard !name.isEmpty, let base = registeredItem ?? foundItem else { return }
        items.append(ItemLocation(storeID: base.storeID, name: name, floorID: base.floorID, shelfIndex: base.shelfIndex,
                                  detail: nil, registeredBy: StoreMapMockData.me, confirmedText: "たった今", helpedCount: 0))
        extraDraft = ""
        extraCount += 1
        bumpItemCount(by: 1)
    }

    private func bumpItemCount(by n: Int) {
        guard let i = stores.firstIndex(where: { $0.id == openStoreID }) else { return }
        stores[i].itemCount += n
    }

    // MARK: - Builder

    private func startBuilder() {
        // 入口だけ置いた状態から始める
        parts = [BuilderPart(kind: .entrance, column: 4, row: BuilderGrid.rows - 1)]
        tool = nil; editingPartID = nil; nameDraft = ""; drag = nil
        phase = .build
    }

    var shelfPartCount: Int { parts.filter { $0.kind.isShelf }.count }

    /// 公開できない理由（なければ nil）
    var publishBlocker: String? {
        if !parts.contains(where: { $0.kind == .entrance }) { return "入口を1つ置いてください" }
        if shelfPartCount == 0 { return "棚を1つ以上置いてください" }
        return nil
    }

    var editingPart: BuilderPart? { parts.first { $0.id == editingPartID } }

    func toggleTool(_ kind: BuilderPartKind) {
        tool = tool == kind ? nil : kind
        editingPartID = nil
    }

    /// 指の位置（global）から、部品の中心が来るマス目を求める。マス目の外なら nil
    private func cell(at point: CGPoint, for kind: BuilderPartKind) -> (column: Int, row: Int)? {
        guard planFrame.width > 0, planFrame.contains(point) else { return nil }
        let cw = planFrame.width / CGFloat(BuilderGrid.columns)
        let rh = planFrame.height / CGFloat(BuilderGrid.rows)
        let column = Int(((point.x - planFrame.minX) / cw - CGFloat(kind.columns) / 2).rounded())
        let row = Int(((point.y - planFrame.minY) / rh - CGFloat(kind.rows) / 2).rounded())
        return (min(max(column, 0), BuilderGrid.columns - kind.columns),
                min(max(row, 0), BuilderGrid.rows - kind.rows))
    }

    private func fits(_ kind: BuilderPartKind, column: Int, row: Int, skipping: UUID?) -> Bool {
        guard column >= 0, row >= 0,
              column + kind.columns <= BuilderGrid.columns, row + kind.rows <= BuilderGrid.rows else { return false }
        return !parts.contains { p in
            p.id != skipping
                && column < p.column + p.kind.columns && p.column < column + kind.columns
                && row < p.row + p.kind.rows && p.row < row + kind.rows
        }
    }

    /// 入口は1つだけ。新しく置くときは前の入口と入れ替える
    private func skipID(for kind: BuilderPartKind, moving id: UUID?) -> UUID? {
        if let id { return id }
        return kind == .entrance ? parts.first { $0.kind == .entrance }?.id : nil
    }

    /// ドラッグ中に、置ける場所（緑）か重なる場所（赤）かを示すマス
    var ghost: GhostCell? {
        guard let drag, let c = cell(at: drag.location, for: drag.kind) else { return nil }
        let ok = fits(drag.kind, column: c.column, row: c.row, skipping: skipID(for: drag.kind, moving: drag.partID))
        return GhostCell(column: c.column, row: c.row, kind: drag.kind, fits: ok)
    }

    @discardableResult
    private func place(_ kind: BuilderPartKind, column: Int, row: Int, moving id: UUID?) -> Bool {
        let skip = skipID(for: kind, moving: id)
        guard fits(kind, column: column, row: row, skipping: skip) else { return false }
        if let id, let i = parts.firstIndex(where: { $0.id == id }) {
            parts[i].column = column
            parts[i].row = row
        } else {
            if kind == .entrance { parts.removeAll { $0.kind == .entrance } }
            parts.append(BuilderPart(kind: kind, column: column, row: row))
        }
        return true
    }

    func dragChanged(kind: BuilderPartKind, partID: UUID?, location: CGPoint) {
        if drag == nil { editingPartID = nil }
        drag = BuilderDrag(kind: kind, partID: partID, location: location)
    }

    /// マス目の上で離せば置く（動かす）。外で離せば、置いてあった部品は消す
    func dragEnded(at location: CGPoint) {
        guard let d = drag else { return }
        drag = nil
        if let c = cell(at: location, for: d.kind) {
            withAnimation(.snappy) { _ = place(d.kind, column: c.column, row: c.row, moving: d.partID) }
        } else if let id = d.partID {
            withAnimation(.snappy) { parts.removeAll { $0.id == id } }
        }
    }

    /// タップで置く：部品を選んでからマス目をタップ
    func tapGrid(at location: CGPoint) {
        guard let tool, let c = cell(at: location, for: tool) else { return }
        withAnimation(.snappy) { _ = place(tool, column: c.column, row: c.row, moving: nil) }
    }

    /// 置いた棚をタップすると、看板の文字を入れられる
    func tapPart(_ id: UUID) {
        guard let part = parts.first(where: { $0.id == id }), part.kind.isShelf else { return }
        tool = nil
        editingPartID = id
        nameDraft = part.name
    }

    func saveName() {
        guard let id = editingPartID, let i = parts.firstIndex(where: { $0.id == id }) else { return }
        parts[i].name = InputValidator.sanitizeText(nameDraft, maxLength: 20)
        editingPartID = nil
        nameDraft = ""
    }

    /// 間取りを公開すると、その店で検索と登録ができるようになる
    func publishLayout() {
        guard publishBlocker == nil, let i = stores.firstIndex(where: { $0.id == openStoreID }) else { return }
        let shelfParts = parts.filter { $0.kind.isShelf }.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
        let shelves = shelfParts.enumerated().map { n, p in
            StoreShelf(id: n, number: n + 1, name: p.name.isEmpty && p.kind == .fridge ? "冷蔵ケース" : p.name,
                       frame: BuilderGrid.frame(column: p.column, row: p.row, kind: p.kind, inset: 2),
                       isVertical: p.kind == .shelfV)
        }
        let decor = parts.filter { !$0.kind.isShelf }.map {
            FloorDecor(kind: $0.kind, frame: BuilderGrid.frame(column: $0.column, row: $0.row, kind: $0.kind, inset: 2))
        }
        let entrance = decor.first { $0.kind == .entrance }?.frame
        let floor = StoreFloor(id: "1F", name: "売場", startLabel: "入口", shelves: shelves, decor: decor,
                               startPoint: entrance.map { CGPoint(x: $0.midX, y: $0.minY) } ?? FloorPlanGeometry.start)
        stores[i].floors = [floor]
        stores[i].contributorCount = 1
        floorID = "1F"
        parts = []
        withAnimation(.snappy) { phase = .published }
    }
}
