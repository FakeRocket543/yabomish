#if !MINIMAL
import Foundation

/// `,,FIX` 的校對預覽：原文字串（含前後空白）、校正後文字、差異摘要。
struct AFMProofreadPreview: Equatable {
    let original: String
    let corrected: String
    let diffSummary: String

    /// 候選窗顯示內容：1 = 套用校正、2 = 取消。點選/數字鍵由 controller 攔截處理。
    var panelCandidates: [String] { [corrected, "取消（保留原文）"] }
}

/// AFM 校對結果：不變／可套用／拒收（含原因）。
enum AFMProofreadVerdict: Equatable {
    case unchanged
    case corrected(AFMProofreadPreview)
    case rejected(String)
}

/// AFM 自動訂正的純邏輯：prompt、保守輸出驗證與差異摘要。
/// 不依賴 FoundationModels，方便單元測試；實際模型呼叫在 `AFMProofreadCoordinator`。
enum AFMProofread {
    /// 保守校對指令。只允許明確錯別字與英文大小寫，禁止風格／人稱／同義詞改寫與新增內容。
    static let instruction = """
    你是保守的繁體中文錯字校正器。只處理明確的錯別字、錯字拼寫與英文專有名詞大小寫（例如 NVDIA→NVIDIA、iphone→iPhone、macos→macOS）。不要改寫風格、語氣、人稱（你／您）、同義詞、標點或新增詞彙；原樣保留 URL、email、數字與程式碼。只輸出修正後文字，不要解釋、不要換行；若沒有明確錯字，完全原樣輸出。
    """

    static func prompt(context: String) -> String {
        "請校正以下文字：\n\(context)"
    }

    /// 驗證模型輸出；任何不確定或不保守的改動都拒收，寧可維持原文。
    static func validate(original: String, candidate: String) -> AFMProofreadVerdict {
        let originalCore = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !originalCore.isEmpty else { return .rejected("原文為空") }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .rejected("回覆為空") }
        if trimmed.contains("\n") || trimmed.contains("\r") {
            return .rejected("回覆含多行")
        }
        if trimmed == originalCore { return .unchanged }
        if hasExplanationPrefix(trimmed) {
            return .rejected("回覆含說明文字")
        }

        // 保留原字串前後空白，只比較／替換核心文字。
        let leading = String(original.prefix { $0.isWhitespace })
        let trailing = String(original.reversed().prefix { $0.isWhitespace }.reversed())
        let corrected = leading + trimmed + trailing

        for token in protectedTokens(originalCore) where !trimmed.contains(token) {
            return .rejected("更動受保護內容：\(token.prefix(24))")
        }
        guard abs(trimmed.count - originalCore.count) <= 1 else {
            return .rejected("長度差異過大")
        }
        let distance = editDistance(originalCore, trimmed)
        let allowed = max(3, min(8, originalCore.count / 5))
        guard distance <= allowed else { return .rejected("改動幅度過大") }
        if let styleHit = styleRewriteHit(original: originalCore, candidate: trimmed) {
            return .rejected("疑似過度改寫：\(styleHit)")
        }

        return .corrected(AFMProofreadPreview(
            original: original,
            corrected: corrected,
            diffSummary: diffSummary(original: originalCore, corrected: trimmed)
        ))
    }

    /// 簡短 diff 摘要（候選窗／toast 預覽用）：擷取共同前後綴以外的變動片段。
    static func diffSummary(original: String, corrected: String) -> String {
        let a = Array(original), b = Array(corrected)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        let old = String(a[prefix..<(a.count - suffix)])
        let new = String(b[prefix..<(b.count - suffix)])
        if old.isEmpty && new.isEmpty { return "無差異" }
        if old.isEmpty { return "新增「\(new)」" }
        if new.isEmpty { return "刪除「\(old)」" }
        return "「\(old)」→「\(new)」"
    }

    // MARK: - Validation helpers

    private static let explanationPrefixes = [
        "修正後", "校正後", "修正：", "校正：", "以下是", "Corrected:", "Here is",
    ]

    private static func hasExplanationPrefix(_ text: String) -> Bool {
        explanationPrefixes.contains { text.hasPrefix($0) }
    }

    /// URL、email、反引號程式碼、數字必須原樣保留（模型最常誤刪／改寫的內容）。
    private static func protectedTokens(_ text: String) -> [String] {
        let patterns = [
            "https?://[^\\s]+",
            "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}",
            "`[^`]+`",
            "[0-9]+(?:[.,:/-][0-9]+)*",
        ]
        var seen = Set<String>()
        var result: [String] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            for match in regex.matches(in: text, range: range) {
                let token = ns.substring(with: match.range)
                if !token.isEmpty, seen.insert(token).inserted { result.append(token) }
            }
        }
        return result
    }

    /// 保守擋掉研究 probe 常見的風格／人稱／翻譯型改寫（不是錯字）。
    private static let stylePairs: [(from: String, to: String)] = [
        ("你", "您"),
        ("夏天", "夏季"),
        ("到", "至"),
        ("response", "回應"),
        ("比爾蓋茨", "比爾·蓋茨"),
    ]

    private static func styleRewriteHit(original: String, candidate: String) -> String? {
        for (from, to) in stylePairs {
            guard original.contains(from), !original.contains(to), candidate.contains(to) else { continue }
            // 原文中的 from 全部被換成 to 才視為風格改寫；若只是修正別處、原文仍保留 from 則放行。
            if !candidate.contains(from) { return "\(from)→\(to)" }
        }
        return nil
    }

    /// Character-level Levenshtein distance；context 上限 64 字，DP 成本可忽略。
    static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count)
        var current = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1,
                                 current[j - 1] + 1,
                                 previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[y.count]
    }
}
#endif
