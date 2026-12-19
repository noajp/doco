//======================================================================
// MARK: - ShelfGenre.swift
// Purpose: 棚のジャンルの選択肢と、商品名・看板名からジャンルを当てる対応表
// Path: DoCo/Features/FloorMap/ShelfGenre.swift
//======================================================================
import Foundation

// MARK: - Genre Set

/// 店の種類ごとのジャンルの組
enum GenreSet: String, Codable, CaseIterable, Identifiable {
    case grocery, clothes, homeCenter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grocery: return "スーパー・ドラッグストア"
        case .clothes: return "服の店"
        case .homeCenter: return "ホームセンター"
        }
    }

    var genres: [ShelfGenre] {
        switch self {
        case .grocery:
            return [.produce, .meatFish, .dairy, .bread, .frozen, .snacks, .drinks, .seasoning, .daily,
                    .cleaning, .medicine, .cosmetics, .stationery, .electronics, .other]
        case .clothes:
            return [.tops, .bottoms, .outerwear, .underwear, .accessories, .kidswear, .other]
        case .homeCenter:
            return [.tools, .hardware, .paint, .lumber, .garden, .storage, .electrical, .other]
        }
    }

    /// Apple マップのカテゴリは「店」までしか分からないので、店名から当てる。違えば画面で選び直せる
    static func guess(storeName: String) -> GenreSet {
        let name = SearchText.normalize(storeName)
        func has(_ words: [String]) -> Bool { words.contains { name.contains(SearchText.normalize($0)) } }
        if has(["ユニクロ", "UNIQLO", "ZARA", "H&M", "しまむら", "アパレル", "洋服", "古着", "GAP", "ワークマン"])
            || name == "gu" || name.hasPrefix("gu ") { return .clothes }
        if has(["ホームセンター", "カインズ", "コーナン", "コメリ", "ビバホーム", "ハンズ", "島忠", "DCM"]) { return .homeCenter }
        return .grocery
    }
}

// MARK: - Genre

