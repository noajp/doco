//======================================================================
// MARK: - FloorMapView.swift
// Purpose: 地図でお店を押すと開く、全画面のフロアマップ
// Path: DoCo/Features/FloorMap/FloorMapView.swift
//======================================================================
import SwiftUI
import MapKit

// MARK: - Place

/// 地図で選んだお店
struct FloorMapPlace: Identifiable {
    let id: String
    let name: String
    /// 住所や「マップで開く」に使う Apple マップ側の情報
    var feature: MapFeature?

    /// フロアマップを開くのはお店だけ。公園や飲食店は今までどおり吹き出しを出す（服の店は .store に入る）
    private static let storeCategories: Set<MKPointOfInterestCategory> = [.store, .foodMarket, .pharmacy, .bakery]

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init?(feature: MapFeature) {
        guard feature.kind == .pointOfInterest, let category = feature.pointOfInterestCategory,
              Self.storeCategories.contains(category) else { return nil }
        let name = InputValidator.sanitizeText(feature.title ?? "", maxLength: 40)
        self.init(id: String(format: "poi:%.5f,%.5f", feature.coordinate.latitude, feature.coordinate.longitude),
                  name: name.isEmpty ? "このお店" : name)
        self.feature = feature
    }
}

// MARK: - View

struct FloorMapView: View {
    let place: FloorMapPlace

    @Environment(\.dismiss) private var dismiss
    @State private var model: FloorMapModel
    @State private var mapItem: MKMapItem?
    @State private var renamingFloor = false
    @State private var floorNameDraft = ""
    @State private var confirmingFloorDelete = false
    @State private var floorCardHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool

    init(place: FloorMapPlace, user: FloorMapUser, store: FloorPlanStore = FloorPlanStore()) {
        self.place = place
        _model = State(initialValue: FloorMapModel(placeKey: place.id, storeName: place.name, user: user, store: store))
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            if model.isEditing { editingBanner } else { searchField }
            floorCard
            FloorMapPanel(model: model)
        }
        .background(StoreMapStyle.canvas.ignoresSafeArea())
        // 白い画面なので、端末がダークモードでも文字色を固定する
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
        .animation(.snappy, value: model.isEditing)
        .sensoryFeedback(.impact(weight: .light), trigger: model.itemLikesGiven)
        .sensoryFeedback(.impact(weight: .light), trigger: model.builderLikesGiven)
        .onChange(of: model.query) { _, _ in model.queryChanged() }
        .task { await loadMapItem() }
        .sheet(item: namingShelf) { shelf in
            ShelfDetailSheet(shelf: shelf, model: model)
        }
        .alert("\(FloorLevel.title(for: model.level))の名前", isPresented: $renamingFloor) {
            TextField("例：日用品", text: $floorNameDraft)
            Button("保存") { model.renameFloor(floorNameDraft) }
            Button("キャンセル", role: .cancel) {}
        }
        .confirmationDialog("\(FloorLevel.title(for: model.level))を削除しますか？",
                            isPresented: $confirmingFloorDelete, titleVisibility: .visible) {
            Button("この階を削除", role: .destructive) { model.deleteFloor() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この階の棚と、登録した商品も消えます。")
        }
    }

    private var namingShelf: Binding<Shelf?> {
        Binding(get: { model.shelf(model.namingShelfID) }, set: { if $0 == nil { model.namingShelfID = nil } })
    }

