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
        return (toTraditional(text), action)
    }
}
