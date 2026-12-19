//======================================================================
// MARK: - ShelfDetailSheet.swift
// Purpose: 棚の名前とジャンルを聞くシート。名前からジャンルを先に選んでおく
// Path: DoCo/Features/FloorMap/ShelfDetailSheet.swift
//======================================================================
import SwiftUI

struct ShelfDetailSheet: View {
    let shelf: Shelf
    let model: FloorMapModel

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var genre: ShelfGenre?
    @State private var genreSet: GenreSet
    /// 自分で選んだあとは、名前を打ち直しても勝手に変えない
    @State private var pickedByHand: Bool

    init(shelf: Shelf, model: FloorMapModel) {
        self.shelf = shelf
        self.model = model
        _name = State(initialValue: shelf.name)
        _genre = State(initialValue: shelf.genre)
        _genreSet = State(initialValue: model.plan.genreSet)
        _pickedByHand = State(initialValue: shelf.genre != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("この棚には何がある？").font(.system(size: 20, weight: .bold))
                Spacer(minLength: 0)
                Button("あとで") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StoreMapStyle.secondary)
                    .frame(minHeight: 44)
            }
            TextField("棚の名前（例：\(example)）", text: $name)
                .font(.system(size: 17))
                .submitLabel(.done)
                .padding(.horizontal, 14).frame(height: 50)
                .background(StoreMapStyle.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: name) { _, text in
                    if !pickedByHand { genre = ShelfGenre.guess(from: text, in: genreSet) }
                }

            HStack {
                Text("ジャンル").font(.system(size: 15, weight: .bold))
                Spacer(minLength: 0)
                Menu {
                    Picker("店の種類", selection: $genreSet) {
                        ForEach(GenreSet.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label(genreSet.title, systemImage: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StoreMapStyle.secondary)
                        .frame(minHeight: 44)
                }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(genreSet.genres) { option in
                        let selected = genre == option
                        Button {
                            genre = selected ? nil : option
                            pickedByHand = true
                        } label: {
                            Text(option.title)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selected ? StoreMapStyle.accent : StoreMapStyle.canvas,
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            Button("決定") {
                model.updateShelf(shelf.id, name: name, genre: genre, genreSet: genreSet)
                dismiss()
            }
            .buttonStyle(InkButtonStyle())
        }
        .foregroundStyle(StoreMapStyle.ink)
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)
        .presentationDetents([.height(470), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(StoreMapStyle.surface)
        .environment(\.colorScheme, .light)
        .onChange(of: genreSet) { _, set in
            if let genre, set.genres.contains(genre) { return }
            pickedByHand = false
            genre = ShelfGenre.guess(from: name, in: set)
        }
    }

    private var example: String {
        switch genreSet {
        case .grocery: return "電池・電球"
        case .clothes: return "靴下"
        case .homeCenter: return "工具"
        }
    }
}
