//======================================================================
// MARK: - FloorMapPanel.swift
// Purpose: フロアマップの下のシート。状況に合わせて中身だけが変わる
// Path: DoCo/Features/FloorMap/FloorMapPanel.swift
//======================================================================
import SwiftUI

struct FloorMapPanel: View {
    let model: FloorMapModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            // 中身の高さに合わせ、残りは間取りに使う
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            .foregroundStyle(StoreMapStyle.ink)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                    .fill(StoreMapStyle.surface)
                    .shadow(color: StoreMapStyle.cardShadow, radius: 20, y: -4)
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    @ViewBuilder private var content: some View {
        if model.isUnreadable {
            heading("フロアマップを読み込めませんでした", "保存したデータが壊れている可能性があります。上書きを防ぐため、編集と登録はできません。")
        } else if model.isEditing {
            editing
        } else {
            switch model.phase {
            case .idle: idle
            case .suggesting: suggesting
            case .found(let id): if let item = model.item(id) { found(item) }
            case .missing(let name): missing(name)
            case .registering(let name): registering(name)
            case .registered(let id): if let item = model.item(id) { registered(item) }
            case .shelf(let id): if let shelf = model.shelf(id) { shelfDetail(shelf) }
            }
        }
    }

    // MARK: - Parts

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 18, weight: .bold)).lineLimit(2)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(StoreMapStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chips(_ items: [ShelfItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    Button { model.show(item) } label: { Chip(text: item.name) }.buttonStyle(.plain)
                }
            }
        }
        .scrollClipDisabled()
    }

    // MARK: - Editing

    @ViewBuilder private var editing: some View {
        if let shelf = model.shelf(model.selectedShelfID), let floor = model.currentFloor {
            heading(shelf.name.isEmpty ? floor.label(for: shelf) : shelf.name,
                    model.notice ?? "角の丸を引くと大きさ、棚をつかむと位置が変わります。")
            HStack(spacing: 8) {
                Button("名前とジャンル") { model.namingShelfID = shelf.id }
                    .buttonStyle(InkButtonStyle())
                Button { model.deleteShelf(shelf.id) } label: {
                    Label("消す", systemImage: "trash").foregroundStyle(.red)
                }
                .buttonStyle(OutlineButtonStyle())
                .frame(width: 110)
            }
        } else {
            heading(model.notice ?? "床をななめになぞると、棚ができます",
                    "棚をタップすると、大きさを変えたり消したりできます。黒い「\(model.currentFloor?.entranceLabel ?? "入口")」もドラッグで動かせます。")
            Text("今はこの iPhone の中だけに保存されます。")
                .font(.system(size: 12))
                .foregroundStyle(StoreMapStyle.secondary)
        }
    }

    // MARK: - Idle & Search

    @ViewBuilder private var idle: some View {
        if model.plan.items.isEmpty {
            heading("見つけた商品を、棚に登録していこう", "棚をタップすると、そこにある商品を登録できます。")
        } else {
            heading("この店に登録されている商品", "押すと、入口からの行き方が出ます。")
            chips(Array(model.plan.items.sorted { ($0.likes, $0.registeredAt) > ($1.likes, $1.registeredAt) }.prefix(12)))
        }
        Spacer(minLength: 0)
        Text("\(model.plan.floors.count)フロア · 棚 \(model.plan.shelfCount) · \(model.plan.itemCount)商品")
            .font(.system(size: 12))
            .foregroundStyle(StoreMapStyle.secondary)
    }

    @ViewBuilder private var suggesting: some View {
        heading("登録されている商品", "探しているものを選んでください。")
        chips(Array(model.suggestions.prefix(12)))
        Button("「\(model.query)」はこの中にない") {
            model.showMissing(model.query.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(StoreMapStyle.accentDeep)
        .frame(minHeight: 44)
        .lineLimit(1)
    }

    // MARK: - Found

    @ViewBuilder private func found(_ item: ShelfItem) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(item.name).font(.system(size: 20, weight: .bold)).lineLimit(1)
            Spacer(minLength: 8)
            Label("\(item.likes)", systemImage: "hand.thumbsup.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(StoreMapStyle.accentDeep)
                .contentTransition(.numericText())
        }
        Label(model.locationText(item), systemImage: "mappin.and.ellipse")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(StoreMapStyle.accentDeep)
        Text("登録：\(model.displayName(item.registeredBy)) · \(item.registeredAt.formatted(.relative(presentation: .named).locale(Locale(identifier: "ja_JP"))))")
            .font(.system(size: 12))
            .foregroundStyle(StoreMapStyle.secondary)
        let others = model.otherPlaces(of: item)
        if !others.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(others) { other in
                        Button { model.show(other) } label: { Chip(text: "ここにも：\(model.locationText(other))") }
                            .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
        // いいねのボタンより上に出す。下に出すとボタンが動いて、続けて押せなくなる
        if model.itemLikesGiven[item.id] != nil {
            AddItemField(model: model, shelfID: item.shelfID, cell: item.cell, title: "ついでに、同じ棚に他に何があった？")
        }
        HStack(spacing: 8) {
            if model.isMine(item.registeredBy) {
                Text("あなたが登録した場所です")
                    .font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                let given = model.itemLikesGiven[item.id, default: 0]
                Button { model.like(item.id) } label: {
                    Label(given == 0 ? "あった！いいね" : "いいね ×\(given)", systemImage: "hand.thumbsup.fill")
                        .symbolEffect(.bounce, value: given)
                }
                .buttonStyle(InkButtonStyle(fill: given == 0 ? StoreMapStyle.ink : StoreMapStyle.accent,
                                            foreground: given == 0 ? .white : StoreMapStyle.ink))
                .disabled(!model.canLike(item))
            }
            Button("なかった") { model.startRegistering(item.name) }
                .buttonStyle(OutlineButtonStyle())
                .frame(width: 110)
        }
    }

    // MARK: - Missing & Register

    @ViewBuilder private func missing(_ name: String) -> some View {
        Text(name).font(.system(size: 20, weight: .bold)).lineLimit(1)
        Text("この店ではまだ誰も登録していません")
            .font(.system(size: 14))
            .foregroundStyle(StoreMapStyle.secondary)
        likelyLine
        Spacer(minLength: 0)
        Button { model.startRegistering(name) } label: {
            Label("見つけたら、棚をタップして登録", systemImage: "hand.tap.fill")
        }
        .buttonStyle(InkButtonStyle())
    }

    @ViewBuilder private func registering(_ name: String) -> some View {
        heading("「\(name)」はどの棚にあった？", "階を選んで、見つけた場所をタップしてください。写真はいりません。")
        likelyLine
        Button("やめる") { model.clearSearch() }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(StoreMapStyle.secondary)
            .frame(minHeight: 44)
    }

    @ViewBuilder private var likelyLine: some View {
        let names = model.plan.floors.sorted { $0.level < $1.level }.flatMap { floor in
            floor.orderedShelves.filter { model.likelyShelfIDs.contains($0.id) }.map { "\(floor.title)「\(floor.label(for: $0))」" }
        }
        if !names.isEmpty {
            Label("たぶんこのあたり：\(names.prefix(3).joined(separator: "、"))", systemImage: "sparkle.magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StoreMapStyle.accentDeep)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func registered(_ item: ShelfItem) -> some View {
        HStack {
            Label("登録しました", systemImage: "checkmark.circle.fill").font(.system(size: 18, weight: .bold))
            Spacer(minLength: 0)
            if model.isMine(item.registeredBy) {
                Button("取り消す") { model.removeItem(item.id) }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StoreMapStyle.secondary)
                    .frame(height: 32)
            }
        }
        Text("\(item.name) → \(model.locationText(item))")
            .font(.system(size: 14))
            .foregroundStyle(StoreMapStyle.secondary)
        if model.isMine(item.registeredBy) {
            HStack(spacing: 8) {
                ForEach(ShelfTier.allCases) { tier in
                    let selected = item.tier == tier
                    Button { model.setTier(selected ? nil : tier, for: item.id) } label: {
                        Chip(text: tier.title, selected: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Text("（任意）").font(.system(size: 12)).foregroundStyle(StoreMapStyle.secondary)
            }
        }
        AddItemField(model: model, shelfID: item.shelfID, cell: item.cell, title: "ついでに、同じ棚に他に何があった？")
    }

    // MARK: - Shelf

    @ViewBuilder private func shelfDetail(_ shelf: Shelf) -> some View {
        let items = model.items(on: shelf.id)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.currentFloor?.label(for: shelf) ?? "").font(.system(size: 18, weight: .bold)).lineLimit(1)
                Text("\(shelf.genre?.title ?? "ジャンル未設定") · \(items.count)商品")
                    .font(.system(size: 13))
                    .foregroundStyle(StoreMapStyle.secondary)
            }
            Spacer(minLength: 0)
            Button { model.namingShelfID = shelf.id } label: {
                Image(systemName: "pencil").font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44)
                    .background(StoreMapStyle.canvas, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("名前とジャンルを変える")
        }
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        Menu {
                            Button("場所を見る", systemImage: "mappin.and.ellipse") { model.show(item) }
                            if model.isMine(item.registeredBy) {
                                Button("登録を取り消す", systemImage: "trash", role: .destructive) { model.removeItem(item.id) }
                            }
                        } label: { Chip(text: item.name) }
                    }
                }
            }
            .scrollClipDisabled()
        }
        AddItemField(model: model, shelfID: shelf.id, cell: nil, title: "この棚に商品を追加")
    }
}

