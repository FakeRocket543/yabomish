import Foundation

/// 台灣用語詞彙轉換（issue #58）。
///
/// 資料來自 `YabomishIM/Resources/tw_terms.json`（`tools/build_tw_terms.py` 由 OpenCC
/// TWPhrases／TWPhrasesRev／TWVariants 產生；Apache-2.0，見 NOTICE）。
/// runtime 只做最長匹配，不引入 OpenCC 套件，也不連網。
///
/// 邊界規則：
/// - `的士` 後面接 `兵` 時不快取詞彙，避免小說的「的士兵」被誤轉成「計程車兵」。
/// - 「計程車兵 → 的士兵」的修復由 `ClipboardProcessor.repairMisconvertedTerms`
///   在正向輸出與反向輸入兩端處理。
struct TaiwanTerms {
    private struct Payload: Decodable {
        let version: Int
        let source: String
        let forward: [String: String]
        let reverse: [String: String]
    }

    static let shared = loadBundled()

    let forward: [String: String]
    let reverse: [String: String]
    private let maxForwardKeyLength: Int
    private let maxReverseKeyLength: Int

    var forwardCount: Int { forward.count }
    var reverseCount: Int { reverse.count }

    init(forward: [String: String], reverse: [String: String]) {
        // OpenCC keys use pre-ICU traditional variants (e.g. 大衆公司, 彙編語言,
        // 僞代碼). Input goes through ICU Hans-Hant first, so canonicalize keys
        // through the same traditional round-trip to make those entries reachable.
        var canonical: [String: String] = [:]
        canonical.reserveCapacity(forward.count)
        for (key, value) in forward {
            // ICU does not fold a few variant characters; normalize them first so
            // keys like 方便麪 / 殭屍進程 become reachable from 方便面 / 僵尸进程.
            let prenormalized = key
                .replacingOccurrences(of: "麪", with: "面")
                .replacingOccurrences(of: "殭", with: "僵")
            let simplified = prenormalized.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? prenormalized
            let canonicalKey = simplified.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? simplified
            canonical[canonicalKey] = value
        }
        self.forward = canonical
        self.reverse = reverse
        self.maxForwardKeyLength = canonical.keys.map(\.count).max() ?? 0
        self.maxReverseKeyLength = reverse.keys.map(\.count).max() ?? 0
    }

    init?(data: Data) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        self.init(forward: payload.forward, reverse: payload.reverse)
    }

    static func loadBundled() -> TaiwanTerms {
        let candidates: [URL?] = [
            // App bundle（stable／dev／nano 皆由核心資源清單帶入）
            Bundle.main.url(forResource: "tw_terms", withExtension: "json"),
            // headless 測試 cwd = YabomishIM/（run_tests.sh）
            URL(fileURLWithPath: "Resources/tw_terms.json"),
            // 從 repo 根目錄直接執行
            URL(fileURLWithPath: "YabomishIM/Resources/tw_terms.json"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url), let terms = TaiwanTerms(data: data) {
                return terms
            }
        }
        return TaiwanTerms(forward: [:], reverse: [:])
    }

    /// 簡體→繁體（ICU 之後）：詞彙轉台灣用語。最長匹配；`的士兵` 不命中 `的士`。
    /// `的士` 只在句尾／標點／ASCII 後、或接常見計程車搭配字時才轉換；
    /// 避免「他的士氣」「他的士官」「著名的士林夜市」「的士兵」被誤切。
    private static let taxiFollowers: Set<Character> = [
        "司", "機", "站", "費", "票", "行", "街", "佬", "哥", "姐", "巴",
    ]

    static func allowsForward(key: String, following: Character?) -> Bool {
        guard key == "的士" else { return true }
        guard let next = following else { return true }
        if !next.isLetter || next.isASCII { return true }
        return taxiFollowers.contains(next)
    }

    func forwardConvert(_ text: String) -> String {
        convert(text, map: forward, maxKeyLength: maxForwardKeyLength) { key, following in
            Self.allowsForward(key: key, following: following)
        }
    }

    /// 台灣繁體→大陸繁體（ICU 之前）：詞彙還原（例：`軟體`→`軟件`）。
    func reverseConvert(_ text: String) -> String {
        convert(text, map: reverse, maxKeyLength: maxReverseKeyLength) { _, _ in true }
    }

    private func convert(_ text: String,
                         map: [String: String],
                         maxKeyLength: Int,
                         allowed: (String, Character?) -> Bool) -> String {
        guard !map.isEmpty, maxKeyLength > 0 else { return text }
        let chars = Array(text)
        var output = String()
        output.reserveCapacity(text.count)
        var i = 0
        while i < chars.count {
            let limit = min(maxKeyLength, chars.count - i)
            var matchLength = 0
            var matchValue: String?
            if limit > 0 {
                for len in stride(from: limit, through: 1, by: -1) {
                    let key = String(chars[i..<(i + len)])
                    guard let value = map[key] else { continue }
                    let following = i + len < chars.count ? chars[i + len] : nil
                    if allowed(key, following) {
                        matchLength = len
                        matchValue = value
                    }
                    // 最長字典命中即定案；被邊界規則擋下時也不退回較短詞。
                    break
                }
            }
            if let matchValue {
                output.append(matchValue)
                i += matchLength
            } else {
                output.append(chars[i])
                i += 1
            }
        }
        return output
    }
}