enum ShelfGenre: String, Codable, Identifiable {
    case produce, meatFish, dairy, bread, frozen, snacks, drinks, seasoning, daily
    case cleaning, medicine, cosmetics, stationery, electronics
    case tops, bottoms, outerwear, underwear, accessories, kidswear
    case tools, hardware, paint, lumber, garden, storage, electrical
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .produce: return "野菜・果物"
        case .meatFish: return "肉・魚"
        case .dairy: return "乳製品・卵"
        case .bread: return "パン"
        case .frozen: return "冷凍食品"
        case .snacks: return "お菓子"
        case .drinks: return "飲み物"
        case .seasoning: return "調味料・乾物"
        case .daily: return "日用品"
        case .cleaning: return "洗剤・掃除"
        case .medicine: return "薬・衛生用品"
        case .cosmetics: return "化粧品"
        case .stationery: return "文具"
        case .electronics: return "電池・家電"
        case .tops: return "トップス"
        case .bottoms: return "ボトムス"
        case .outerwear: return "アウター"
        case .underwear: return "下着・靴下"
        case .accessories: return "小物"
        case .kidswear: return "子ども服"
        case .tools: return "工具"
        case .hardware: return "ネジ・金具"
        case .paint: return "塗料"
        case .lumber: return "木材"
        case .garden: return "園芸"
        case .storage: return "収納"
        case .electrical: return "電材"
        case .other: return "その他"
        }
    }

    private var keywords: [String] {
        switch self {
        case .produce: return ["野菜", "果物", "青果", "りんご", "みかん", "バナナ", "トマト", "キャベツ", "レタス", "玉ねぎ", "にんじん", "じゃがいも", "きのこ"]
        case .meatFish: return ["肉", "魚", "精肉", "鮮魚", "刺身", "ハム", "ソーセージ", "ベーコン", "鮭", "えび"]
        case .dairy: return ["牛乳", "乳製品", "卵", "たまご", "チーズ", "ヨーグルト", "バター", "生クリーム"]
        case .bread: return ["パン", "ベーカリー", "サンドイッチ"]
        case .frozen: return ["冷凍", "アイス", "氷"]
        case .snacks: return ["菓子", "チョコ", "ポテトチップス", "クッキー", "ガム", "飴", "グミ", "せんべい"]
        case .drinks: return ["飲み物", "飲料", "ジュース", "お茶", "コーヒー", "ビール", "ワイン", "日本酒", "ミネラルウォーター", "コーラ"]
        case .seasoning: return ["調味料", "乾物", "醤油", "味噌", "塩", "砂糖", "酢", "みりん", "マヨネーズ", "ケチャップ", "カレー", "パスタ", "小麦粉", "海苔", "缶詰", "米"]
        case .daily: return ["日用品", "ティッシュ", "トイレットペーパー", "ラップ", "アルミホイル", "ゴミ袋", "歯ブラシ", "シャンプー", "石鹸", "キッチン"]
        case .cleaning: return ["洗剤", "掃除", "柔軟剤", "漂白剤", "スポンジ", "雑巾", "カビ取り"]
        case .medicine: return ["薬", "衛生", "マスク", "絆創膏", "綿棒", "包帯", "目薬", "湿布", "サプリ", "生理用品", "体温計"]
        case .cosmetics: return ["化粧", "コスメ", "リップ", "口紅", "ファンデーション", "日焼け止め", "マスカラ", "乳液"]
        case .stationery: return ["文具", "ノート", "ペン", "消しゴム", "のり", "はさみ", "テープ", "封筒", "ふせん"]
        case .electronics: return ["電池", "家電", "電球", "延長コード", "充電", "ケーブル", "イヤホン", "ライト"]
        case .tops: return ["トップス", "シャツ", "ニット", "セーター", "パーカー", "スウェット", "ブラウス", "カットソー"]
        case .bottoms: return ["ボトムス", "ズボン", "パンツ", "ジーンズ", "デニム", "スカート", "チノ", "レギンス"]
        case .outerwear: return ["アウター", "コート", "ジャケット", "ダウン", "ブルゾン", "カーディガン"]
        case .underwear: return ["下着", "靴下", "ソックス", "ヒートテック", "エアリズム", "肌着", "インナー", "ブラ", "ショーツ", "タイツ"]
        case .accessories: return ["小物", "帽子", "キャップ", "ベルト", "マフラー", "手袋", "バッグ", "傘", "サングラス"]
        case .kidswear: return ["子ども", "子供", "キッズ", "ベビー"]
        case .tools: return ["工具", "ドライバー", "ドリル", "ハンマー", "ペンチ", "のこぎり", "レンチ"]
        case .hardware: return ["ネジ", "ねじ", "金具", "釘", "ボルト", "ナット", "蝶番", "結束バンド"]
        case .paint: return ["塗料", "ペンキ", "ニス", "刷毛", "スプレー"]
        case .lumber: return ["木材", "合板", "角材", "ベニヤ"]
        case .garden: return ["園芸", "土", "肥料", "植木鉢", "種", "苗", "軍手", "ホース"]
        case .storage: return ["収納", "ケース", "棚板", "カゴ", "ボックス", "ハンガー"]
        case .electrical: return ["電材", "電線", "コンセント", "スイッチ", "電球", "延長コード"]
        case .other: return []
        }
    }

    /// いちばん長く一致した言葉のジャンルを返す（「電池」と「単三電池ケース」のような重なりに強くする）
    static func guess(from text: String, in set: GenreSet) -> ShelfGenre? {
        let target = SearchText.normalize(text)
        guard !target.isEmpty else { return nil }
        var best: (genre: ShelfGenre, length: Int)?
        for genre in set.genres {
            for word in genre.keywords.map({ SearchText.normalize($0) }) where target.contains(word) {
                if word.count > best?.length ?? 0 { best = (genre, word.count) }
            }
        }
        return best?.genre
    }
}

// MARK: - Search Text

enum SearchText {
    /// 全角半角・大文字小文字・ひらがなカタカナの違いをなくす
    static func normalize(_ text: String) -> String {
        let folded = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja_JP"))
        return folded.applyingTransform(.hiraganaToKatakana, reverse: false) ?? folded
    }
}
