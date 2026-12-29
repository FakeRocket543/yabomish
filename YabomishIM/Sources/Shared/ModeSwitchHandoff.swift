import Foundation

/// 中英模式切換時的緩衝交接規則（純邏輯，platform 端與單元測試共用）。
///
/// 方向一（中文 → 英文）：中文組字中尚未送出的 CIN 字根，切到英文時改成英文字面送出，
/// 不要求使用者重打。只接受一般 CIN 字母字根；`,,` 指令、`PIN:`、萬用碼 `*`、
/// 注音／拼音／同音字等特殊模式維持舊行為（清除，不送進文件）。
/// 方向二（英文 → 中文）：英文聯想的 marked 前綴（`engPrefix`）切回中文時，
/// 回填成 CIN 組字（小寫、長度不超過字表最大碼長），讓候選窗直接接續；
/// 超長或非法內容由 platform 端保留為英文字面，不默默丟失。
enum ModeSwitchHandoff {
    /// 一般 CIN 字根才可轉為英文字面；萬用碼、`,`、`PIN:` 等含非字母字元者回 nil。
    static func literalForEnglish(composing: String, isSpecialMode: Bool) -> String? {
        guard !isSpecialMode, !composing.isEmpty,
              composing.allSatisfy(isASCIILetter) else { return nil }
        return composing
    }

    /// 英文 marked 前綴轉 CIN 碼：小寫、全 ASCII 字母、長度 1...maxLength；不合格回 nil。
    static func chineseCode(fromEnglishPrefix prefix: String, maxLength: Int) -> String? {
        guard maxLength > 0, !prefix.isEmpty else { return nil }
        let code = prefix.lowercased()
        guard code.count <= maxLength, code.allSatisfy(isASCIILetter) else { return nil }
        return code
    }

    private static func isASCIILetter(_ ch: Character) -> Bool {
        let scalars = ch.unicodeScalars
        guard scalars.count == 1, let v = scalars.first?.value else { return false }
        return (65...90).contains(v) || (97...122).contains(v)
    }
}
