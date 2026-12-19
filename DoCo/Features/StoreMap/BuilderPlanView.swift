//======================================================================
// MARK: - BuilderPlanView.swift
// Purpose: 間取りづくりのマス目。部品をドラッグ＆ドロップで並べて店内を埋めていく
// Path: DoCo/Features/StoreMap/BuilderPlanView.swift
//======================================================================
import SwiftUI

struct BuilderPlanView: View {
    let viewModel: StoreMapViewModel

    var body: some View {
        GeometryReader { geo in
            let cw = geo.size.width / CGFloat(BuilderGrid.columns)
            let rh = geo.size.height / CGFloat(BuilderGrid.rows)

            ZStack(alignment: .topLeading) {
                grid(size: geo.size, cw: cw, rh: rh)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .global) { viewModel.tapGrid(at: $0) }

                if let g = viewModel.ghost {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill((g.fits ? Color.green : Color.orange).opacity(0.15))
                        .strokeBorder(g.fits ? Color.green : Color.orange, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                        .frame(width: CGFloat(g.kind.columns) * cw, height: CGFloat(g.kind.rows) * rh)
                        .offset(x: CGFloat(g.column) * cw, y: CGFloat(g.row) * rh)
                        .allowsHitTesting(false)
                }

                ForEach(viewModel.parts) { part in
                    PartTile(kind: part.kind, label: part.label, isEditing: viewModel.editingPartID == part.id)
                        .opacity(viewModel.drag?.partID == part.id ? 0.3 : 1)
                        .frame(width: CGFloat(part.kind.columns) * cw - 4, height: CGFloat(part.kind.rows) * rh - 4)
                        .contentShape(Rectangle())
                        .onTapGesture { viewModel.tapPart(part.id) }
                        .gesture(
                            DragGesture(minimumDistance: 4, coordinateSpace: .global)
                                .onChanged { viewModel.dragChanged(kind: part.kind, partID: part.id, location: $0.location) }
                                .onEnded { viewModel.dragEnded(at: $0.location) }
                        )
                        .offset(x: CGFloat(part.column) * cw + 2, y: CGFloat(part.row) * rh + 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(part.label)
                        .accessibilityHint(part.kind.isShelf ? "タップで看板の文字を入力。ドラッグで移動、外に出すと削除" : "ドラッグで移動、外に出すと削除")
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewModel.planFrame = $0 }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(StoreMapStyle.indoorWall, lineWidth: 2.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("間取りのマス目")
    }

    private func grid(size: CGSize, cw: CGFloat, rh: CGFloat) -> some View {
        ZStack {
            StoreMapStyle.indoorFloor
            Path { p in
                for c in 1..<BuilderGrid.columns {
                    p.move(to: CGPoint(x: CGFloat(c) * cw, y: 0))
                    p.addLine(to: CGPoint(x: CGFloat(c) * cw, y: size.height))
                }
                for r in 1..<BuilderGrid.rows {
                    p.move(to: CGPoint(x: 0, y: CGFloat(r) * rh))
                    p.addLine(to: CGPoint(x: size.width, y: CGFloat(r) * rh))
                }
            }
            .stroke(StoreMapStyle.indoorWall.opacity(0.6), lineWidth: 0.5)
        }
    }
}

// MARK: - Palette

/// 下のカードに並べる部品。ドラッグでマス目へ、タップで「選んでからマス目をタップ」
struct BuilderPalette: View {
    let viewModel: StoreMapViewModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(BuilderPartKind.allCases) { kind in
                let selected = viewModel.tool == kind
                VStack(spacing: 6) {
                    PartTile(kind: kind, label: "")
                        .frame(width: CGFloat(kind.columns) * 9 + 4, height: CGFloat(kind.rows) * 8 + 2)
                        .frame(height: 28)
                    Text(kind.title)
                        .font(.system(size: 11, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(StoreMapStyle.ink)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(selected ? StoreMapStyle.accentSoft : StoreMapStyle.canvas,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? StoreMapStyle.accent : .clear, lineWidth: 2))
                .contentShape(Rectangle())
                .onTapGesture { viewModel.toggleTool(kind) }
                .gesture(
                    DragGesture(minimumDistance: 4, coordinateSpace: .global)
                        .onChanged { viewModel.dragChanged(kind: kind, partID: nil, location: $0.location) }
                        .onEnded { viewModel.dragEnded(at: $0.location) }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.title)
                .accessibilityHint("選んでからマス目をタップすると置けます")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

// MARK: - Drag Preview

/// 指についてくる部品。画面全体に重ねて、global 座標の位置に描く
struct BuilderDragPreview: View {
    let viewModel: StoreMapViewModel

    var body: some View {
        GeometryReader { geo in
            if let drag = viewModel.drag, viewModel.planFrame.width > 0 {
                let origin = geo.frame(in: .global).origin
                let cw = viewModel.planFrame.width / CGFloat(BuilderGrid.columns)
                let rh = viewModel.planFrame.height / CGFloat(BuilderGrid.rows)
                let label = viewModel.parts.first { $0.id == drag.partID }?.label ?? drag.kind.shortLabel
                PartTile(kind: drag.kind, label: label)
                    .frame(width: CGFloat(drag.kind.columns) * cw, height: CGFloat(drag.kind.rows) * rh)
                    .scaleEffect(1.08)
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    .position(x: drag.location.x - origin.x, y: drag.location.y - origin.y)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
