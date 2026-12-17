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
        case buildTemplate        // 間取りづくり：型と棚の数
        case buildNames           // 間取りづくり：看板の文字
        case published            // 間取りを公開した直後
    }

    // MARK: - Data

    private(set) var stores: [MockStore] = StoreMapMockData.stores
    private(set) var items: [ItemLocation] = StoreMapMockData.items
    private(set) var receivedLikes = StoreMapMockData.myReceivedLikes

    // MARK: - Map

    var camera: MapCameraPosition = .camera(
        MapCamera(centerCoordinate: StoreMapMockData.center, distance: 1500, heading: 20, pitch: 60))
    /// 地図上で選ばれた店。ビュー側の onChange から openStore(_:) を呼ぶ
    var selectedStoreID: String?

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

    var template: FloorTemplate = .rows
    var shelfCount = 6
    private(set) var shelfNames: [String] = []
    private(set) var editingShelf: Int?
    var nameDraft = ""

    // MARK: - Derived

    var openStore: MockStore? { stores.first { $0.id == openStoreID } }
    var isBuilding: Bool { phase == .buildTemplate || phase == .buildNames }

    var floors: [StoreFloor] {
        guard let store = openStore else { return [] }
        if isBuilding {
            return [StoreFloor(id: "1F", name: "医薬品・日用品", startLabel: "入口",
                               shelves: template.makeShelves(count: shelfCount, names: shelfNames))]
        }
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

    var namedCount: Int { (0..<shelfCount).filter { !name(at: $0).isEmpty }.count }

    func whereText(_ item: ItemLocation) -> String {
        guard let floor = openStore?.floors?.first(where: { $0.id == item.floorID }),
              floor.shelves.indices.contains(item.shelfIndex) else { return item.floorID }
        let shelf = floor.shelves[item.shelfIndex]
        return [item.floorID, "\(shelf.number)番通路", item.detail].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Opening / Closing

    func openStore(_ id: String?) {
        guard let id, id != openStoreID, let store = stores.first(where: { $0.id == id }) else { return }
        openStoreID = id
        phase = .idle
        floorID = store.floors?.last?.id ?? "1F"
        resetSearch()
        query = ""
        if !store.hasLayout {
            template = .rows; shelfCount = 6; shelfNames = []; editingShelf = nil; nameDraft = ""
            phase = .buildTemplate
        }
        withAnimation(.smooth(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: store.coordinate, distance: 520, heading: 20, pitch: 62))
        }
    }

    func closeStore() {
        let coordinate = openStore?.coordinate ?? StoreMapMockData.center
        openStoreID = nil
        selectedStoreID = nil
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
        case .buildNames:
            editingShelf = shelf.id
            nameDraft = name(at: shelf.id)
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

    private func name(at i: Int) -> String { i < shelfNames.count ? shelfNames[i] : "" }

    func changeShelfCount(by delta: Int) {
        shelfCount = min(max(shelfCount + delta, FloorTemplate.shelfRange.lowerBound), FloorTemplate.shelfRange.upperBound)
    }

    func toNames() {
        editingShelf = (0..<shelfCount).first { name(at: $0).isEmpty }
        nameDraft = ""
        phase = .buildNames
    }

    func backToTemplate() { phase = .buildTemplate }

    func saveName() {
        guard let i = editingShelf else { return }
        while shelfNames.count <= i { shelfNames.append("") }
        shelfNames[i] = InputValidator.sanitizeText(nameDraft, maxLength: 20)
        editingShelf = (0..<shelfCount).first { name(at: $0).isEmpty }
        nameDraft = ""
    }

    func isEditing(_ shelf: StoreShelf) -> Bool { phase == .buildNames && editingShelf == shelf.id }
    var editingShelfNumber: Int? { editingShelf.map { $0 + 1 } }

    /// 間取りを公開すると、その店で検索と登録ができるようになる
    func publishLayout() {
        guard let i = stores.firstIndex(where: { $0.id == openStoreID }) else { return }
        let floor = StoreFloor(id: "1F", name: "医薬品・日用品", startLabel: "入口",
                               shelves: template.makeShelves(count: shelfCount, names: shelfNames))
        stores[i].floors = [floor]
        stores[i].contributorCount = 1
        floorID = "1F"
        withAnimation(.snappy) { phase = .published }
    }
}
