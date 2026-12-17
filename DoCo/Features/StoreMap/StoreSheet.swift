//======================================================================
// MARK: - StoreSheet.swift
// Purpose: 店内表示の下のカード（検索結果・いいね・登録・ついで登録・間取りづくり）
// Path: DoCo/Features/StoreMap/StoreSheet.swift
//======================================================================
import SwiftUI

struct StoreSheet: View {
    @Bindable var viewModel: StoreMapViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().fill(StoreMapStyle.line).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            content
        }
        .frame(maxWidth: .infinity, minHeight: 236, alignment: .topLeading)
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 28)
        .background(StoreMapStyle.surface,
                    in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .shadow(color: StoreMapStyle.cardShadow, radius: 20, y: -4)
        .ignoresSafeArea(edges: .bottom)
        .animation(.snappy, value: viewModel.phase)
    }

    @ViewBuilder private var content: some View {
        switch viewModel.phase {
        case .idle: idle
        case .published: published
        case .found: found
        case .missing: missing
        case .registering: registering
        case .registered: registered
        case .buildTemplate: buildTemplate
        case .buildNames: buildNames
        }
    }

    // MARK: - Idle

    private var idle: some View {
        VStack(alignment: .leading, spacing: 10) {
            if viewModel.popularQueries.isEmpty {
                Text("見つけた商品を、棚に登録していこう").font(.system(size: 18, weight: .bold))
                Text("探して見つからなければ、そのまま登録できます。").font(.system(size: 14)).foregroundStyle(StoreMapStyle.secondary)
            } else {
                Text("この店でよく探されているもの").font(.system(size: 18, weight: .bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(viewModel.popularQueries, id: \.self) { q in
                            Button(q) { viewModel.pickPopular(q) }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(StoreMapStyle.ink)
                                .padding(.horizontal, 16).frame(height: 40)
                                .background(StoreMapStyle.canvas, in: Capsule())
                        }
                    }
                }
                .scrollClipDisabled()
            }
            Spacer(minLength: 4)
            statsLine
        }
    }

    private var statsLine: some View {
        let store = viewModel.openStore
        let floors = store?.floors?.count ?? 0
        let shelves = store?.floors?.reduce(0) { $0 + $1.shelves.count } ?? 0
        return Label("この店の間取り：\(floors)フロア · 棚 \(shelves) · \(store?.itemCount ?? 0)商品 · 貢献者 \(store?.contributorCount ?? 0)人",
                     systemImage: "person.2.fill")
            .font(.system(size: 12))
            .foregroundStyle(StoreMapStyle.secondary)
    }

    private var published: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("間取りを公開しました！", systemImage: "checkmark.seal.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(StoreMapStyle.ink)
            Text("あとは、見つけた商品を棚に登録していくだけ。探して見つからなければ、そのまま登録できます。")
                .font(.system(size: 14))
                .foregroundStyle(StoreMapStyle.secondary)
            Spacer(minLength: 4)
            statsLine
        }
    }

    // MARK: - Found

    @ViewBuilder private var found: some View {
        if let item = viewModel.foundItem {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.name).font(.system(size: 22, weight: .bold))
                Label(viewModel.whereText(item), systemImage: "mappin.and.ellipse")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StoreMapStyle.accentDeep)
                if viewModel.likesGiven == 0 {
                    Text("登録：\(item.registeredBy) · \(item.confirmedText)")
                        .font(.system(size: 12))
                        .foregroundStyle(StoreMapStyle.secondary)
                    HStack(spacing: 10) {
                        Button { viewModel.like() } label: {
                            Label("あった！いいね", systemImage: "hand.thumbsup.fill")
                        }
                        .buttonStyle(InkButtonStyle())
                        Button("なかった") { viewModel.startRegister() }
                            .buttonStyle(OutlineButtonStyle())
                            .frame(width: 120)
                    }
                    .padding(.top, 6)
                } else {
                    likedRow(item)
                    ExtraField(viewModel: viewModel, fieldID: "found")
                }
            }
        }
    }

    private func likedRow(_ item: ItemLocation) -> some View {
        HStack(spacing: 12) {
            Button { viewModel.like() } label: {
                Image(systemName: "hand.thumbsup.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(StoreMapStyle.ink)
                    .symbolEffect(.bounce, value: viewModel.likesGiven)
                    .frame(width: 54, height: 54)
                    .background(StoreMapStyle.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("もう一度いいね")
            .disabled(item.isMine)

            VStack(alignment: .leading, spacing: 2) {
                if item.isMine {
                    Text("あなたが登録した場所です").font(.system(size: 15, weight: .bold))
                } else {
                    Text("\(item.registeredBy)に いいね ×\(viewModel.likesGiven)")
                        .font(.system(size: 15, weight: .bold))
                        .contentTransition(.numericText())
                }
                Text("この登録に助けられた人 \(viewModel.helpedCount)人 · 何回でも押せます")
                    .font(.system(size: 12))
                    .foregroundStyle(StoreMapStyle.secondary)
            }
        }
        .animation(.snappy, value: viewModel.likesGiven)
    }

    // MARK: - Missing / Register

    private var missing: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.query).font(.system(size: 22, weight: .bold))
            Text("この店ではまだ誰も登録していません")
                .font(.system(size: 14))
                .foregroundStyle(StoreMapStyle.accentDeep)
            Spacer(minLength: 4)
            Button { viewModel.startRegister() } label: {
                Label("見つけたら、その棚をタップして登録", systemImage: "hand.tap.fill")
            }
            .buttonStyle(InkButtonStyle())
        }
    }

    private var registering: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("どの棚にあった？").font(.system(size: 22, weight: .bold))
            Text("フロアを選んで、「\(viewModel.query)」を見つけた棚をタップしてください。写真はいりません。")
                .font(.system(size: 14))
                .foregroundStyle(StoreMapStyle.secondary)
        }
    }

    @ViewBuilder private var registered: some View {
        if let item = viewModel.registeredItem {
            VStack(alignment: .leading, spacing: 6) {
                Label("登録しました！", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                Text("「\(item.name)」→ \(viewModel.whereText(item))")
                    .font(.system(size: 14))
                    .foregroundStyle(StoreMapStyle.secondary)
                Label("次に見つけた人から、いいねが届きます", systemImage: "hand.thumbsup")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StoreMapStyle.accentDeep)
                ExtraField(viewModel: viewModel, fieldID: "registered")
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Builder

    private var buildTemplate: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("この店の間取りを作ろう").font(.system(size: 20, weight: .bold))
            Text("型を選んで、棚の数を合わせるだけ。写真はいりません。")
                .font(.system(size: 13))
                .foregroundStyle(StoreMapStyle.secondary)
            HStack(spacing: 8) {
                ForEach(FloorTemplate.allCases) { t in
                    let on = viewModel.template == t
                    Button { viewModel.template = t } label: {
                        VStack(spacing: 6) {
                            Image(systemName: t.symbol).font(.system(size: 18, weight: .semibold))
                            Text(t.title).font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(StoreMapStyle.ink)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(on ? StoreMapStyle.accentSoft : StoreMapStyle.canvas,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(on ? StoreMapStyle.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                Text("棚の数").font(.system(size: 13)).foregroundStyle(StoreMapStyle.secondary)
                stepButton("minus", label: "棚を減らす") { viewModel.changeShelfCount(by: -1) }
                Text("\(viewModel.shelfCount)")
                    .font(.system(size: 18, weight: .bold)).monospacedDigit()
                    .frame(width: 28)
                    .contentTransition(.numericText())
                stepButton("plus", label: "棚を増やす") { viewModel.changeShelfCount(by: 1) }
                Button("次へ") { viewModel.toNames() }
                    .buttonStyle(InkButtonStyle())
            }
            .animation(.snappy, value: viewModel.shelfCount)
        }
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(StoreMapStyle.ink)
                .frame(width: 44, height: 44)
                .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var buildNames: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("看板の文字を入れる").font(.system(size: 20, weight: .bold))
            Text("棚をタップして、天井の看板の文字を入力 · \(viewModel.namedCount)/\(viewModel.shelfCount)")
                .font(.system(size: 13))
                .foregroundStyle(StoreMapStyle.secondary)
            if let number = viewModel.editingShelfNumber {
                Text("通路\(number) の看板").font(.system(size: 13, weight: .bold))
                HStack(spacing: 8) {
                    TextField("例：ティッシュ・トイレ紙", text: $viewModel.nameDraft)
                        .font(.system(size: 15))
                        .submitLabel(.done)
                        .onSubmit { viewModel.saveName() }
                        .padding(.horizontal, 12).frame(height: 44)
                        .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button("保存") { viewModel.saveName() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 44)
                        .background(StoreMapStyle.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else {
                Label("全部の看板が入りました", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(StoreMapStyle.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack(spacing: 10) {
                Button("戻る") { viewModel.backToTemplate() }
                    .buttonStyle(OutlineButtonStyle())
                    .frame(width: 96)
                Button("この間取りを公開する") { viewModel.publishLayout() }
                    .buttonStyle(InkButtonStyle())
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Extra Field

/// ついで登録：同じ棚で目に入った商品をまとめて足す
private struct ExtraField: View {
    @Bindable var viewModel: StoreMapViewModel
    let fieldID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(viewModel.extraCount > 0
                 ? "ついで登録 \(viewModel.extraCount)件 · 同じ棚に他にもあった？"
                 : "ついでに：同じ棚に他に何があった？")
                .font(.system(size: 13, weight: .bold))
            HStack(spacing: 8) {
                TextField("例：単四電池、LED電球", text: $viewModel.extraDraft)
                    .font(.system(size: 15))
                    .submitLabel(.done)
                    .onSubmit { viewModel.addExtra() }
                    .padding(.horizontal, 12).frame(height: 44)
                    .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button("追加") { viewModel.addExtra() }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 44)
                    .background(StoreMapStyle.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}
