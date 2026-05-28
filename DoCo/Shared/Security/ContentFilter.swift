//======================================================================
// MARK: - ContentFilter.swift
// Purpose: Pre-submission text moderation (Apple Review Guideline 1.2)
// Path: DoCo/Shared/Security/ContentFilter.swift
//======================================================================
import Foundation

enum ContentFilterCategory: String {
    case hate
    case sexual
    case selfHarm
    case violence
    case slur

    var localizedReason: String {
        switch self {
        case .hate:     return "Hate speech is not permitted on DoCo."
        case .sexual:   return "Sexually explicit content is not permitted on DoCo."
        case .selfHarm: return "Content promoting self-harm is not permitted. If you need help, contact a local crisis line."
        case .violence: return "Threats or graphic violence are not permitted on DoCo."
        case .slur:     return "Language used to demean or attack a group is not permitted."
        }
    }
}

enum ContentFilterResult {
    case passed
    case blocked(category: ContentFilterCategory, reason: String)
}

/// Lightweight pre-submission text filter. The list below is a starter
/// set covering the most common rejection categories on the App Store
/// (Guideline 1.2). It is NOT a substitute for backend moderation,
/// reporting, or human review — it just catches the obvious cases.
///
/// Patterns are matched with word boundaries (case-insensitive) so that
/// substrings inside unrelated words are not flagged ("class" contains
/// "ass" but is fine).
enum ContentFilter {
    /// Compiled patterns with their category. Stored in a static so the
    /// regex objects are built once on first access.
    private static let patterns: [(NSRegularExpression, ContentFilterCategory)] = {
        let entries: [(String, ContentFilterCategory)] = [
            // Hate / slurs (small starter set, intentionally narrow)
            (#"\b(n[i1!|]gg(?:er|a))\b"#,                 .slur),
            (#"\b(f[a@]gg?[o0]t)\b"#,                     .slur),
            (#"\b(k[i1!]ke)\b"#,                          .slur),
            (#"\b(ch[i1]nk)\b"#,                          .slur),
            (#"\b(sp[i1]c)\b"#,                           .slur),
            (#"\b(retard(?:ed)?)\b"#,                     .slur),
            // Sexual / pornographic
            (#"\b(porn(?:hub)?|xxx|p0rn|nudes?)\b"#,      .sexual),
            (#"\b(blowjob|handjob|cumshot|deepthroat)\b"#, .sexual),
            (#"\b(child\s*porn|cp|loli|shota)\b"#,        .sexual),
            // Self-harm / suicide encouragement
            (#"\b(kill\s*yourself|kys|commit\s*suicide)\b"#, .selfHarm),
            (#"\b(go\s*hang\s*yourself|cut\s*yourself)\b"#,  .selfHarm),
            // Violence / threats
            (#"\b(i('?| a)?m?\s*gonna\s*kill\s*you)\b"#,    .violence),
            (#"\b(beat\s*you\s*to\s*death)\b"#,             .violence),
            // Japanese (basic samples)
            // 注: violence パターンを selfHarm より先に置くこと。
            // "殺してやる" は "殺す" を含むため、順序を逆にすると
            // 他者への殺害予告が誤って "selfHarm" として分類されてしまう。
            (#"(殺してやる|刺し殺す|半殺し)"#,                  .violence),
            (#"(死ね|殺す|自殺しろ|首吊れ)"#,                  .selfHarm),
            (#"(エロ動画|児童ポルノ|ロリポルノ)"#,                .sexual),
            // Generic hate
            (#"\b(white\s*power|sieg\s*heil|kkk)\b"#,       .hate),
            (#"\b(gas\s*the\s*[a-z]+s?)\b"#,                .hate),
        ]
        return entries.compactMap { pattern, category in
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive]
            ) else {
                return nil
            }
            return (regex, category)
        }
    }()

    /// Check the given text against the filter. Returns `.passed` if the
    /// text is acceptable, or `.blocked` with the matched category.
    static func check(_ text: String) -> ContentFilterResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .passed }

        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        for (regex, category) in patterns {
            if regex.firstMatch(in: trimmed, options: [], range: range) != nil {
                return .blocked(category: category, reason: category.localizedReason)
            }
        }
        return .passed
    }
}
