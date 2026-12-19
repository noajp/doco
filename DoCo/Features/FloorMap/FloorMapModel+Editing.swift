//======================================================================
// MARK: - FloorMapModel+Editing.swift
// Purpose: 間取りづくり（棚を作る・大きさを変える・動かす、入口、階の追加と削除、取り消し）
// Path: DoCo/Features/FloorMap/FloorMapModel+Editing.swift
//======================================================================
import Foundation

extension FloorMapModel {

    // MARK: - Editing Mode

    var canUndo: Bool { !undoStack.isEmpty }
    var canDeleteFloor: Bool { plan.floors.count > 1 }
    /// まだ間取りがない店で、最初の1人として作っている
    var isFirstBuilder: Bool { isEditing && editStart?.floors.isEmpty == true }

    /// 次に足せる上の階（抜けている階があれば、そこを先に埋める）
    var nextUpperLevel: Int? {
        (1...Self.highestLevel).first { l in !plan.floors.contains { $0.level == l } }
    }
    var nextLowerLevel: Int? {
        (1...(-Self.lowestLevel)).map { -$0 }.first { l in !plan.floors.contains { $0.level == l } }
    }

    func startEditing() {
        guard !isUnreadable, !isEditing else { return }
        clearSearch()
        notice = nil
        selectedShelfID = nil
        undoStack = []
        editStart = plan
        isEditing = true
        if plan.floors.isEmpty {
            plan.floors = [FloorLevel(level: 1, builder: user)]
            level = 1
        }
    }

    /// 棚が1つもない階は残さない（1F は、ほかの階に棚があれば残す）
    func finishEditing() {
        guard isEditing else { return }
        endDrag()
        isEditing = false
        selectedShelfID = nil
        namingShelfID = nil
        notice = nil
        undoStack = []
        if plan.shelfCount == 0 {
            plan.floors = []
        } else {
            plan.floors.removeAll { $0.shelves.isEmpty && $0.level != 1 }
        }
        if currentFloor == nil { level = plan.floors.contains { $0.level == 1 } ? 1 : (plan.floors.first?.level ?? 1) }
        if let editStart, editStart != plan {
            archive(editStart)
            save()
        }
        editStart = nil
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        namingShelfID = nil
        notice = nil
        plan = previous
        if shelf(selectedShelfID) == nil { selectedShelfID = nil }
        if currentFloor == nil { level = plan.floors.first?.level ?? 1 }
        save()
    }

    /// 取り消せる変更は、指で動かす操作以外はここを通す
    private func edit(_ change: (inout FloorPlan) -> Void) {
        let before = plan
        change(&plan)
        guard plan != before else { return }
        pushUndo(before)
        save()
    }

    // MARK: - Floors

    func addFloor(_ newLevel: Int) {
        guard isEditing, newLevel != 0, (Self.lowestLevel...Self.highestLevel).contains(newLevel),
              !plan.floors.contains(where: { $0.level == newLevel }) else { return }
        notice = nil
        selectedShelfID = nil
        edit { $0.floors.append(FloorLevel(level: newLevel, builder: user)) }
        level = newLevel
    }

    func renameFloor(_ name: String) {
        let clean = InputValidator.sanitizeText(name, maxLength: 20)
        edit { plan in
            guard let i = plan.floors.firstIndex(where: { $0.level == level }) else { return }
            plan.floors[i].name = clean
        }
    }

    func deleteFloor() {
        guard isEditing, canDeleteFloor, let floor = currentFloor else { return }
        selectedShelfID = nil
        let removed = Set(floor.shelves.map(\.id))
        edit { plan in
            plan.floors.removeAll { $0.level == floor.level }
            plan.items.removeAll { removed.contains($0.shelfID) }
        }
        level = plan.floors.min { abs($0.level - floor.level) < abs($1.level - floor.level) }?.level ?? 1
    }

    // MARK: - Dragging

    /// 指が床に触れた。つまみ → 大きさ、棚 → 移動、入口 → 入口の移動、空いた床 → 新しい棚
    func beginDrag(at cell: GridCell, corner: ShelfCorner? = nil) {
        guard isEditing, editDrag == nil, let floor = currentFloor else { return }
        notice = nil
        dragBefore = plan
        dragLast = cell
        dragMoved = false
        if let corner, let selected = shelf(selectedShelfID) {
            editDrag = .resize(shelf: selected.id, anchor: selected.rect.cornerCell(corner.opposite))
        } else if let shelf = floor.shelf(at: cell) {
            editDrag = .move(shelf: shelf.id, grabbed: cell, original: shelf.rect)
        } else if cell == floor.entrance {
            editDrag = .entrance
        } else {
            let shelf = Shelf(rect: GridRect(from: cell, to: cell))
            editDrag = .create(shelf: shelf.id, anchor: cell)
            updateFloor { $0.shelves.append(shelf) }
        }
    }