    private func loadMapItem() async {
        guard let feature = place.feature else { return }
        mapItem = try? await MKMapItemRequest(feature: feature).mapItem
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                model.finishEditing()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(StoreMapStyle.ink)
                    .frame(width: 44, height: 44)
                    .softCard(radius: 22)
            }
            .accessibilityLabel("閉じる")

            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(StoreMapStyle.ink)
                    .lineLimit(1)
                Text(mapItem?.address?.shortAddress ?? "フロアマップ")
                    .font(.system(size: 12))
                    .foregroundStyle(StoreMapStyle.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.isEditing {
                iconButton("arrow.uturn.backward", "取り消す") { model.undo() }
                    .disabled(!model.canUndo)
                    .opacity(model.canUndo ? 1 : 0.3)
                capsuleButton("完成") { model.finishEditing() }
            } else {
                if let mapItem {
                    iconButton("arrow.triangle.turn.up.right.diamond", "マップで開く") { mapItem.openInMaps() }
                }
                if !model.isUnreadable {
                    capsuleButton("編集") {
                        searchFocused = false
                        model.startEditing()
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func iconButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(StoreMapStyle.ink)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private func capsuleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(StoreMapStyle.ink, in: Capsule())
        }
    }

    private var editingBanner: some View {
        Label(model.isFirstBuilder ? "あなたが最初の1人です。店内を作りましょう" : "間取りを直しています", systemImage: "square.and.pencil")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(StoreMapStyle.accentDeep)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(StoreMapStyle.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(StoreMapStyle.secondary)
            TextField("店内で探す（全フロア）", text: $model.query)
                .font(.system(size: 16))
                .foregroundStyle(StoreMapStyle.ink)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { model.submitSearch() }
            if !model.query.isEmpty {
                Button { model.clearSearch() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(StoreMapStyle.secondary.opacity(0.6))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("検索をクリア")
            }
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(height: 48)
        .softCard(radius: 16)
        .padding(.horizontal, 16)
    }

    // MARK: - Floor

    /// キーボードが出ていて間取りが狭い。間取りに重なるものを減らす
    private var isFloorCardShort: Bool { floorCardHeight < 260 }

    private var floorCard: some View {
        ZStack(alignment: .topTrailing) {
            if let floor = model.currentFloor {
                FloorCanvas(floor: floor, model: model)
                    .padding(.horizontal, 8).padding(.top, isFloorCardShort ? 4 : 40).padding(.bottom, isFloorCardShort ? 4 : 30)
                    .id(floor.level)
                    .transition(.opacity)
                floorTitle(floor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isFloorCardShort {
                    builderBadge(floor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                FloorColumn(model: model)
                    .padding(10)
            }
        }
        .animation(.snappy, value: model.level)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { floorCardHeight = $0 }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .softCard(radius: 24)
        .padding(.horizontal, 16)
    }

    @ViewBuilder private func floorTitle(_ floor: FloorLevel) -> some View {
        if model.isEditing {
            Menu {
                Button("階の名前を変える", systemImage: "pencil") {
                    floorNameDraft = floor.name
                    renamingFloor = true
                }
                Button("この階を削除", systemImage: "trash", role: .destructive) { confirmingFloorDelete = true }
                    .disabled(!model.canDeleteFloor)
            } label: {
                HStack(spacing: 6) {
                    Text(floor.title).font(.system(size: 17, weight: .heavy, design: .rounded))
                    Text(floor.name.isEmpty ? "名前をつける" : floor.name).font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(StoreMapStyle.ink)
                .padding(.horizontal, 14).frame(height: 44)
                .background(StoreMapStyle.canvas, in: Capsule())
            }
            .padding(10)
        } else {
            HStack(spacing: 6) {
                Text(floor.title).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(StoreMapStyle.ink)
                Text(floor.name).font(.system(size: 13, weight: .medium)).foregroundStyle(StoreMapStyle.secondary)
            }
            .padding(.horizontal, 18).frame(height: 44).padding(.top, 10)
        }
    }

    /// 最初に組み立てた人。何回でもいいねできる（自分の階には押せない）
    @ViewBuilder private func builderBadge(_ floor: FloorLevel) -> some View {
        if !model.isEditing {
            let canLike = model.canLikeBuilder(of: floor)
            Button { model.likeBuilder() } label: {
                HStack(spacing: 6) {
                    Text("組み立てた人：\(model.displayName(floor.builder))").lineLimit(1)
                    Image(systemName: "hand.thumbsup.fill")
                        .foregroundStyle(StoreMapStyle.accent)
                        .symbolEffect(.bounce, value: floor.builderLikes)
                    Text("\(floor.builderLikes)").monospacedDigit().contentTransition(.numericText())
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(canLike ? .white : StoreMapStyle.ink)
                .padding(.horizontal, 14).frame(height: 44)
                .background(canLike ? StoreMapStyle.ink : StoreMapStyle.canvas, in: Capsule())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(canLike)
            .animation(.snappy, value: floor.builderLikes)
            .padding(10)
            .accessibilityLabel("組み立てた人：\(model.displayName(floor.builder))。いいね \(floor.builderLikes)")
            .accessibilityHint(canLike ? "押すといいねを送ります" : "")
        }
    }
}

// MARK: - Floor Column

/// 右側に縦に並ぶ階の切り替え。編集中は上下に「階を追加」が出る
private struct FloorColumn: View {
    let model: FloorMapModel

    var body: some View {
        VStack(spacing: 2) {
            if model.isEditing, let upper = model.nextUpperLevel { addButton(upper) }
            ViewThatFits(in: .vertical) {
                floorButtons
                ScrollView(showsIndicators: false) { floorButtons }
            }
            if model.isEditing, let lower = model.nextLowerLevel { addButton(lower) }
        }
        .padding(4)
        .fixedSize(horizontal: true, vertical: false)
        .softCard(radius: 16)
    }

    private var floorButtons: some View {
        VStack(spacing: 2) {
            ForEach(model.floors) { floor in
                let selected = floor.level == model.level
                let marked = model.markedLevels.contains(floor.level)
                Button { model.selectFloor(floor.level) } label: {
                    Text(floor.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? .white : StoreMapStyle.ink)
                        .frame(width: 48, height: 44)
                        .background(selected ? StoreMapStyle.ink : .clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if marked { Circle().fill(StoreMapStyle.accent).frame(width: 9, height: 9).padding(5) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityHint(marked ? "探している商品はこの階です" : "")
            }
        }
    }

    private func addButton(_ level: Int) -> some View {
        Button { model.addFloor(level) } label: {
            VStack(spacing: 1) {
                Image(systemName: "plus").font(.system(size: 12, weight: .heavy))
                Text(FloorLevel.title(for: level)).font(.system(size: 10, weight: .bold, design: .rounded))
            }
            .foregroundStyle(StoreMapStyle.accentDeep)
            .frame(width: 48, height: 44)
            .background(StoreMapStyle.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(FloorLevel.title(for: level))を追加")
    }
}
