//======================================================================
// MARK: - IsoPlanView.swift
// Purpose: 斜め上から見たミニチュア風の間取り（店の間取りと間取りづくりで共通）
// Path: DoCo/Features/StoreMap/IsoPlanView.swift
//======================================================================
import SwiftUI

// MARK: - Projection

/// マス目 ⇄ 画面の座標変換（2:1 の等角図）。3D の変形は使わず、計算で描いて当たり判定もする
struct IsoProjection: Equatable {
    var size: CGSize

    private static let kx: CGFloat = 0.866   // cos 30°
    private static let ky: CGFloat = 0.5     // sin 30°
    private var span: CGFloat { CGFloat(BuilderGrid.columns + BuilderGrid.rows) }

    /// 1マスの幅（pt）。上の余白は壁の高さぶん
    var cell: CGFloat {
        guard size.width > 0, size.height > 0 else { return 0 }
        return max(8, min(size.width / (span * Self.kx), (size.height - 70) / (span * Self.ky)))
    }

    /// マス目の左上 (0, 0) の画面位置
    var origin: CGPoint {
        let c = cell
        let w = span * Self.kx * c, h = span * Self.ky * c
        return CGPoint(x: (size.width - w) / 2 + CGFloat(BuilderGrid.rows) * Self.kx * c,
                       y: (size.height - h) / 2 + 26)
    }

    /// マス目の座標 (x, y) と高さ z を画面の点にする
    func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat = 0) -> CGPoint {
        let c = cell, o = origin
        return CGPoint(x: o.x + (x - y) * Self.kx * c, y: o.y + (x + y) * Self.ky * c - z)
    }

    /// 床の上の点を、マス目の座標に戻す
    func gridPoint(_ p: CGPoint) -> CGPoint {
        let c = cell, o = origin
        guard c > 0 else { return .zero }
        let dx = (p.x - o.x) / (Self.kx * c), dy = (p.y - o.y) / (Self.ky * c)
        return CGPoint(x: (dx + dy) / 2, y: (dy - dx) / 2)
    }

    /// 床のどのマスか。床の外なら nil
    func cell(at p: CGPoint) -> (column: Int, row: Int)? {
        let g = gridPoint(p)
        guard g.x >= 0, g.y >= 0, g.x < CGFloat(BuilderGrid.columns), g.y < CGFloat(BuilderGrid.rows) else { return nil }
        return (Int(g.x), Int(g.y))
    }

    func height(of kind: BuilderPartKind) -> CGFloat { kind.heightRatio * cell }

    /// 箱の外形（上面＋見えている2面を合わせた六角形）。タップの当たり判定に使う
    func silhouette(of part: BuilderPart) -> Path {
        let x0 = CGFloat(part.column), y0 = CGFloat(part.row)
        let x1 = x0 + CGFloat(part.kind.columns), y1 = y0 + CGFloat(part.kind.rows)
        let z = height(of: part.kind)
        var p = Path()
        p.addLines([point(x0, y0, z), point(x1, y0, z), point(x1, y0), point(x1, y1),
                    point(x0, y1), point(x0, y1, z)])
        p.closeSubpath()
        return p
    }

    /// 手前にあるものから順に見て、指の下の部品を探す
    func part(at p: CGPoint, in parts: [BuilderPart]) -> BuilderPart? {
        for part in IsoPlanView.paintOrder(parts).reversed() where silhouette(of: part).contains(p) {
            return part
        }
        return nil
    }
}

// MARK: - Plan View

struct IsoPlanView: View {
    let parts: [BuilderPart]
    let viewModel: StoreMapViewModel
    var showsGrid = false
    var highlightedID: UUID?
    var pickable = false

    @State private var dragStartPart: UUID?

