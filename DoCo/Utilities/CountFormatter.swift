//======================================================================
// MARK: - CountFormatter.swift
// Purpose: Abbreviate large counts (likes, comments, followers) for
//          fixed-width UI slots
// Path: DoCo/Utilities/CountFormatter.swift
//======================================================================
import Foundation

struct CountFormatter {
    /// 1000未満はそのまま、それ以上は k / M に丸める。
    /// 1桁台のみ小数を残す(1.2k)。10以上は小数を落として桁を抑える(12k)。
    /// 表示幅を一定に保つため、末尾が .0 になる場合は小数を省く(1k)。
    static func abbreviated(_ count: Int) -> String {
        let absolute = abs(count)

        switch absolute {
        case ..<1_000:
            return "\(count)"

        case ..<1_000_000:
            return scaled(count, divisor: 1_000, suffix: "k")

        default:
            return scaled(count, divisor: 1_000_000, suffix: "M")
        }
    }

    private static func scaled(_ count: Int, divisor: Int, suffix: String) -> String {
        let value = Double(count) / Double(divisor)
        // 10未満だけ小数第1位まで(1.2k)、それ以上は整数(12k)
        if abs(value) < 10 {
            // 切り捨てで「まだ届いていない数」を表示しない(1999 → 1.9k)
            let truncated = (value * 10).rounded(.towardZero) / 10
            if truncated == truncated.rounded() {
                return "\(Int(truncated))\(suffix)"
            }
            return String(format: "%.1f%@", truncated, suffix)
        }
        return "\(Int(value.rounded(.towardZero)))\(suffix)"
    }
}
