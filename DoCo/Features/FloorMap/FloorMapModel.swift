//======================================================================
// MARK: - FloorMapModel.swift
// Purpose: フロアマップ画面の状態（検索・商品の登録・いいね・保存）
// Path: DoCo/Features/FloorMap/FloorMapModel.swift
//======================================================================
import SwiftUI
import Observation

@Observable
final class FloorMapModel {

    /// 見る画面の下のシートに何を出すか
    enum Phase: Equatable {
        case idle
        case suggesting             // 入力中：登録済みの候補
        case found(UUID)            // 商品が見つかった
        case missing(String)        // まだ誰も登録していない
        case registering(String)    // 見つけた棚をタップしてもらう
        case registered(UUID)       // 登録できた
        case shelf(UUID)            // 棚をタップした
    }

    /// 編集中に、いま指で何をしているか
    enum EditDrag: Equatable {
        case create(shelf: UUID, anchor: GridCell)
        case move(shelf: UUID, grabbed: GridCell, original: GridRect)
        case resize(shelf: UUID, anchor: GridCell)
        case entrance
    }

    static let highestLevel = 20
    static let lowestLevel = -5
    private static let undoLimit = 50
    private static let historyLimit = 20
    static let likeLimit = 99

    // MARK: - State

    var plan: FloorPlan
    var level = 1
    var phase: Phase = .idle
    var query = ""
    var isEditing = false
    var notice: String?
    /// 編集中に選んでいる棚（角につまみが出る）
    var selectedShelfID: UUID?
    /// 名前とジャンルを聞くシートを開いている棚
    var namingShelfID: UUID?
    /// 保存済みのデータが読めなかった。上書きを防ぐため編集も登録もさせない
    private(set) var isUnreadable = false
    /// この画面を開いてから押した数（商品・階ごと）。1回の訪問で上限99
    private(set) var itemLikesGiven: [UUID: Int] = [:]
    private(set) var builderLikesGiven: [Int: Int] = [:]

    let user: FloorMapUser
    private let store: FloorPlanStore
    private let now: () -> Date

    // 編集（FloorMapModel+Editing.swift）で使う
    var undoStack: [FloorPlan] = []
    var editStart: FloorPlan?
    var editDrag: EditDrag?
    var dragBefore: FloorPlan?
    var dragLast: GridCell?
    var dragMoved = false

    // MARK: - Init

    init(placeKey: String, storeName: String, user: FloorMapUser,
         store: FloorPlanStore = FloorPlanStore(), now: @escaping () -> Date = Date.init) {
        self.user = user
        self.store = store
        self.now = now
        let empty = FloorPlan(placeKey: placeKey, storeName: storeName, genreSet: .guess(storeName: storeName))
        do {
            plan = try store.load(placeKey: placeKey) ?? empty
        } catch {
            plan = empty
            isUnreadable = true
            SecureLogger.shared.warning("Floor plan could not be read")
        }
        level = plan.floors.contains { $0.level == 1 } ? 1 : (plan.floors.first?.level ?? 1)
        // 間取りがない店は、いきなり作る画面から始める
        if plan.floors.isEmpty { startEditing() }
    }

    // MARK: - Derived

    var floors: [FloorLevel] { plan.floors.sorted { $0.level > $1.level } }
    var currentFloor: FloorLevel? { plan.floors.first { $0.level == level } }

    func shelf(_ id: UUID?) -> Shelf? {
        guard let id else { return nil }
        return plan.floor(containing: id)?.shelves.first { $0.id == id }
    }
    func item(_ id: UUID) -> ShelfItem? { plan.items.first { $0.id == id } }
    func items(on shelfID: UUID) -> [ShelfItem] { plan.items.filter { $0.shelfID == shelfID } }
    func isMine(_ owner: FloorMapUser) -> Bool { owner.id == user.id }
    func displayName(_ owner: FloorMapUser) -> String {
        isMine(owner) ? "あなた" : (owner.name.isEmpty ? "だれか" : owner.name)
    }

    /// 今の画面で光らせる商品
    var targetItem: ShelfItem? {
        switch phase {
        case .found(let id), .registered(let id): return item(id)
        default: return nil
        }
    }

