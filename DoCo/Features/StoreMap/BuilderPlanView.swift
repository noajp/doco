//======================================================================
// MARK: - BuilderPlanView.swift
// Purpose: 間取りづくりの部品パレットと、ドラッグ中に指につく影
// Path: DoCo/Features/StoreMap/BuilderPlanView.swift
//======================================================================
import SwiftUI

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
            if let drag = viewModel.drag {
                let origin = geo.frame(in: .global).origin
                let label = viewModel.parts.first { $0.id == drag.partID }?.label ?? drag.kind.title
                Text(label.isEmpty ? drag.kind.title : label)
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(StoreMapStyle.ink)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    // 指で隠れないよう、少し上に出す
                    .position(x: drag.location.x - origin.x, y: drag.location.y - origin.y - 40)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
