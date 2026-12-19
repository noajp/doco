//======================================================================
// MARK: - FloorCanvas.swift
// Purpose: 斜め上から見た1つの階。棚・入口・道順・ピンを描き、指の操作を受ける
// Path: DoCo/Features/FloorMap/FloorCanvas.swift
//======================================================================
import SwiftUI

struct FloorCanvas: View {
    let floor: FloorLevel
    let model: FloorMapModel

    /// 編集中は棚を低くして、奥のマスも指で狙えるようにする
    private var heightRatio: CGFloat { model.isEditing ? 0.3 : 0.9 }

    var body: some View {
        GeometryReader { geo in
            let proj = IsoProjection(size: geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(in: &ctx, proj: proj) }
                pin(proj)
                handles(proj)
            }
            .contentShape(Rectangle())
            .gesture(editGesture(proj), isEnabled: model.isEditing)
            .gesture(SpatialTapGesture().onEnded { tap(at: $0.location, proj: proj) }, isEnabled: !model.isEditing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(floor.title)のフロアマップ")
        .accessibilityChildren {
            ForEach(floor.orderedShelves) { shelf in
                Button(floor.label(for: shelf)) { accessibilityTap(shelf) }
            }
        }
    }

    private func accessibilityTap(_ shelf: Shelf) {
        if model.isEditing { model.selectedShelfID = shelf.id } else { model.tapShelf(shelf.id, at: shelf.centerCell) }
    }

    // MARK: - Pin & Handles

    @ViewBuilder private func pin(_ proj: IsoProjection) -> some View {
        if let item = model.targetItem, floor.shelves.contains(where: { $0.id == item.shelfID }) {
            let cell = item.cell
            FloorPin()
                .position(proj.point(CGFloat(cell.column) + 0.5, CGFloat(cell.row) + 0.5, height(proj) + 24))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func handles(_ proj: IsoProjection) -> some View {
        if model.isEditing, let shelf = floor.shelves.first(where: { $0.id == model.selectedShelfID }) {
            ForEach(ShelfCorner.allCases, id: \.self) { corner in
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(StoreMapStyle.accent, lineWidth: 4))
                    .frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                    .position(handlePoint(corner, of: shelf.rect, proj: proj))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func handlePoint(_ corner: ShelfCorner, of rect: GridRect, proj: IsoProjection) -> CGPoint {
        proj.point(CGFloat(corner.isRight ? rect.column + rect.width : rect.column),
                   CGFloat(corner.isFront ? rect.row + rect.depth : rect.row), height(proj))
    }

    private func height(_ proj: IsoProjection) -> CGFloat { heightRatio * proj.cell }

    // MARK: - Gestures

    private func editGesture(_ proj: IsoProjection) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if model.editDrag == nil {
                    let corner = corner(at: value.startLocation, proj: proj)
                    let start = editCell(at: value.startLocation, proj: proj)
                    guard corner != nil || start.isInside else { return }
                    model.beginDrag(at: start.clamped, corner: corner)
                }
                model.continueDrag(to: editCell(at: value.location, proj: proj))
            }
            .onEnded { _ in model.endDrag() }
    }

    /// 棚の上面を触ったときは、見えている棚のマスを優先する
    private func editCell(at point: CGPoint, proj: IsoProjection) -> GridCell {
        if let hit = shelfCell(at: point, proj: proj) { return hit.cell }
        let g = proj.gridPoint(point)
        return GridCell(column: Int(floor(g.x)), row: Int(floor(g.y)))
    }

    private func floor(_ value: CGFloat) -> CGFloat { value.rounded(.down) }

    /// 選んでいる棚のつまみ。小さい棚でも真ん中をつかんで動かせるよう、中心のほうが近ければ移動にする
    private func corner(at point: CGPoint, proj: IsoProjection) -> ShelfCorner? {
        guard let rect = floor.shelves.first(where: { $0.id == model.selectedShelfID })?.rect else { return nil }
        func gap(_ p: CGPoint) -> CGFloat { hypot(p.x - point.x, p.y - point.y) }
        let center = proj.point(CGFloat(rect.column) + CGFloat(rect.width) / 2,
                                CGFloat(rect.row) + CGFloat(rect.depth) / 2, height(proj))
        let nearest = ShelfCorner.allCases.min {
            gap(handlePoint($0, of: rect, proj: proj)) < gap(handlePoint($1, of: rect, proj: proj))
        }
        guard let nearest else { return nil }
        let distance = gap(handlePoint(nearest, of: rect, proj: proj))
        return distance < 24 && distance < gap(center) ? nearest : nil
    }

    private func tap(at point: CGPoint, proj: IsoProjection) {
        guard let hit = shelfCell(at: point, proj: proj) else {
            if case .shelf = model.phase { model.clearSearch() }
            return
        }
        model.tapShelf(hit.shelf.id, at: hit.cell)
    }

    /// 手前にある箱から順に見て、指の下の棚とマスを探す
    private func shelfCell(at point: CGPoint, proj: IsoProjection) -> (shelf: Shelf, cell: GridCell)? {
        let z = height(proj)
        for (shelf, cell) in paintOrder().reversed() where silhouette(of: cell, z: z, proj: proj).contains(point) {
            return (shelf, cell)
        }
        return nil
    }

    private func silhouette(of cell: GridCell, z: CGFloat, proj: IsoProjection) -> Path {
        let x = CGFloat(cell.column), y = CGFloat(cell.row)
        return polygon(proj.point(x, y, z), proj.point(x + 1, y, z), proj.point(x + 1, y),
                       proj.point(x + 1, y + 1), proj.point(x, y + 1), proj.point(x, y + 1, z))
    }

    // MARK: - Drawing

    /// 奥のマスから手前のマスへ。棚の大きさが違っても前後が入れ替わらないよう、マスごとに並べる
    private func paintOrder() -> [(shelf: Shelf, cell: GridCell)] {
        floor.shelves
            .flatMap { shelf in shelf.rect.cells.map { (shelf: shelf, cell: $0) } }
            .sorted { ($0.cell.column + $0.cell.row, $0.cell.row) < ($1.cell.column + $1.cell.row, $1.cell.row) }
    }

    private func draw(in ctx: inout GraphicsContext, proj: IsoProjection) {
        drawFloor(in: &ctx, proj: proj)
        drawEntrance(in: &ctx, proj: proj)
        drawRoute(in: &ctx, proj: proj)
        let likely = model.likelyShelfIDs
        for (shelf, cell) in paintOrder() {
            drawCell(cell, of: shelf, look: look(of: shelf, likely: likely), in: &ctx, proj: proj)
        }
        for shelf in floor.shelves { drawLabel(shelf, in: &ctx, proj: proj) }
    }

    private func drawFloor(in ctx: inout GraphicsContext, proj: IsoProjection) {
        let cols = CGFloat(BuilderGrid.columns), rows = CGFloat(BuilderGrid.rows)
        let slab = proj.cell * 0.35, wall = proj.cell * 1.5
        ctx.fill(polygon(proj.point(0, rows), proj.point(cols, rows), proj.point(cols, rows, -slab), proj.point(0, rows, -slab)),
                 with: .color(Color(red: 0.86, green: 0.86, blue: 0.84)))
        ctx.fill(polygon(proj.point(cols, 0), proj.point(cols, rows), proj.point(cols, rows, -slab), proj.point(cols, 0, -slab)),
                 with: .color(Color(red: 0.79, green: 0.79, blue: 0.77)))
        // 奥の2面の壁。どちらが奥か分かるための飾りで、データは持たない
        ctx.fill(polygon(proj.point(0, 0), proj.point(cols, 0), proj.point(cols, 0, wall), proj.point(0, 0, wall)),
                 with: .color(Color(red: 0.93, green: 0.93, blue: 0.92)))
        ctx.fill(polygon(proj.point(0, 0), proj.point(0, rows), proj.point(0, rows, wall), proj.point(0, 0, wall)),
                 with: .color(Color(red: 0.90, green: 0.90, blue: 0.885)))
        ctx.fill(polygon(proj.point(0, 0), proj.point(cols, 0), proj.point(cols, rows), proj.point(0, rows)),
                 with: .color(Color(red: 0.97, green: 0.97, blue: 0.96)))

        guard model.isEditing else { return }
        var grid = Path()
        for c in 0...BuilderGrid.columns {
            grid.move(to: proj.point(CGFloat(c), 0)); grid.addLine(to: proj.point(CGFloat(c), rows))
        }
        for r in 0...BuilderGrid.rows {
            grid.move(to: proj.point(0, CGFloat(r))); grid.addLine(to: proj.point(cols, CGFloat(r)))
        }
        ctx.stroke(grid, with: .color(.black.opacity(0.10)), lineWidth: 0.7)
    }

    private func drawEntrance(in ctx: inout GraphicsContext, proj: IsoProjection) {
        let x = CGFloat(floor.entrance.column), y = CGFloat(floor.entrance.row), inset: CGFloat = 0.04
        ctx.fill(polygon(proj.point(x + inset, y + inset), proj.point(x + 1 - inset, y + inset),
                         proj.point(x + 1 - inset, y + 1 - inset), proj.point(x + inset, y + 1 - inset)),
                 with: .color(StoreMapStyle.ink))
        ctx.draw(Text(floor.entranceLabel).font(.system(size: max(8, proj.cell * 0.42), weight: .bold)).foregroundStyle(.white),
                 at: proj.point(x + 0.5, y + 0.5))
    }

    private func drawRoute(in ctx: inout GraphicsContext, proj: IsoProjection) {
        guard let item = model.targetItem, floor.shelves.contains(where: { $0.id == item.shelfID }) else { return }
        // 入口のマスは文字があるので、その次のマスから描く
        let points = floor.route(to: item.cell).dropFirst().map { proj.point(CGFloat($0.column) + 0.5, CGFloat($0.row) + 0.5) }
        guard points.count > 1 else { return }
        var route = Path()
        route.addLines(points)
        ctx.stroke(route, with: .color(StoreMapStyle.accent),
                   style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [0.1, 9]))
    }

    private struct Look { let top: Color; let front: Color; let right: Color; let edge: Color }

    private func look(of shelf: Shelf, likely: Set<UUID>) -> Look {
        if model.targetItem?.shelfID == shelf.id {
            return Look(top: StoreMapStyle.accent, front: Color(red: 0.91, green: 0.68, blue: 0.0),
                        right: Color(red: 0.79, green: 0.58, blue: 0.0), edge: Color(red: 0.70, green: 0.50, blue: 0.0))
        }
        let picked = model.phase == .shelf(shelf.id) || (model.isEditing && model.selectedShelfID == shelf.id)
        if picked || likely.contains(shelf.id) {
            return Look(top: StoreMapStyle.accentSoft, front: Color(red: 0.93, green: 0.88, blue: 0.70),
                        right: Color(red: 0.85, green: 0.79, blue: 0.60), edge: StoreMapStyle.accent)
        }
        return Look(top: .white, front: Color(red: 0.86, green: 0.86, blue: 0.84),
                    right: Color(red: 0.77, green: 0.77, blue: 0.75), edge: Color(red: 0.70, green: 0.70, blue: 0.68))
    }

    /// 棚の1マスぶん。同じ棚どうしが接する面と線は描かないので、1つの箱に見える
    private func drawCell(_ cell: GridCell, of shelf: Shelf, look: Look, in ctx: inout GraphicsContext, proj: IsoProjection) {
        let x = CGFloat(cell.column), y = CGFloat(cell.row), z = height(proj)
        let rect = shelf.rect
        let isRight = cell.column == rect.column + rect.width - 1, isFront = cell.row == rect.row + rect.depth - 1
        func face(_ path: Path, _ color: Color) {
            ctx.fill(path, with: .color(color))
            // 同じ色の細い線で、マスの継ぎ目のすき間を埋める
            ctx.stroke(path, with: .color(color), lineWidth: 0.6)
        }
        if isFront {
            face(polygon(proj.point(x, y + 1), proj.point(x + 1, y + 1), proj.point(x + 1, y + 1, z), proj.point(x, y + 1, z)), look.front)
        }
        if isRight {
            face(polygon(proj.point(x + 1, y), proj.point(x + 1, y + 1), proj.point(x + 1, y + 1, z), proj.point(x + 1, y, z)), look.right)
        }
        face(polygon(proj.point(x, y, z), proj.point(x + 1, y, z), proj.point(x + 1, y + 1, z), proj.point(x, y + 1, z)), look.top)

        var edges = Path()
        func edge(_ a: CGPoint, _ b: CGPoint) { edges.move(to: a); edges.addLine(to: b) }
        if cell.row == rect.row { edge(proj.point(x, y, z), proj.point(x + 1, y, z)) }
        if cell.column == rect.column { edge(proj.point(x, y, z), proj.point(x, y + 1, z)) }
        if isFront { edge(proj.point(x, y + 1, z), proj.point(x + 1, y + 1, z)) }
        if isRight { edge(proj.point(x + 1, y, z), proj.point(x + 1, y + 1, z)) }
        ctx.stroke(edges, with: .color(look.edge), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    private func drawLabel(_ shelf: Shelf, in ctx: inout GraphicsContext, proj: IsoProjection) {
        guard !shelf.name.isEmpty else { return }
        let rect = shelf.rect
        let center = proj.point(CGFloat(rect.column) + CGFloat(rect.width) / 2,
                                CGFloat(rect.row) + CGFloat(rect.depth) / 2, height(proj))
        let text = shelf.name.count > 8 ? "\(shelf.name.prefix(7))…" : shelf.name
        let font = Font.system(size: max(10, proj.cell * 0.5), weight: .bold)
        // 小さい棚では文字が隣にはみ出すので、白いふちで読めるようにする
        for offset in [CGSize(width: -1, height: 0), CGSize(width: 1, height: 0), CGSize(width: 0, height: -1), CGSize(width: 0, height: 1)] {
            ctx.draw(Text(text).font(font).foregroundStyle(.white.opacity(0.8)),
                     at: CGPoint(x: center.x + offset.width, y: center.y + offset.height))
        }
        ctx.draw(Text(text).font(font).foregroundStyle(StoreMapStyle.ink), at: center)
    }

    private func polygon(_ points: CGPoint...) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

// MARK: - Pin

private struct FloorPin: View {
    var body: some View {
        VStack(spacing: -4) {
            Circle()
                .fill(StoreMapStyle.ink)
                .frame(width: 32, height: 32)
                .overlay(Image(systemName: "tag.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(StoreMapStyle.accent))
            Image(systemName: "triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(StoreMapStyle.ink)
                .rotationEffect(.degrees(180))
        }
        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
    }
}