// MARK: - Chip

struct Chip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(StoreMapStyle.ink)
            .lineLimit(1)
            .padding(.horizontal, 14).frame(height: 40)
            .background(selected ? StoreMapStyle.accent : StoreMapStyle.canvas, in: Capsule())
            .contentShape(Capsule())
    }
}

// MARK: - Add Item Field

/// 改行を押すたびに1つ登録し、キーボードは出したまま次を打てる
private struct AddItemField: View {
    let model: FloorMapModel
    let shelfID: UUID
    let cell: GridCell?
    let title: String

    @State private var draft = ""
    @State private var addedCount = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(addedCount > 0 ? "\(addedCount)件追加しました。続けて入力できます" : title)
                .font(.system(size: 13, weight: .bold))
            HStack(spacing: 8) {
                TextField("例：単四電池、LED電球", text: $draft)
                    .font(.system(size: 16))
                    .focused($focused)
                    .submitLabel(.next)
                    .onSubmit(add)
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button(action: add) {
                    Text("追加")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 46)
                        .background(StoreMapStyle.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: shelfID) { _, _ in
            draft = ""
            addedCount = 0
        }
    }

    private func add() {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            focused = false
            return
        }
        addedCount += model.addItems(draft, to: shelfID, at: cell)
        draft = ""
        focused = true
    }
}
