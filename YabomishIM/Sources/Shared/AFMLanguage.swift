import Foundation

/// AFM 續寫語言判定與輸出護欄（純函式，IM／測試共用）。
///
/// 英文模式一律要求英文（不因前文仍是中文而回落中文）；中文模式沿用
/// 「語境最後一個字母」判定（「你好 hello」→英文、「hello 你好」→中文）。
/// 英文目標的模型輸入加英文框架、回覆再過濾 CJK：模型不聽指示時寧可
/// 不顯示，也不讓英文模式跳出中文建議。
enum AFMLanguage {
    static func targetEnglish(inputModeEnglish: Bool, context: String) -> Bool {
        if inputModeEnglish { return true }
        guard let lastLetter = context.last(where: { $0.isLetter }) else { return false }
        return lastLetter.isASCII
    }

    /// 評估用（issue #56，尚未接入 runtime）：以 NLLanguageRecognizer 的主語言／信心
    /// 決定是否要求英文；低信心、未知語言或中英混排一律落回現行 heuristic。
    ///
    /// 規則：
    /// 1. 英文模式 → 英文（不變）。
    /// 2. 中英混排（CJK＋ASCII 字母）→ fallback（短語境與晶晶體 NL 不穩）。
    /// 3. dominant 為 zh-Hant／zh-Hans 且語境含 CJK：可合併第二順位另一中文變體
    ///    的信心，達門檻 → 中文；否則 fallback。
    /// 4. dominant 為 en、信心達門檻、語境無 CJK 且含 ASCII 字母 → 英文。
    /// 5. 其他情況 → fallback `targetEnglish(inputModeEnglish:context:)`。
    static let nlConfidenceThreshold: Double = 0.8

    static func targetEnglishPOC(
        inputModeEnglish: Bool,
        context: String,
        dominantLanguage: String?,
        confidence: Double,
        secondLanguage: String? = nil,
        secondConfidence: Double = 0
    ) -> Bool {
        if inputModeEnglish { return true }
        let fallback = targetEnglish(inputModeEnglish: false, context: context)
        guard let dominant = dominantLanguage, confidence.isFinite, confidence >= 0 else { return fallback }
        let hasCJK = containsCJK(context)
        let hasASCIILetter = context.contains { $0.isASCII && $0.isLetter }
        if hasCJK && hasASCIILetter { return fallback }
        if isChinese(dominant) {
            var effective = confidence
            if let second = secondLanguage, isChinese(second), secondConfidence.isFinite, secondConfidence > 0 {
                effective = min(1.0, confidence + secondConfidence)
            }
            guard hasCJK, effective >= nlConfidenceThreshold else { return fallback }
            return false
        }
        if dominant == "en" {
            guard confidence >= nlConfidenceThreshold, hasASCIILetter, !hasCJK else { return fallback }
            return true
        }
        return fallback
    }

    private static func isChinese(_ tag: String) -> Bool {
        tag == "zh-Hant" || tag == "zh-Hans"
    }

    /// 英文目標把語境包進明確英文提示（實驗：純中文語境下可穩定回英文）；
    /// 中文模式維持原文直接送模型。
    static func modelInput(_ context: String, english: Bool, nextSentence: Bool) -> String {
        guard english else { return context }
        let prompt = nextSentence ? "Next sentence in English:" : "Continue in English:"
        return "Context:\n\(context)\n\(prompt)"
    }

    /// 英文目標至少需有 ASCII 字母且不得含 CJK 文字（漢字／假名／諺文／注音）。
    static func responseMatchesLanguage(_ text: String, english: Bool) -> Bool {
        guard !text.isEmpty else { return false }
        guard english else { return true }
        guard text.contains(where: { $0.isASCII && $0.isLetter }) else { return false }
        return !containsCJK(text)
    }

    static func containsCJK(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x2E80...0x2FFF,   // CJK radicals / Kangxi
                 0x3040...0x30FF,   // Hiragana / Katakana
                 0x3100...0x312F,   // Bopomofo
                 0x3130...0x318F,   // Hangul compatibility jamo
                 0x31F0...0x31FF,   // Katakana phonetic extensions
                 0x3400...0x4DBF,   // CJK Ext A
                 0x4E00...0x9FFF,   // CJK Unified Ideographs
                 0xAC00...0xD7AF,   // Hangul syllables
                 0xF900...0xFAFF,   // CJK Compatibility Ideographs
                 0x20000...0x2FA1F: // CJK Ext B-F / Compatibility Supplement
                return true
            default:
                continue
            }
        }
        return false
    }
}
