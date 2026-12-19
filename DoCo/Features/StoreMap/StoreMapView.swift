//======================================================================
// MARK: - StoreMapView.swift
// Purpose: 地図1枚の売場UI。街の地図で店をタップすると、その上に店内の間取りが開く
// Path: DoCo/Features/StoreMap/StoreMapView.swift
//======================================================================
import SwiftUI
import MapKit

struct StoreMapView: View {
    /// サインイン後のメイン画面として使うときだけ、設定（アカウント・ログアウト）への入口を出す
    var showsSettings = false

    @State private var viewModel = StoreMapViewModel()
    @FocusState private var searchFocused: Bool
    @State private var showingSettings = false
    @State private var showingAuth = false
    /// 下のカードの高さ（ホームインジケータの分を含む）。地図の「Apple Maps」ロゴと「Legal」をカードの上に出すのに使う
    @State private var bottomCardHeight: CGFloat = 0

    var body: some View {
        ZStack {
            map
            if viewModel.openStore != nil {
                Color.white.opacity(0.45)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            VStack(spacing: 12) {
                if let store = viewModel.openStore {
                    storeHeader(store)
                    storeBody
                        // 間取りと下のカードの間に、地図の「Apple Maps」ロゴと「Legal」が見える隙間をあける
                        .padding(.bottom, 20)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                    StoreSheet(viewModel: viewModel)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { bottomCardHeight = $0 }
                } else {
                    cityHeader
                    Spacer()
                    citySheet
                        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { bottomCardHeight = $0 }
                }
            }
            .animation(.smooth(duration: 0.45), value: viewModel.openStoreID)
        }
        .overlay { BuilderDragPreview(viewModel: viewModel) }
        .onChange(of: viewModel.mapSelection) { _, selection in viewModel.handleSelection(selection) }
        .onChange(of: viewModel.query) { _, _ in viewModel.searchChanged() }
        .sensoryFeedback(.impact(weight: .light), trigger: viewModel.likesGiven)
        .sensoryFeedback(.success, trigger: viewModel.phase == .registered)
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView(isPresented: $showingSettings, showingAuth: $showingAuth)
            }
        }
    }

    // MARK: - Map

    private var map: some View {
        Map(position: $viewModel.camera, selection: $viewModel.mapSelection) {
            ForEach(viewModel.stores.filter { !$0.isApplePOI || $0.hasLayout }) { store in
                Annotation(store.name, coordinate: store.coordinate, anchor: .bottom) {
                    StorePin(store: store, isOpen: viewModel.openStoreID == store.id)
                }
                .tag(MapSelection(store.id))
                .annotationTitles(.hidden)
            }
        }
        // Apple マップにもともとあるお店のアイコンも出して、タップできるようにする
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted,
                            pointsOfInterest: .including([.store, .pharmacy, .foodMarket, .bakery])))
        // 既定のコンパスが上のステータスバーと重なるので出さない
        .mapControls { }
        // Apple Maps のロゴと Legal リンクは隠してはいけないので、下のカードの分だけ地図の安全領域を広げる
        .safeAreaPadding(.bottom, bottomCardHeight)
        .ignoresSafeArea()
    }

    // MARK: - City

    private var cityHeader: some View {
        HStack(spacing: 10) {
            Text("DoCo")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(StoreMapStyle.ink)
            Text("地図のお店をタップすると中が見られます")
                .font(.system(size: 13))
                .foregroundStyle(StoreMapStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            LikesBadge(count: viewModel.receivedLikes)
            if showsSettings {
                Button { showingSettings = true } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(StoreMapStyle.ink)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("設定")
            }
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .frame(height: 52)
        .softCard(radius: 26)
        .padding(.horizontal, 16)
    }

    private var citySheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Capsule().fill(StoreMapStyle.line).frame(width: 40, height: 5).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 2) {
                Text("近くのお店")
                    .font(.system(size: 20, weight: .bold))
                Text("店内の間取りは、来た人みんなで作っています")
                    .font(.system(size: 13))
                    .foregroundStyle(StoreMapStyle.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.stores.filter { !$0.isApplePOI }) { store in
                        Button { viewModel.openStore(store.id) } label: { StoreCard(store: store) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 26)
        // 背景だけを画面の下端まで伸ばす（中身はホームインジケータの上に残す）
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(StoreMapStyle.surface)
                .shadow(color: StoreMapStyle.cardShadow, radius: 20, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: - Store

    private func storeHeader(_ store: MockStore) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button { searchFocused = false; viewModel.closeStore() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(StoreMapStyle.ink)
                        .frame(width: 46, height: 46)
                        .softCard(radius: 23)
                }
                .accessibilityLabel("街の地図に戻る")

                HStack(spacing: 8) {
                    Circle().fill(store.tint).frame(width: 10, height: 10)
                    Text(store.name).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let floor = viewModel.currentFloor {
                        Text("\(floor.id) \(floor.name)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(StoreMapStyle.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .softCard(radius: 23)
            }

            if viewModel.isBuilding {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                    Text("間取りづくり中 · あなたが最初の1人です")
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(StoreMapStyle.accentDeep)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(StoreMapStyle.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                searchField
            }
        }
        .padding(.horizontal, 16)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(StoreMapStyle.secondary)
            TextField("店内で探す（全フロア）", text: $viewModel.query)
                .font(.system(size: 16))
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
            if !viewModel.query.isEmpty {
                Button { viewModel.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(StoreMapStyle.secondary.opacity(0.6))
                }
                .accessibilityLabel("検索をクリア")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .softCard(radius: 16)
    }

    private var storeBody: some View {
        ZStack(alignment: .topTrailing) {
            if let floor = viewModel.currentFloor {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(red: 0.985, green: 0.985, blue: 0.99), Color(red: 0.945, green: 0.95, blue: 0.955)],
                                   startPoint: .top, endPoint: .bottom)
                    Text("\(floor.id)  \(floor.name)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(StoreMapStyle.secondary)
                        .padding(.leading, 16).padding(.top, 14)
                    IsoPlanView(parts: floor.parts, viewModel: viewModel,
                                showsGrid: viewModel.isBuilding,
                                highlightedID: viewModel.targetShelfOnCurrentFloor?.id,
                                pickable: viewModel.phase == .registering)
                        .padding(.horizontal, 8).padding(.top, 30).padding(.bottom, 8)
                        .id(floor.id)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .softCard(radius: 24)
            }
            FloorSwitcher(viewModel: viewModel)
                .padding(10)
        }
        .animation(.snappy, value: viewModel.floorID)
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Floor Switcher

/// Apple マップの屋内表示と同じく、右側に縦に並べる
private struct FloorSwitcher: View {
    let viewModel: StoreMapViewModel

    var body: some View {
        VStack(spacing: 2) {
            ForEach(viewModel.floors) { floor in
                let selected = floor.id == viewModel.currentFloor?.id
                let hasTarget = viewModel.target?.floorID == floor.id && !selected
                Button { viewModel.floorID = floor.id } label: {
                    Text(floor.id)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? .white : StoreMapStyle.ink)
                        .frame(width: 44, height: 44)
                        .background(selected ? StoreMapStyle.ink : .clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if hasTarget {
                                Circle().fill(StoreMapStyle.accent).frame(width: 9, height: 9).padding(5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityHint(Text(hasTarget ? "探している商品はこのフロアです" : ""))
            }
        }
        .padding(4)
        .softCard(radius: 16)
    }
}

// MARK: - Pins & Cards

private struct StorePin: View {
    let store: MockStore
    let isOpen: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if isOpen {
                    Circle().fill(StoreMapStyle.accent.opacity(0.35)).frame(width: 74, height: 74)
                }
                Circle()
                    .fill(store.hasLayout ? StoreMapStyle.ink : .white)
                    .frame(width: 44, height: 44)
                    .overlay(Circle().strokeBorder(store.hasLayout ? .white : StoreMapStyle.ink, lineWidth: 3))
                    .overlay(
                        Image(systemName: store.hasLayout ? "storefront.fill" : "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(store.hasLayout ? .white : StoreMapStyle.ink)
                    )
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            }
            .frame(width: 74, height: 74)
            VStack(spacing: 0) {
                Text(store.name).font(.system(size: 12, weight: .bold)).foregroundStyle(StoreMapStyle.ink)
                Text(store.hasLayout ? "\(store.itemCount)商品" : "間取りなし · 最初の1人に")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(StoreMapStyle.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.white.opacity(0.95), in: Capsule())
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(store.name)の店内を見る")
    }
}

private struct StoreCard: View {
    let store: MockStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: store.hasLayout ? "storefront.fill" : "plus.square.dashed")
                    .foregroundStyle(store.hasLayout ? StoreMapStyle.ink : StoreMapStyle.accentDeep)
                Text(store.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
            }
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(store.hasLayout ? StoreMapStyle.secondary : StoreMapStyle.accentDeep)
        }
        .padding(14)
        .frame(width: 200, alignment: .leading)
        .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var subtitle: String {
        guard let floors = store.floors else { return "間取りなし · 最初の1人になる" }
        return "\(floors.count)フロア · \(store.itemCount)商品 · 貢献者\(store.contributorCount)人"
    }
}

struct LikesBadge: View {
    let count: Int
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "hand.thumbsup.fill").foregroundStyle(StoreMapStyle.accent)
            Text("\(count)").monospacedDigit()
        }
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(StoreMapStyle.ink, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("もらったいいね \(count)")
    }
}

#Preview {
    StoreMapView()
}
