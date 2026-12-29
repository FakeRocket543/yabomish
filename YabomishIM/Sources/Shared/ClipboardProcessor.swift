import Foundation
import NaturalLanguage
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ClipboardProcessor {

    /// Read plain text from clipboard (strips all formatting)
    static func plainText() -> String? {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string)
        #else
        UIPasteboard.general.string
        #endif
    }

    /// 送進 LLM 的剪貼簿文字上限（字元數）。
    static let promptClipLimit = 8000

    /// 截到 limit 個字元（Character，即使用者看到的字）。回傳截後文字與是否真的截掉內容。
    static func capForPrompt(_ text: String, limit: Int) -> (text: String, truncated: Bool) {
        let cap = max(0, limit)
        guard text.count > cap else { return (text, false) }
        return (String(text.prefix(cap)), true)
    }

    /// Simplified → Traditional Chinese
    static func toTraditional(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
    }

    /// Traditional → Simplified Chinese
    static func toSimplified(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }

    // MARK: - 台灣用語詞彙轉換（#58）

    /// 修復詞彙轉換的已知誤轉：`計程車兵`（由 `的士`→`計程車` 誤切「的士兵」而來）
    /// 還原為 `的士兵`；但 `計程車兵分兩路`／`兵力`／`兵團` 等「計程車＋兵…」
    /// 合法序列不修復。
    static func repairMisconvertedTerms(_ text: String) -> String {
        let target = Array("計程車兵")
        let blockedFollowers: Set<Character> = [
            "分", "力", "團", "器", "役", "源", "變", "卒", "種", "營", "站", "法", "家", "書", "工", "不",
        ]
        let chars = Array(text)
        var out = String()
        out.reserveCapacity(text.count)
        var i = 0
        while i < chars.count {
            if i + target.count <= chars.count,
               Array(chars[i..<(i + target.count)]) == target {
                let following = i + target.count < chars.count ? chars[i + target.count] : nil
                if let following, blockedFollowers.contains(following) {
                    out.append(chars[i])
                    i += 1
                    continue
                }
                out.append("的士兵")
                i += target.count
                continue
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    /// `,,VA` 用：簡→繁（ICU 字形）＋台灣用語詞彙轉換；`的士兵` 不誤轉，既有的
    /// `計程車兵` 還原為 `的士兵`。
    static func toTraditionalWithTaiwanTerms(_ text: String) -> String {
        repairMisconvertedTerms(TaiwanTerms.shared.forwardConvert(toTraditional(text)))
    }

    /// `,,VS` 用：先修復 `計程車兵`→`的士兵`，再做台灣用語→大陸用語詞彙還原，
    /// 最後 ICU 繁→簡。`的士兵` 不變。
    static func toSimplifiedWithTaiwanTerms(_ text: String) -> String {
        toSimplified(TaiwanTerms.shared.reverseConvert(repairMisconvertedTerms(text)))
    }

    // MARK: - ,,VA 自動簡繁判斷

    /// `,,VA` 的判定結果。
    enum AutoConvertAction: Equatable {
        case simplifiedToTraditional
        case unchanged

        /// `,,VA` toast 文字。
        var toast: String {
            switch self {
            case .simplifiedToTraditional: return "簡體 → 繁體"
            case .unchanged: return "未轉換"
            }
        }
    }

    /// 語言判定門檻：dominant 信心 ≥ 0.7，且領先第二名 ≥ 0.2。
    /// 混排（晶晶體）／短句常低信心或判錯語言——寧可原樣貼上，不硬轉。
    static let autoConvertMinConfidence = 0.7
    static let autoConvertMinMargin = 0.2

    /// 純判定：只有 dominant 為簡體中文且信心、領先差距都過門檻才轉繁，其餘原樣。
    static func autoConvertAction(dominant: NLLanguage?,
                                  confidence: Double,
                                  secondConfidence: Double) -> AutoConvertAction {
        guard dominant == .simplifiedChinese,
              confidence >= autoConvertMinConfidence,
              confidence - secondConfidence >= autoConvertMinMargin else {
            return .unchanged
        }
        return .simplifiedToTraditional
    }

    /// `,,VA`：本機語言辨識判斷剪貼簿文字；簡體才轉繁體，繁／英／日／混排／低信心原樣。
    static func autoConvert(_ text: String) -> (text: String, action: AutoConvertAction) {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let dominant = recognizer.dominantLanguage
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        let confidence = dominant.flatMap { hypotheses[$0] } ?? 0
        let second = hypotheses
            .filter { $0.key != dominant }
            .map(\.value)
            .max() ?? 0
        let action = autoConvertAction(dominant: dominant, confidence: confidence, secondConfidence: second)
        guard action == .simplifiedToTraditional else { return (text, action) }
        return (toTraditionalWithTaiwanTerms(text), action)
    }
}
