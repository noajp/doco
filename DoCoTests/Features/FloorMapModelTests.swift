//======================================================================
// MARK: - FloorMapModelTests.swift
// Purpose: フロアマップの棚・階・商品・検索・いいね・保存を検証
// Path: DoCoTests/Features/FloorMapModelTests.swift
//======================================================================

import XCTest
@testable import DoCo

@MainActor
final class FloorMapModelTests: XCTestCase {

    private var store: FloorPlanStore!
    private let me = FloorMapUser(id: "me", name: "")
    private let other = FloorMapUser(id: "other", name: "ゆうさん")

    override func setUp() {
        super.setUp()
        store = FloorPlanStore(directory: .temporaryDirectory.appending(path: "FloorMapTests-\(UUID().uuidString)"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.directory)
        super.tearDown()
    }

    private func makeModel(_ key: String = "shop", name: String = "テスト店", user: FloorMapUser? = nil,
                           now: @escaping () -> Date = Date.init) -> FloorMapModel {
        FloorMapModel(placeKey: key, storeName: name, user: user ?? me, store: store, now: now)
    }

    private func cell(_ column: Int, _ row: Int) -> GridCell { GridCell(column: column, row: row) }

    @discardableResult
    private func drag(_ model: FloorMapModel, _ from: GridCell, _ to: GridCell, corner: ShelfCorner? = nil) -> UUID? {
        model.beginDrag(at: from, corner: corner)
        model.continueDrag(to: to)
        model.endDrag()
        return model.selectedShelfID
    }

    private func rect(_ model: FloorMapModel, _ id: UUID?) -> GridRect? { model.shelf(id)?.rect }

    // MARK: - Shelves

    func testDraggingDiagonallyMakesOneRectangleAndAsksItsName() {
        let model = makeModel()
        XCTAssertTrue(model.isFirstBuilder)
        let id = drag(model, cell(5, 4), cell(2, 3))
        XCTAssertEqual(rect(model, id), GridRect(column: 2, row: 3, width: 4, depth: 2))
        XCTAssertEqual(model.namingShelfID, id)
    }

    func testShelfStopsBeforeOverlappingAnother() {
        let model = makeModel()
        let first = drag(model, cell(5, 2), cell(7, 2))
        model.selectedShelfID = nil
        model.beginDrag(at: cell(2, 2))
        model.continueDrag(to: cell(4, 2))
        model.continueDrag(to: cell(6, 2))
        XCTAssertNotNil(model.notice)
        model.endDrag()
        XCTAssertEqual(rect(model, model.selectedShelfID), GridRect(column: 2, row: 2, width: 3, depth: 1))
        XCTAssertEqual(rect(model, first), GridRect(column: 5, row: 2, width: 3, depth: 1))
        XCTAssertEqual(model.plan.shelfCount, 2)
    }

    func testResizeKeepsOppositeCornerAndPullsItemsInside() throws {
        let model = makeModel()
        let id = try XCTUnwrap(drag(model, cell(2, 2), cell(6, 2)))
        model.addItem("靴下", to: id, at: cell(6, 2))
        drag(model, cell(6, 2), cell(3, 3), corner: .frontRight)
        XCTAssertEqual(rect(model, id), GridRect(column: 2, row: 2, width: 2, depth: 2))
        XCTAssertEqual(model.items(on: id).first?.cell, cell(3, 2))
    }

    func testMovingAShelfMovesItsItemsAndStaysOnTheFloor() throws {
        let model = makeModel()
        let id = try XCTUnwrap(drag(model, cell(2, 2), cell(4, 2)))
        model.addItem("靴下", to: id, at: cell(4, 2))
        drag(model, cell(3, 2), cell(5, 4))
        XCTAssertEqual(rect(model, id), GridRect(column: 4, row: 4, width: 3, depth: 1))
        XCTAssertEqual(model.items(on: id).first?.cell, cell(6, 4))
        drag(model, cell(5, 4), cell(99, 4))
        XCTAssertEqual(rect(model, id)?.column, BuilderGrid.columns - 3)
    }

    func testTappingFloorWhileSelectedOnlyDeselects() {
        let model = makeModel()
        drag(model, cell(2, 2), cell(4, 2))
        model.beginDrag(at: cell(7, 7))
        model.endDrag()
        XCTAssertNil(model.selectedShelfID)
        XCTAssertEqual(model.plan.shelfCount, 1)
    }

    func testEntranceMovesButNotOntoAShelf() {
        let model = makeModel()
        drag(model, cell(2, 2), cell(4, 2))
        let start = cell(4, BuilderGrid.rows - 1)
        drag(model, start, cell(7, 9))
        XCTAssertEqual(model.currentFloor?.entrance, cell(7, 9))
        drag(model, cell(7, 9), cell(3, 2))
        XCTAssertEqual(model.currentFloor?.entrance, cell(7, 9))
    }

    func testOneDragIsOneUndo() throws {
        let model = makeModel()
        let id = try XCTUnwrap(drag(model, cell(2, 2), cell(6, 4)))
        model.addItem("靴下", to: id)
        model.deleteShelf(id)
        XCTAssertTrue(model.plan.items.isEmpty)
        model.undo()
        XCTAssertEqual(model.items(on: id).count, 1)
        model.undo()
        XCTAssertEqual(model.plan.shelfCount, 0)
    }

    // MARK: - Floors

    func testFloorsSkipZeroAndFillGaps() {
        let model = makeModel()
        [2, 3, -1, 0, 2].forEach(model.addFloor)
        XCTAssertEqual(model.floors.map(\.title), ["3F", "2F", "1F", "B1F"])
        model.selectFloor(2)
        model.deleteFloor()
        XCTAssertEqual(model.nextUpperLevel, 2)
        XCTAssertEqual(model.nextLowerLevel, -2)
    }

    func testEmptyFloorsAreDroppedWhenFinished() {
        let model = makeModel()
        model.addFloor(2)
        model.addFloor(3)
        drag(model, cell(2, 2), cell(4, 2))
        model.finishEditing()
        XCTAssertEqual(model.floors.map(\.title), ["3F", "1F"])
        XCTAssertTrue(makeModel("empty").isFirstBuilder)
    }

    func testBuilderStaysTheFirstPersonAfterSomeoneElseEdits() {
        let first = makeModel(user: other)
        drag(first, cell(2, 2), cell(4, 2))
        first.finishEditing()

        let second = makeModel()
        second.startEditing()
        second.addFloor(2)
        drag(second, cell(2, 2), cell(4, 2))
        second.selectFloor(1)
        drag(second, cell(2, 5), cell(4, 5))
        second.finishEditing()
        XCTAssertEqual(second.plan.floors.first { $0.level == 1 }?.builder, other)
        XCTAssertEqual(second.plan.floors.first { $0.level == 2 }?.builder, me)
        XCTAssertEqual(second.plan.history.last?.floors, first.plan.floors)
    }

    // MARK: - Route

    func testRouteWalksAroundShelves() {
        var floor = FloorLevel(level: 1, builder: me)
        floor.shelves = [Shelf(rect: GridRect(column: 1, row: 5, width: 9, depth: 1)),
                         Shelf(rect: GridRect(column: 4, row: 2, width: 2, depth: 1))]
        let route = floor.route(to: cell(4, 2))
        XCTAssertEqual(route.first, floor.entrance)
        XCTAssertEqual(route.last?.distance(to: cell(4, 2)), 1)
        XCTAssertTrue(route.allSatisfy { floor.shelf(at: $0) == nil })
        XCTAssertTrue(zip(route, route.dropFirst()).allSatisfy { $0.distance(to: $1) == 1 })
        floor.shelves[0].rect = GridRect(column: 0, row: 5, width: 10, depth: 1)
        XCTAssertTrue(floor.route(to: cell(4, 2)).isEmpty)
    }

    // MARK: - Search & Items

    private func sampleModel(now: @escaping () -> Date = Date.init) throws -> FloorMapModel {
        try store.save(FloorMapSample.plan())
        return makeModel(FloorMapSample.placeKey, now: now)
    }

    func testSearchFindsAcrossFloorsIgnoringWidthAndKana() throws {
        let model = try sampleModel()
        model.query = "ギュウニュウ"
        XCTAssertTrue(model.matches("ぎゅうにゅう").isEmpty)
        XCTAssertEqual(model.matches("単三").first?.name, "単三電池")
        model.query = "単三電池"
        model.submitSearch()
        XCTAssertEqual(model.level, 2)
        XCTAssertEqual(model.targetItem.map(model.locationText), "2F · 電池・電球 · 中段")
        XCTAssertEqual(SearchText.normalize("ＬＥＤらいと"), SearchText.normalize("ledライト"))
    }

    func testMissingItemPointsAtShelvesOfTheSameGenreThenRegisters() throws {
        let model = try sampleModel()
        model.query = "乾電池"
        model.submitSearch()
        XCTAssertEqual(model.phase, .missing("乾電池"))
        XCTAssertEqual(model.markedLevels, [2])
        XCTAssertEqual(model.level, 2)
        let shelf = try XCTUnwrap(model.likelyShelfIDs.first)
        model.startRegistering("乾電池")
        model.tapShelf(shelf, at: cell(8, 5))
        XCTAssertEqual(model.targetItem?.name, "乾電池")
        XCTAssertEqual(model.targetItem?.cell, cell(8, 5))
        XCTAssertEqual(model.targetItem?.registeredBy, me)
    }

    func testSameItemElsewhereIsAddedNotReplaced() throws {
        let model = try sampleModel()
        let milk = try XCTUnwrap(model.matches("牛乳").first)
        let another = try XCTUnwrap(model.plan.floors[0].shelves.first { $0.id != milk.shelfID })
        model.addItem("牛乳", to: another.id)
        XCTAssertEqual(model.otherPlaces(of: milk).map(\.shelfID), [another.id])
        XCTAssertEqual(model.addItems("お茶、コーラ,  、お茶", to: another.id), 2)
    }

    func testNumberIsOnlyUsedForUnnamedShelves() {
        var floor = FloorLevel(level: 2, builder: me)
        floor.shelves = [Shelf(rect: GridRect(column: 1, row: 1, width: 2, depth: 1), name: "靴下"),
                         Shelf(rect: GridRect(column: 5, row: 1, width: 2, depth: 1))]
        XCTAssertEqual(floor.shelves.map(floor.label), ["靴下", "2番の棚"])
    }

    func testGenreGuess() {
        XCTAssertEqual(GenreSet.guess(storeName: "ユニクロ 吉祥寺店"), .clothes)
        XCTAssertEqual(ShelfGenre.guess(from: "靴下", in: .clothes), .underwear)
        XCTAssertEqual(ShelfGenre.guess(from: "単三電池", in: .grocery), .electronics)
        XCTAssertNil(ShelfGenre.guess(from: "靴下", in: .homeCenter))
    }

    // MARK: - Likes

    func testItemLikesAreRepeatableUpToTheLimitAndNotForOwnItems() throws {
        let model = try sampleModel()
        let item = try XCTUnwrap(model.matches("単三電池").first)
        for _ in 0..<150 { model.like(item.id) }
        XCTAssertEqual(model.item(item.id)?.likes, item.likes + 99)
        let mine = try XCTUnwrap(model.addItem("LED電球", to: item.shelfID))
        model.like(mine.id)
        XCTAssertEqual(model.item(mine.id)?.likes, 0)
    }

    func testFindingAnItemLikesTheBuilderOncePerDay() throws {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        let model = try sampleModel(now: { date })
        let item = try XCTUnwrap(model.matches("単三電池").first)
        func likes() -> Int { model.plan.floors.first { $0.level == 2 }?.builderLikes ?? -1 }
        let before = likes()
        model.show(item)
        model.show(item)
        XCTAssertEqual(likes(), before + 1)
        date.addTimeInterval(86_400)
        model.show(item)
        XCTAssertEqual(likes(), before + 2)
        model.likeBuilder()
        model.likeBuilder()
        XCTAssertEqual(likes(), before + 4)
    }

    func testOwnFloorCannotBeLiked() {
        let model = makeModel()
        drag(model, cell(2, 2), cell(4, 2))
        model.finishEditing()
        model.likeBuilder()
        XCTAssertEqual(model.currentFloor?.builderLikes, 0)
    }

    // MARK: - Storage

    func testPlanIsSavedPerStore() {
        let model = makeModel("a")
        let id = drag(model, cell(2, 2), cell(4, 2))!
        model.updateShelf(id, name: "靴下", genre: .underwear, genreSet: .clothes)
        model.addItem("五本指ソックス", to: id)
        model.finishEditing()
        XCTAssertEqual(makeModel("a").plan.floors, model.plan.floors)
        XCTAssertEqual(makeModel("a").plan.items.map(\.name), ["五本指ソックス"])
        XCTAssertTrue(makeModel("b").isFirstBuilder)
    }

    func testUnreadablePlanIsNotOverwritten() throws {
        let model = makeModel()
        drag(model, cell(2, 2), cell(4, 2))
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil).first)
        let broken = Data("broken".utf8)
        try broken.write(to: file)
        let reopened = makeModel()
        XCTAssertTrue(reopened.isUnreadable)
        XCTAssertFalse(reopened.isEditing)
        reopened.startEditing()
        reopened.finishEditing()
        XCTAssertEqual(try Data(contentsOf: file), broken)
    }
}
