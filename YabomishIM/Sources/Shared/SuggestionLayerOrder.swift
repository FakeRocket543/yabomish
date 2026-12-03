import Foundation

/// 聯想層順序（FEAT-004）。純函式，只依賴 Foundation，IM、設定程式與測試共用。
///
/// 完整順序存在 UserDefaults 的 `suggestLayerOrder`（字串陣列，四個層 id 各出現一次）。
/// 沒有這個鍵、或內容不合法時，沿用舊的三種策略（suggestStrategy）與 emojiFirst 推導順序，
/// 行為與加入這個鍵之前完全相同。
enum SuggestionLayerOrder {

    /// 四個聯想層的 id。word 包含詞級語料與京京體片語擴充；domain 是專業詞庫；char 是字級 bigram／trigram；emoji 是 Emoji 聯想。
    static let layerIDs: [String] = ["word", "domain", "char", "emoji"]

    /// 驗證已保存的順序：必須正好是四個層 id 各一次。合法回傳該順序，否則回傳 nil。
    static func validated(_ saved: [String]?) -> [String]? {
        guard let saved, saved.count == layerIDs.count,
              Set(saved) == Set(layerIDs) else { return nil }
        return saved
    }

    /// 舊版推導：三種策略加上 emojiFirst，與加入 suggestLayerOrder 之前的行為一致。
    /// strategy 只認 domain 與 char，其餘（含 general）都當成 general。
    static func legacyOrder(strategy: String, emojiFirst: Bool) -> [String] {
        var order: [String]
        switch strategy {
        case "domain": order = ["domain", "word", "char"]
        case "char":   order = ["char", "word", "domain"]
        default:       order = ["word", "domain", "char"]
        }
        order.insert("emoji", at: emojiFirst ? 0 : order.count)
        return order
    }

    /// 最終使用的順序：合法的已保存順序優先，否則回落舊推導。
    static func resolve(saved: [String]?, strategy: String, emojiFirst: Bool) -> [String] {
        validated(saved) ?? legacyOrder(strategy: strategy, emojiFirst: emojiFirst)
    }

    /// 依層順序合併候選（FEAT-004）。pools 以層 id 為鍵。
    /// emoji 候選先佔位，文字層遇到相同字串會略過，所以 emoji 永遠出現在它自己的位置。
    /// 文字候選經 keep 過濾（區域降權）；emoji 不過濾。結果最多 limit 筆。
    static func merge(order: [String], pools: [String: [String]],
                      keep: (String) -> Bool, limit: Int) -> [String] {
        var seen = Set(pools["emoji"] ?? [])
        var out: [String] = []
        for layer in order {
            if layer == "emoji" { out += pools["emoji"] ?? []; continue }
            for s in pools[layer] ?? [] where seen.insert(s).inserted {
                if keep(s) { out.append(s) }
            }
        }
        return Array(out.prefix(limit))
    }

    /// 由設定程式的順序推回舊鍵的值（suggestStrategy 與 emojiFirst），讓舊版 IM 仍讀得到合理的設定。
    /// 第一個非 emoji 的層決定 suggestStrategy；emoji 排在首位才算 emojiFirst。
    static func legacyKeys(for order: [String]) -> (strategy: String, emojiFirst: Bool) {
        let strategy: String
        switch order.first(where: { $0 != "emoji" }) {
        case "domain": strategy = "domain"
        case "char":   strategy = "char"
        default:       strategy = "general"
        }
        return (strategy, order.first == "emoji")
    }
}