    var body: some View {
        GeometryReader { geo in
            let proj = IsoProjection(size: geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(in: &ctx, proj: proj) }
                    .accessibilityHidden(true)
                if let id = highlightedID, let part = parts.first(where: { $0.id == id }) {
                    TargetPin()
                        .position(proj.point(CGFloat(part.column) + CGFloat(part.kind.columns) / 2,
                                             CGFloat(part.row) + CGFloat(part.kind.rows) / 2,
                                             proj.height(of: part.kind) + 26))
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap(at: $0.location, proj: proj, frame: geo.frame(in: .global)) })
            .simultaneousGesture(viewModel.isBuilding ? dragGesture(proj: proj, frame: geo.frame(in: .global)) : nil)
            .onAppear { viewModel.planProjection = proj; viewModel.planFrame = geo.frame(in: .global) }
            .onChange(of: geo.size) { _, s in viewModel.planProjection = IsoProjection(size: s) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewModel.planFrame = $0 }
        }
        .animation(.snappy, value: highlightedID)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: - Gestures

    private func tap(at p: CGPoint, proj: IsoProjection, frame: CGRect) {
        let hit = proj.part(at: p, in: parts)
        if viewModel.isBuilding {
            if let hit { viewModel.tapPart(hit.id) } else { viewModel.tapGrid(at: CGPoint(x: p.x + frame.minX, y: p.y + frame.minY)) }
        } else if pickable, let hit, hit.kind.isShelf {
            viewModel.tapShelf(hit)
        }
    }

