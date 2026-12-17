//======================================================================
// MARK: - FloorPlanView.swift
// Purpose: 建物の上に開く店内の間取り（棚・ルート・目的地のピン）
// Path: DoCo/Features/StoreMap/FloorPlanView.swift
//======================================================================
import SwiftUI

struct FloorPlanView: View {
    let floor: StoreFloor
    let viewModel: StoreMapViewModel

    private let plan = FloorPlanGeometry.size

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / plan.width, geo.size.height / plan.height)
            ZStack(alignment: .topLeading) {
                floorBase
                checkout
                ForEach(floor.shelves) { shelf in
                    ShelfButton(shelf: shelf, look: look(for: shelf)) { viewModel.tapShelf(shelf) }
                        .frame(width: shelf.frame.width, height: shelf.frame.height)
                        .position(x: shelf.frame.midX, y: shelf.frame.midY)
                }
                if let target = viewModel.targetShelfOnCurrentFloor {
                    Path { $0.addLines(routePoints(to: target)) }
                        .stroke(StoreMapStyle.accent,
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [0.1, 10]))
                        .allowsHitTesting(false)
                    TargetPin()
                        .position(x: target.frame.midX, y: max(18, target.frame.minY - 24))
                        .allowsHitTesting(false)
                        .transition(.scale.combined(with: .opacity))
                }
                startLabel
            }
            .frame(width: plan.width, height: plan.height)
            .scaleEffect(scale, anchor: .center)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(.snappy, value: viewModel.targetShelfOnCurrentFloor)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(floor.id)の間取り")
    }

    // MARK: - Pieces

    private var floorBase: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(StoreMapStyle.indoorFloor)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(StoreMapStyle.indoorWall, lineWidth: 2.5)
            )
            .overlay(alignment: .topLeading) {
                Text("\(floor.id)  \(floor.name)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(StoreMapStyle.secondary)
                    .padding(.leading, 14).padding(.top, 16)
            }
            .frame(width: plan.width, height: plan.height)
    }

    private var checkout: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 5).fill(StoreMapStyle.indoorWall).frame(width: 34, height: 20)
                }
            }
            Text("レジ").font(.system(size: 10)).foregroundStyle(StoreMapStyle.secondary)
        }
        .position(x: 59, y: 352)
        .accessibilityHidden(true)
    }

    private var startLabel: some View {
        Text(floor.startLabel)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).frame(height: 26)
            .background(StoreMapStyle.ink, in: Capsule())
            .position(x: FloorPlanGeometry.start.x, y: FloorPlanGeometry.start.y + 6)
    }

    // MARK: - Route

    /// 入口（エスカレーター）から棚の前までの固定ルート。位置は測らないのでズレない
    private func routePoints(to shelf: StoreShelf) -> [CGPoint] {
        let start = FloorPlanGeometry.start
        let f = shelf.frame
        if shelf.isVertical {
            let ax = f.minX < 150 ? f.maxX + 10 : f.minX - 10
            return [start, CGPoint(x: start.x, y: 318), CGPoint(x: ax, y: 318), CGPoint(x: ax, y: f.midY)]
        }
        let ay = f.maxY + 14
        return [start, CGPoint(x: start.x, y: ay), CGPoint(x: f.midX, y: ay)]
    }

    // MARK: - Shelf Look

    private func look(for shelf: StoreShelf) -> ShelfButton.Look {
        switch viewModel.phase {
        case .buildTemplate, .buildNames:
            if viewModel.isEditing(shelf) { return .editing }
            return shelf.name.isEmpty ? .unnamed : .normal
        case .registering:
            return .pickable
        default:
            if viewModel.targetShelfOnCurrentFloor?.id == shelf.id {
                return viewModel.registeredItem != nil ? .registered : .target
            }
            return .normal
        }
    }
}

// MARK: - Shelf Button

/// Apple マップの屋内表示に寄せた、平らで細い線の棚
private struct ShelfButton: View {
    enum Look { case normal, target, registered, pickable, unnamed, editing }

    let shelf: StoreShelf
    let look: Look
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(top)
                    .overlay(border)
                    .shadow(color: look == .target || look == .registered ? StoreMapStyle.accent.opacity(0.55) : .clear,
                            radius: 8)
                label
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shelf.label)
    }

    @ViewBuilder private var label: some View {
        let text = Text(shelf.label)
            .font(.system(size: 11, weight: look == .normal || look == .unnamed || look == .pickable ? .medium : .bold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        if shelf.isVertical {
            text.fixedSize().rotationEffect(.degrees(90))
        } else {
            text.padding(.horizontal, 4)
        }
    }

    private var top: Color {
        switch look {
        case .normal: return .white
        case .target, .registered: return StoreMapStyle.accent
        case .pickable: return StoreMapStyle.accentSoft
        case .unnamed: return .white
        case .editing: return StoreMapStyle.ink
        }
    }

    private var stroke: Color {
        switch look {
        case .target, .registered: return StoreMapStyle.accentDeep.opacity(0.35)
        case .editing: return StoreMapStyle.ink
        default: return StoreMapStyle.shelfStroke
        }
    }

    private var foreground: Color {
        switch look {
        case .editing: return .white
        case .target, .registered, .pickable: return StoreMapStyle.accentDeep
        case .unnamed: return StoreMapStyle.secondary
        case .normal: return Color(red: 0.25, green: 0.27, blue: 0.30)
        }
    }

    @ViewBuilder private var border: some View {
        switch look {
        case .pickable:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(StoreMapStyle.accent, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        case .unnamed:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(StoreMapStyle.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        default:
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(stroke, lineWidth: 1)
        }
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
