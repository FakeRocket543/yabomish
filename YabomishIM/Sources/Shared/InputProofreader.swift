import Foundation
import NaturalLanguage

enum InputProofIssueKind: Equatable {
    case repeatedCharacters
    case repeatedWord
    case unknownWord
}

struct InputProofIssue: Equatable {
    let kind: InputProofIssueKind
    let text: String
    let message: String
}

/// 本機 deterministic 輸入校訂（#89）：最近送出的文字窗口中偵測過度重複與詞庫查無此詞。
/// 不呼叫 AFM、不自動改字；提示文案保持「可能／查無」，避免把專有名詞誤判成錯誤。
enum InputProofreader {
    static let defaultWindow = 24

    private static let particles: Set<Character> = [
        "的", "了", "是", "在", "我", "你", "他", "她", "它", "這", "那",
        "不", "有", "就", "都", "也", "很", "嗎", "呢", "吧", "啊", "喔", "耶",
    ]

    static func recentWindow(_ text: String, maxChars: Int = defaultWindow) -> String {
        guard maxChars > 0, text.count > maxChars else { return text }
        return String(text.suffix(maxChars))
    }

    static func analyze(_ rawText: String,
                        maxChars: Int = defaultWindow,
                        language: NLLanguage = .traditionalChinese,
                        tokenize: ((String) -> [String])? = nil,
                        containsWord: ((String) -> Bool?)? = nil) -> [InputProofIssue] {
        let window = recentWindow(rawText, maxChars: maxChars)
        guard !window.isEmpty else { return [] }
        let tokenizer = tokenize ?? { ChineseWordSegmenter.words(in: $0, language: language) }
        let tokens = tokenizer(window)
        var issues: [InputProofIssue] = []
        var seen = Set<String>()
        var flaggedRunChars = Set<Character>()
        var flaggedRepeatTokens = Set<String>()
        func append(_ kind: InputProofIssueKind, _ text: String, _ message: String) {
            if seen.insert(message).inserted {
                issues.append(InputProofIssue(kind: kind, text: text, message: message))
            }
        }

        // 1. 同字連續 ≥3（「打打打」「哈哈哈」）；兩字只針對常見虛詞（「的的」）。
        let chars = Array(window)
        var i = 0
        while i < chars.count {
            var j = i + 1
            while j < chars.count, chars[j] == chars[i] { j += 1 }
            let runCount = j - i
            let c = chars[i]
            if isHan(c), runCount >= 3 {
                let run = String(repeating: c, count: runCount)
                append(.repeatedCharacters, run, "可能重複：「\(run)」")
                flaggedRunChars.insert(c)
            } else if isHan(c), runCount == 2, particles.contains(c) {
                let run = String(repeating: c, count: 2)
                append(.repeatedCharacters, run, "可能重複：「\(run)」")
                flaggedRunChars.insert(c)
            }
            i = j
        }

        // 2. 相鄰相同詞（「台北 台北」「hello hello」）；排除單字與純數字。
        if tokens.count >= 2 {
            for k in 1..<tokens.count {
                let prev = tokens[k - 1]
                let cur = tokens[k]
                guard cur == prev, cur.count >= 2, !cur.allSatisfy({ $0.isNumber }) else { continue }
                append(.repeatedWord, "\(prev) \(cur)", "可能重複：「\(prev) \(cur)」")
                flaggedRepeatTokens.insert(cur)
            }
        }

        // 3. 詞庫查無此詞：只查最新一個 ≥2 字中文詞；沒有可用詞庫（nil）時不提示。
        guard let containsWord else { return issues }
        guard let latest = tokens.last(where: { $0.count >= 2 && $0.allSatisfy(isHan) }) else { return issues }
        // 只有「已被上面重複規則實際標記」的 token 才抑制 OOV 提示；避免 NLP 把
        // 「打打打」切成「打打」後產生查無此詞雜訊，同時不誤吞「猩猩」等正常 OOV。
        if flaggedRepeatTokens.contains(latest) { return issues }
        if let firstChar = latest.first, latest.allSatisfy({ $0 == firstChar }),
           flaggedRunChars.contains(firstChar) { return issues }
        if containsWord(latest) == false, let issue = makeUnknown(latest) {
            append(issue.kind, issue.text, issue.message)
        }
        return issues
    }

    private static func makeUnknown(_ word: String) -> InputProofIssue? {
        guard !word.isEmpty else { return nil }
        return InputProofIssue(kind: .unknownWord, text: word,
                               message: "詞庫查無此詞：「\(word)」（仍可送出）")
    }

    private static func isHan(_ c: Character) -> Bool {
        guard !c.unicodeScalars.isEmpty else { return false }
        return c.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0xF900...0xFAFF).contains(v)
                || (0x20000...0x2EBEF).contains(v)
        }
    }
}
