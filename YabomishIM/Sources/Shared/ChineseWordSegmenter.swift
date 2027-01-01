import Foundation
import NaturalLanguage

/// 繁中詞語斷詞（NaturalLanguage `NLTokenizer`）。
/// 只用系統本機模型，不打包、不下載、不上傳；供搜尋查詢、剪貼簿與日後輸入校訂共用。
enum ChineseWordSegmenter {
    /// 詞與其在原字串中的範圍；`range` 可直接切片回原文。
    struct Segment: Equatable {
        let text: String
        let range: Range<String.Index>
    }

    /// 以詞為單位斷詞；預設繁體中文。空白、標點與純符號不產生 token。
    static func segments(in text: String, language: NLLanguage = .traditionalChinese) -> [Segment] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(language)
        var out: [Segment] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let token = String(text[range])
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, text[range] == token {
                out.append(Segment(text: token, range: range))
            } else if !trimmed.isEmpty, let exact = text.range(of: trimmed, options: [], range: range) {
                out.append(Segment(text: trimmed, range: exact))
            }
            return true
        }
        return out
    }

    /// 只取斷詞後的字串（搜尋預覽、詞庫比對用）。
    static func words(in text: String, language: NLLanguage = .traditionalChinese) -> [String] {
        segments(in: text, language: language).map(\.text)
    }
}
