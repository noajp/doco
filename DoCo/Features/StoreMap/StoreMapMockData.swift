//======================================================================
// MARK: - StoreMapMockData.swift
// Purpose: 売場マップUIの確認用モックデータ（バックエンドなし）
// Path: DoCo/Features/StoreMap/StoreMapMockData.swift
//======================================================================
import SwiftUI
import CoreLocation

enum StoreMapMockData {
    /// モックでの「自分」の表示名
    static let me = "あなた"
    /// 自分がもらったいいねの合計（初期値）
    static let myReceivedLikes = 128

    static let supermarketID = "machi-super"
    static let homeCenterID = "home-midori"
    static let drugstoreID = "drug-aoba"

    /// 吉祥寺駅のあたり
    static let center = CLLocationCoordinate2D(latitude: 35.7033, longitude: 139.5797)

    // MARK: - Stores

    static var stores: [MockStore] {
        [
            MockStore(id: supermarketID, name: "まちのスーパー 吉祥寺店",
                      coordinate: CLLocationCoordinate2D(latitude: 35.70395, longitude: 139.57890),
                      tint: Color(red: 0.86, green: 0.15, blue: 0.15),
                      floors: supermarketFloors, itemCount: 412, contributorCount: 23),
            MockStore(id: homeCenterID, name: "ホームセンター みどり",
                      coordinate: CLLocationCoordinate2D(latitude: 35.70560, longitude: 139.57660),
                      tint: Color(red: 0.06, green: 0.46, blue: 0.43),
                      floors: [StoreFloor.standard(id: "1F", name: "工具・園芸", entranceLabel: "入口",
                                                   shelfNames: ["工具", "ネジ・金具", "塗料", "木材", "園芸", "農具", "収納", "電材"])],
                      itemCount: 89, contributorCount: 6),
            MockStore(id: drugstoreID, name: "ドラッグ あおば",
                      coordinate: CLLocationCoordinate2D(latitude: 35.70250, longitude: 139.58180),
                      tint: Color(red: 0.76, green: 0.25, blue: 0.05),
                      floors: nil, itemCount: 0, contributorCount: 0)
        ]
    }

    private static var supermarketFloors: [StoreFloor] {
        [
            .standard(id: "3F", name: "家電・インテリア", entranceLabel: "エスカレーター",
                      shelfNames: ["照明", "配線", "スマホ用品", "調理家電", "季節家電", "寝具", "インテリア", "工具"]),
            .standard(id: "2F", name: "日用品", entranceLabel: "エスカレーター",
                      shelfNames: ["日用品", "洗剤", "文具", "キッチン", "掃除用品", "電池・電球", "衛生用品", "化粧品"]),
            .standard(id: "1F", name: "食品", entranceLabel: "入口",
                      shelfNames: ["青果", "精肉", "鮮魚", "惣菜", "パン", "乳製品", "菓子", "飲料"], fridgeAt: 5)
        ]
    }

    // MARK: - Items

    static var items: [ItemLocation] {
        let s = supermarketID
        return [
            ItemLocation(storeID: s, name: "単三電池", floorID: "2F", shelfIndex: 5, detail: "左側 · 中段",
                         registeredBy: "ゆうさん", confirmedText: "3日前に確認", helpedCount: 42),
            ItemLocation(storeID: s, name: "単四電池", floorID: "2F", shelfIndex: 5, detail: "左側 · 上段",
                         registeredBy: "みおさん", confirmedText: "1週間前に確認", helpedCount: 7),
            ItemLocation(storeID: s, name: "綿棒", floorID: "2F", shelfIndex: 6, detail: "右側 · 下段",
                         registeredBy: "けんさん", confirmedText: "昨日確認", helpedCount: 25),
            ItemLocation(storeID: s, name: "マスキングテープ", floorID: "2F", shelfIndex: 2, detail: "左側 · 中段",
                         registeredBy: "ゆうさん", confirmedText: "5日前に確認", helpedCount: 9),
            ItemLocation(storeID: s, name: "延長コード", floorID: "3F", shelfIndex: 1, detail: "右側 · 下段",
                         registeredBy: "はるさん", confirmedText: "2日前に確認", helpedCount: 13),
            ItemLocation(storeID: s, name: "牛乳", floorID: "1F", shelfIndex: 5, detail: "冷蔵ケース",
                         registeredBy: "そらさん", confirmedText: "今日確認", helpedCount: 61),
            ItemLocation(storeID: homeCenterID, name: "結束バンド", floorID: "1F", shelfIndex: 7, detail: "右側 · 中段",
                         registeredBy: "たくさん", confirmedText: "4日前に確認", helpedCount: 11)
        ]
    }

    /// 「よく探されているもの」。ボタン電池はまだ誰も登録していない例
    static let popularQueries: [String: [String]] = [
        supermarketID: ["単三電池", "延長コード", "牛乳", "ボタン電池"],
        homeCenterID: ["結束バンド", "軍手"]
    ]
}