    /// 置けない大きさや位置のときは、最後に置けた形のままにする
    func continueDrag(to raw: GridCell) {
        let cell = raw.clamped
        guard let editDrag, let floor = currentFloor, cell != dragLast else { return }
        dragLast = cell
        dragMoved = true
        switch editDrag {
        case .create(let id, let anchor), .resize(let id, let anchor):
            setRect(GridRect(from: anchor, to: cell), of: id)
        case .move(let id, let grabbed, let original):
            setRect(original.movedInside(column: original.column + cell.column - grabbed.column,
                                         row: original.row + cell.row - grabbed.row), of: id)
        case .entrance:
            let fits = floor.shelf(at: cell) == nil
            notice = fits ? nil : "棚の上には置けません"
            if fits { updateFloor { $0.entrance = cell } }
        }
    }

    /// 指が離れた。1回の操作が、取り消しの1回分になる
    func endDrag() {
        guard let before = dragBefore, let drag = editDrag else { return }
        let moved = dragMoved
        editDrag = nil
        dragBefore = nil
        dragLast = nil
        notice = nil
        switch drag {
        case .create(let id, _):
            // 棚を選んでいるときに床を軽くタップしたら、新しく作らず選択をやめるだけ
            if !moved, selectedShelfID != nil {
                plan = before
                selectedShelfID = nil
                return
            }
            selectedShelfID = id
            namingShelfID = id
        case .move(let id, _, let original):
            selectedShelfID = id
            if let rect = shelf(id)?.rect {
                moveItems(of: id, columns: rect.column - original.column, rows: rect.row - original.row)
            }
        case .resize(let id, _):
            moveItems(of: id, columns: 0, rows: 0)
        case .entrance:
            break
        }
        guard plan != before else { return }
        pushUndo(before)
        save()
    }

    private func setRect(_ rect: GridRect, of id: UUID) {
        guard let floor = currentFloor else { return }
        guard floor.fits(rect, ignoring: id) else {
            notice = "ほかの棚や入口に重なります"
            return
        }
        notice = nil
        updateFloor { floor in
            guard let i = floor.shelves.firstIndex(where: { $0.id == id }) else { return }
            floor.shelves[i].rect = rect
        }
    }

    /// 商品を棚と一緒に動かす。棚が縮んで外に出た商品は、いちばん近いマスへ寄せる
    private func moveItems(of id: UUID, columns: Int, rows: Int) {
        guard let shelf = shelf(id) else { return }
        for i in plan.items.indices where plan.items[i].shelfID == id {
            let cell = plan.items[i].cell
            plan.items[i].cell = shelf.nearestCell(to: GridCell(column: cell.column + columns, row: cell.row + rows))
        }
    }

    private func updateFloor(_ change: (inout FloorLevel) -> Void) {
        guard let i = plan.floors.firstIndex(where: { $0.level == level }) else { return }
        change(&plan.floors[i])
    }

    // MARK: - Shelf Details

    func updateShelf(_ id: UUID, name: String, genre: ShelfGenre?, genreSet: GenreSet) {
        let clean = InputValidator.sanitizeText(name, maxLength: 20)
        let apply: (inout FloorPlan) -> Void = { plan in
            plan.genreSet = genreSet
            for f in plan.floors.indices {
                guard let s = plan.floors[f].shelves.firstIndex(where: { $0.id == id }) else { continue }
                plan.floors[f].shelves[s].name = clean
                plan.floors[f].shelves[s].genre = genre
            }
        }
        if isEditing {
            edit(apply)
        } else {
            let before = plan
            apply(&plan)
            guard plan != before else { return }
            archive(before)
            save()
        }
    }

    func deleteShelf(_ id: UUID) {
        guard isEditing else { return }
        namingShelfID = nil
        selectedShelfID = nil
        let lost = items(on: id).count
        edit { plan in
            for f in plan.floors.indices { plan.floors[f].shelves.removeAll { $0.id == id } }
            plan.items.removeAll { $0.shelfID == id }
        }
        notice = lost > 0 ? "棚と一緒に商品\(lost)件を消しました。矢印で戻せます" : nil
    }
}