    /// 「たぶんこのあたり」。探している言葉とジャンルが合う棚
    var likelyShelfIDs: Set<UUID> {
        let name: String
        switch phase {
        case .missing(let text), .registering(let text): name = text
        default: return []
        }
        guard let genre = ShelfGenre.guess(from: name, in: plan.genreSet) else { return [] }
        return Set(plan.floors.flatMap(\.shelves).filter { $0.genre == genre }.map(\.id))
    }

    /// 探しているもの（または見当）がある階。階ボタンに点を出す
    var markedLevels: Set<Int> {
        var ids = likelyShelfIDs
        if let targetItem { ids.insert(targetItem.shelfID) }
        return Set(ids.compactMap { plan.floor(containing: $0)?.level })
    }

    /// 「2F · 電池・電球 · 上段」
    func locationText(_ item: ShelfItem) -> String {
        guard let floor = plan.floor(containing: item.shelfID), let shelf = shelf(item.shelfID) else { return "" }
        return [floor.title, floor.label(for: shelf), item.tier?.title].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Floors

    func selectFloor(_ newLevel: Int) {
        guard plan.floors.contains(where: { $0.level == newLevel }) else { return }
        notice = nil
        level = newLevel
        if case .shelf = phase { phase = .idle }
    }

    // MARK: - Search

    /// 登録済みの商品から、入力に合うものを返す（いいねの多い順、新しい順）
    func matches(_ text: String) -> [ShelfItem] {
        let target = SearchText.normalize(text)
        guard !target.isEmpty else { return [] }
        return plan.items
            .filter {
                let name = SearchText.normalize($0.name)
                return name.contains(target) || (name.count >= 2 && target.contains(name))
            }
            .sorted {
                let a = SearchText.normalize($0.name) == target, b = SearchText.normalize($1.name) == target
                if a != b { return a }
                return ($0.likes, $0.registeredAt) > ($1.likes, $1.registeredAt)
            }
    }

    /// 候補に出す商品名（同じ名前はまとめる）
    var suggestions: [ShelfItem] {
        var seen = Set<String>()
        return matches(query).filter { seen.insert(SearchText.normalize($0.name)).inserted }
    }

    /// 同じ商品の、ほかの場所
    func otherPlaces(of item: ShelfItem) -> [ShelfItem] {
        let name = SearchText.normalize(item.name)
        return plan.items.filter { $0.id != item.id && SearchText.normalize($0.name) == name }
    }

    func queryChanged() {
        guard !isEditing else { return }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // 候補を選ぶと query も書き換わるので、その結果は消さない
        if let targetItem, targetItem.name == text { return }
        if text.isEmpty {
            phase = .idle
        } else {
            phase = suggestions.isEmpty ? .missing(text) : .suggesting
        }
    }

    func submitSearch() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let best = matches(text).first { show(best) } else { showMissing(text) }
    }

    /// 商品の棚まで案内する。たどり着けたので、組み立てた人にも1つ届く
    func show(_ item: ShelfItem) {
        guard let floor = plan.floor(containing: item.shelfID) else { return }
        query = item.name
        phase = .found(item.id)
        level = floor.level
        sendAutoLike(to: floor)
    }

    func showMissing(_ text: String) {
        phase = .missing(text)
        if !markedLevels.isEmpty, !markedLevels.contains(level), let best = markedLevels.max() { level = best }
    }

    func clearSearch() {
        query = ""
        phase = .idle
    }

    // MARK: - Tapping Shelves

    func tapShelf(_ id: UUID, at cell: GridCell) {
        guard let shelf = shelf(id) else { return }
        if case .registering(let name) = phase {
            if let added = addItem(name, to: shelf.id, at: cell) {
                query = added.name
                phase = .registered(added.id)
            }
            return
        }
        query = ""
        phase = phase == .shelf(id) ? .idle : .shelf(id)
    }

    // MARK: - Items

    func startRegistering(_ name: String) {
        guard !isUnreadable else { return }
        let clean = InputValidator.sanitizeText(name, maxLength: 40)
        guard !clean.isEmpty else { return }
        phase = .registering(clean)
    }

