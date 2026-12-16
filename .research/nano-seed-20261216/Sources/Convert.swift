import Foundation

/// 繁→簡逐字轉換（輸出模式用）。資料檔 t2s.json 隨 app 打包；
/// 轉換只影響送出文字，不影響組字與候選顯示（候選維持字表原字）。
enum Convert {
    private static let table: [String: String] = {
        guard let url = Bundle.main.url(forResource: "t2s", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else { return [:] }
        return dict
    }()

    /// 繁體單字 → 簡體單字（無對應回原字）
    static func toSimplified(_ text: String) -> String {
        guard !table.isEmpty else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            let s = String(ch)
            out.append(table[s] ?? s)
        }
        return out
    }
}