    /// 置いた部品をつかんで動かす。マス目の外で離すと消える
    private func dragGesture(proj: IsoProjection, frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if dragStartPart == nil {
                    guard let hit = proj.part(at: value.startLocation, in: parts) else { return }
                    dragStartPart = hit.id
                }
                guard let id = dragStartPart, let part = parts.first(where: { $0.id == id }) else { return }
                viewModel.dragChanged(kind: part.kind, partID: id,
                                      location: CGPoint(x: value.location.x + frame.minX, y: value.location.y + frame.minY))
            }
            .onEnded { value in
                defer { dragStartPart = nil }
                guard dragStartPart != nil else { return }
                viewModel.dragEnded(at: CGPoint(x: value.location.x + frame.minX, y: value.location.y + frame.minY))
            }
    }

    // MARK: - Drawing

    /// 奥から手前へ描く順番
    static func paintOrder(_ parts: [BuilderPart]) -> [BuilderPart] {
        parts.sorted {
            let a = $0.column + $0.kind.columns + $0.row + $0.kind.rows
            let b = $1.column + $1.kind.columns + $1.row + $1.kind.rows
            return a == b ? $0.row < $1.row : a < b
        }
    }

    private func draw(in ctx: inout GraphicsContext, proj: IsoProjection) {
        let cols = CGFloat(BuilderGrid.columns), rows = CGFloat(BuilderGrid.rows)
        let slab = proj.cell * 0.35

        // 床の板（上面と、手前の厚み）
        ctx.fill(poly(proj.point(0, rows), proj.point(cols, rows), proj.point(cols, rows, -slab), proj.point(0, rows, -slab)),
                 with: .color(Color(red: 0.88, green: 0.88, blue: 0.86)))
        ctx.fill(poly(proj.point(cols, 0), proj.point(cols, rows), proj.point(cols, rows, -slab), proj.point(cols, 0, -slab)),
                 with: .color(Color(red: 0.81, green: 0.81, blue: 0.79)))
        ctx.fill(poly(proj.point(0, 0), proj.point(cols, 0), proj.point(cols, rows), proj.point(0, rows)),
                 with: .color(Color(red: 0.97, green: 0.97, blue: 0.96)))

        if showsGrid {
            var grid = Path()
            for c in 0...BuilderGrid.columns {
                grid.move(to: proj.point(CGFloat(c), 0)); grid.addLine(to: proj.point(CGFloat(c), rows))
            }
            for r in 0...BuilderGrid.rows {
                grid.move(to: proj.point(0, CGFloat(r))); grid.addLine(to: proj.point(cols, CGFloat(r)))
            }
            ctx.stroke(grid, with: .color(.black.opacity(0.07)), lineWidth: 0.7)
        }

        // ドラッグ中の置き場所（緑 = 置ける、橙 = 重なる）
        if let g = viewModel.ghost {
            let x0 = CGFloat(g.column), y0 = CGFloat(g.row)
            let x1 = x0 + CGFloat(g.kind.columns), y1 = y0 + CGFloat(g.kind.rows)
            let path = poly(proj.point(x0, y0), proj.point(x1, y0), proj.point(x1, y1), proj.point(x0, y1))
            let color: Color = g.fits ? .green : .orange
            ctx.fill(path, with: .color(color.opacity(0.18)))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
        }

        // 入口から目的の棚までのルート（床の上）
        if let id = highlightedID, let target = parts.first(where: { $0.id == id }) {
            var route = Path()
            route.addLines(routePoints(to: target).map { proj.point($0.x, $0.y) })
            ctx.stroke(route, with: .color(StoreMapStyle.accent),
                       style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [0.1, 10]))
        }

        for part in Self.paintOrder(parts) {
            drawBox(part, in: &ctx, proj: proj)
        }
    }

    private func drawBox(_ part: BuilderPart, in ctx: inout GraphicsContext, proj: IsoProjection) {
        let inset: CGFloat = 0.06
        let x0 = CGFloat(part.column) + inset, y0 = CGFloat(part.row) + inset
        let x1 = CGFloat(part.column + part.kind.columns) - inset, y1 = CGFloat(part.row + part.kind.rows) - inset
        let z = proj.height(of: part.kind)
        let colors = palette(for: part)
        let lifted = viewModel.drag?.partID == part.id
        var box = ctx
        if lifted { box.opacity = 0.25 }

        let front = poly(proj.point(x0, y1), proj.point(x1, y1), proj.point(x1, y1, z), proj.point(x0, y1, z))
        let right = poly(proj.point(x1, y0), proj.point(x1, y1), proj.point(x1, y1, z), proj.point(x1, y0, z))
        let top = poly(proj.point(x0, y0, z), proj.point(x1, y0, z), proj.point(x1, y1, z), proj.point(x0, y1, z))
        box.fill(front, with: .color(colors.front))
        box.fill(right, with: .color(colors.right))
        box.fill(top, with: .color(colors.top))
        if viewModel.editingPartID == part.id {
            box.stroke(top, with: .color(StoreMapStyle.accent), lineWidth: 3)
        } else if pickable && part.kind.isShelf {
            box.stroke(top, with: .color(StoreMapStyle.accent), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }

        let label = part.label
        if !label.isEmpty {
            let center = proj.point((x0 + x1) / 2, (y0 + y1) / 2, z)
            box.draw(Text(label).font(.system(size: max(8, proj.cell * 0.36), weight: .bold)).foregroundStyle(colors.text),
                     at: center)
        }
    }

    private struct BoxColors { let top: Color; let front: Color; let right: Color; let text: Color }

    private func palette(for part: BuilderPart) -> BoxColors {
        if part.id == highlightedID {
            return BoxColors(top: StoreMapStyle.accent, front: Color(red: 0.91, green: 0.68, blue: 0.0),
                             right: Color(red: 0.79, green: 0.58, blue: 0.0), text: Color(red: 0.29, green: 0.18, blue: 0.0))
        }
        if pickable && part.kind.isShelf {
            return BoxColors(top: StoreMapStyle.accentSoft, front: Color(red: 0.93, green: 0.88, blue: 0.70),
                             right: Color(red: 0.85, green: 0.79, blue: 0.60), text: StoreMapStyle.accentDeep)
        }
        switch part.kind {
        case .shelfH, .shelfV:
            return BoxColors(top: .white, front: Color(red: 0.86, green: 0.86, blue: 0.84),
                             right: Color(red: 0.77, green: 0.77, blue: 0.75), text: Color(red: 0.25, green: 0.27, blue: 0.30))
        case .fridge:
            return BoxColors(top: Color(red: 0.92, green: 0.95, blue: 1.0), front: Color(red: 0.81, green: 0.89, blue: 0.98),
                             right: Color(red: 0.71, green: 0.81, blue: 0.93), text: Color(red: 0.12, green: 0.31, blue: 0.54))
        case .register:
            return BoxColors(top: Color(red: 0.89, green: 0.89, blue: 0.88), front: Color(red: 0.80, green: 0.80, blue: 0.78),
                             right: Color(red: 0.74, green: 0.74, blue: 0.72), text: Color(red: 0.29, green: 0.31, blue: 0.34))
        case .wall:
            return BoxColors(top: Color(red: 0.96, green: 0.96, blue: 0.95), front: Color(red: 0.88, green: 0.88, blue: 0.86),
                             right: Color(red: 0.79, green: 0.79, blue: 0.77), text: .clear)
        case .entrance:
            return BoxColors(top: StoreMapStyle.ink, front: .black, right: .black, text: .white)
        }
    }

    /// 入口から棚の前の通路までの固定ルート（マス目の座標）。位置は測らないのでズレない
    private func routePoints(to shelf: BuilderPart) -> [CGPoint] {
        let ent = parts.first { $0.kind == .entrance }
        let start = ent.map { CGPoint(x: CGFloat($0.column) + CGFloat($0.kind.columns) / 2, y: CGFloat($0.row) + 0.5) }
            ?? CGPoint(x: CGFloat(BuilderGrid.columns) / 2, y: CGFloat(BuilderGrid.rows) - 0.5)
        if shelf.kind == .shelfV {
            let ax = CGFloat(shelf.column) + (shelf.column < BuilderGrid.columns / 2 ? 1.5 : -0.5)
            let ay = CGFloat(shelf.row) + 1.5
            return [start, CGPoint(x: start.x, y: ay), CGPoint(x: ax, y: ay)]
        }
        let ay = CGFloat(shelf.row) + 1.5
        return [start, CGPoint(x: start.x, y: ay), CGPoint(x: CGFloat(shelf.column) + CGFloat(shelf.kind.columns) / 2, y: ay)]
    }

    private func poly(_ pts: CGPoint...) -> Path {
        var p = Path()
        p.addLines(pts)
        p.closeSubpath()
        return p
    }

    private var accessibilitySummary: String {
        let names = parts.filter { $0.kind.isShelf }.map(\.label).joined(separator: "、")
        return "間取り。棚：\(names)"
    }
}

