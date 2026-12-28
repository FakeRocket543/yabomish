import Foundation

/// 中文組字字碼的顯示字級（issue #49）：只改顯示，不改 engine.composing。
///
/// `composingCodeCase` 只有 `"lower"`（預設，abc）與 `"upper"`（ABC）兩值；
/// 異常值一律回落 lower。轉換只套用純英數＋`*` 的組字字碼（CIN／拼音／萬用碼），
/// `,,` 指令、`PIN:` 標記、注音與同音字括號等混合字串保持原樣。
enum ComposingCodeDisplay {
    static let prefKey = "composingCodeCase"
    static let lower = "lower"
    static let upper = "upper"

    static func normalizedPref(_ raw: String) -> String {
        raw == upper ? upper : lower
    }

    static func display(_ text: String, pref: String) -> String {
        display(text, uppercase: normalizedPref(pref) == upper)
    }

    static func display(_ text: String, uppercase: Bool) -> String {
        guard uppercase, !text.isEmpty else { return text }
        let isCodeRun = text.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 48 && v <= 57)      // 0-9（拼音聲調）
                || (v >= 65 && v <= 90)      // A-Z
                || (v >= 97 && v <= 122)     // a-z
                || v == 42                   // *
        }
        return isCodeRun ? text.uppercased() : text
    }
}