    @discardableResult
    func addItem(_ name: String, to shelfID: UUID, at cell: GridCell? = nil) -> ShelfItem? {
        guard !isUnreadable, let shelf = shelf(shelfID) else { return nil }
        let clean = InputValidator.sanitizeText(name, maxLength: 40)
        guard !clean.isEmpty else { return nil }
        // 同じ棚に同じ名前があれば、増やさずにそれを返す
        let key = SearchText.normalize(clean)
        if let existing = items(on: shelfID).first(where: { SearchText.normalize($0.name) == key }) { return existing }
        let item = ShelfItem(shelfID: shelfID, name: clean, cell: shelf.nearestCell(to: cell ?? shelf.centerCell),
                             registeredBy: user, registeredAt: now())
        plan.items.append(item)
        save()
        return item
    }

    /// 「単四電池、LED電球」のように区切って、まとめて足す。足せた数を返す
    @discardableResult
    func addItems(_ text: String, to shelfID: UUID, at cell: GridCell? = nil) -> Int {
        let before = plan.items.count
        for name in text.components(separatedBy: CharacterSet(charactersIn: "、,\n")) {
            addItem(name, to: shelfID, at: cell)
        }
        return plan.items.count - before
    }

    func setTier(_ tier: ShelfTier?, for id: UUID) {
        guard let i = plan.items.firstIndex(where: { $0.id == id }), isMine(plan.items[i].registeredBy) else { return }
        plan.items[i].tier = tier
        save()
    }

    /// 自分の登録だけ取り消せる
    func removeItem(_ id: UUID) {
        guard let item = item(id), isMine(item.registeredBy) else { return }
        plan.items.removeAll { $0.id == id }
        if targetItem == nil, phase == .registered(id) || phase == .found(id) { clearSearch() }
        save()
    }

    // MARK: - Likes

    func canLike(_ item: ShelfItem) -> Bool {
        !isMine(item.registeredBy) && itemLikesGiven[item.id, default: 0] < Self.likeLimit
    }

    /// 「あった！いいね」。何回でも押せる（1回の訪問で99まで）
    func like(_ id: UUID) {
        guard let i = plan.items.firstIndex(where: { $0.id == id }), canLike(plan.items[i]) else { return }
        plan.items[i].likes += 1
        itemLikesGiven[id, default: 0] += 1
        save()
    }

    func canLikeBuilder(of floor: FloorLevel) -> Bool {
        !isMine(floor.builder) && builderLikesGiven[floor.level, default: 0] < Self.likeLimit
    }

    /// この階を最初に組み立てた人へのいいね
    func likeBuilder() {
        guard let i = plan.floors.firstIndex(where: { $0.level == level }), canLikeBuilder(of: plan.floors[i]) else { return }
        plan.floors[i].builderLikes += 1
        builderLikesGiven[level, default: 0] += 1
        save()
    }

    /// 検索で棚にたどり着いたとき、自動で1つ届く。同じ人からは1つの階につき1日1回
    private func sendAutoLike(to floor: FloorLevel) {
        guard !isMine(floor.builder), let i = plan.floors.firstIndex(where: { $0.level == floor.level }) else { return }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: now())
        let today = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        let key = "\(floor.level)|\(user.id)"
        guard plan.autoLikeDays[key] != today else { return }
        plan.autoLikeDays[key] = today
        plan.floors[i].builderLikes += 1
        save()
    }

    // MARK: - Saving

    func save() {
        guard !isUnreadable else { return }
        do {
            try store.save(plan)
        } catch {
            notice = "保存できませんでした"
            SecureLogger.shared.warning("Floor plan could not be saved")
        }
    }

    func pushUndo(_ previous: FloorPlan) {
        undoStack.append(previous)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
    }

    /// 直す前の間取りを残す。戻す画面は V1 にはない
    func archive(_ previous: FloorPlan) {
        guard !previous.floors.isEmpty, previous.floors != plan.floors else { return }
        plan.history.append(LayoutSnapshot(savedAt: now(), floors: previous.floors, items: previous.items))
        if plan.history.count > Self.historyLimit { plan.history.removeFirst() }
    }
}