// MARK: - Pin

private struct TargetPin: View {
    var body: some View {
        VStack(spacing: -4) {
            Circle()
                .fill(StoreMapStyle.ink)
                .frame(width: 34, height: 34)
                .overlay(Image(systemName: "tag.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(StoreMapStyle.accent))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            Image(systemName: "triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(StoreMapStyle.ink)
                .rotationEffect(.degrees(180))
        }
    }
}

// MARK: - Part Tile

/// 部品の小さな見本（下のパレット・ドラッグ中に指につく影）
struct PartTile: View {
    let kind: BuilderPartKind
    let label: String

    var body: some View {
        RoundedRectangle(cornerRadius: kind == .entrance ? 6 : 4, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: kind == .entrance ? 6 : 4, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 1)
            )
            .overlay {
                if !label.isEmpty {
                    Text(label)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(kind == .entrance ? .white : StoreMapStyle.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                }
            }
            .shadow(color: .black.opacity(0.10), radius: 0, y: 2)
    }

    private var fill: Color {
        switch kind {
        case .shelfH, .shelfV: return .white
        case .fridge: return Color(red: 0.89, green: 0.94, blue: 1.0)
        case .register: return Color(red: 0.84, green: 0.84, blue: 0.82)
        case .wall: return Color(red: 0.90, green: 0.90, blue: 0.88)
        case .entrance: return StoreMapStyle.ink
        }
    }

    private var stroke: Color {
        switch kind {
        case .fridge: return Color(red: 0.72, green: 0.83, blue: 0.96)
        case .entrance: return .clear
        default: return Color(red: 0.78, green: 0.78, blue: 0.75)
        }
    }
}
