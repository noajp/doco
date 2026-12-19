//======================================================================
// MARK: - FloorPlanStore.swift
// Purpose: フロアマップをこの端末に保存する（サーバーには送らない）
// Path: DoCo/Features/FloorMap/FloorPlanStore.swift
//======================================================================
import Foundation
import CryptoKit

/// お店1軒につき JSON 1ファイル
struct FloorPlanStore {
    var directory = URL.applicationSupportDirectory.appending(path: "FloorPlans", directoryHint: .isDirectory)

    /// まだ作られていなければ nil。読めない場合はエラー（空として扱うと、次の保存で上書きしてしまう）
    func load(placeKey: String) throws -> FloorPlan? {
        let url = fileURL(for: placeKey)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(FloorPlan.self, from: Data(contentsOf: url))
    }

    func save(_ plan: FloorPlan) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(plan).write(to: fileURL(for: plan.placeKey), options: .atomic)
    }

    /// キーをそのままファイル名にせず、ハッシュにする
    private func fileURL(for key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(name).json")
    }
}
