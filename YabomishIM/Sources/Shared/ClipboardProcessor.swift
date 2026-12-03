import Foundation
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
}
