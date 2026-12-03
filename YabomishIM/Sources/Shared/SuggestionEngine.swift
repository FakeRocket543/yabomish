import Foundation

#if MINIMAL
/// MINIMAL 版：聯想引擎移除，保留型別介面讓 InputEngine 的 init 簽名不變。
final class SuggestionEngine {
    static let shared = SuggestionEngine()
    func suggest(recentCommitted: String, lastText: String) -> [String] { [] }
    func reloadCorpus() {}
}
#else
/// Suggestion engine: generates suggestions after commit.
final class SuggestionEngine {
    static let shared = SuggestionEngine()

    private let wikiCorpus: WikiCorpus
    private let bigramSuggest: BigramSuggest
    private let prefs: IMEPreferences

    init(wikiCorpus: WikiCorpus = .shared, bigramSuggest: BigramSuggest = .shared,
         prefs: IMEPreferences = DefaultPreferences.shared) {
        self.wikiCorpus = wikiCorpus
        self.bigramSuggest = bigramSuggest
        self.prefs = prefs
    }

    /// 語料下載完成後重讀（網路版首啟）。呼叫端需在 InputEngine.sync 內，
    /// 避免與 suggest() 查詢競態；重讀耗時與啟動相當。
    func reloadCorpus() {
        wikiCorpus.reload()
        bigramSuggest.reload()
    }

    private let skipChars: Set<String> = ["的","了","在","是","和","與","或","而","但","也","都","就","被","把","讓","給","從","到","對","為","著","過","嗎","呢","吧","啊","喔","哦","啦"]

    func suggest(recentCommitted: String, lastText: String) -> [String] {
        guard !recentCommitted.isEmpty else { return [] }
        let lastChar = String(recentCommitted.suffix(1))
        let isSkipChar = skipChars.contains(lastChar)

        let strategy = prefs.suggestStrategy
        let prefix = recentCommitted.count >= 2
            ? String(recentCommitted.suffix(min(4, recentCommitted.count))) : ""

        var suggestions: [String] = []
        var seen = Set<String>()

        let pool2 = (!isSkipChar && !prefix.isEmpty) ? wikiCorpus.suggestWordCorpus(prefix: prefix)
            .map { s in s.hasPrefix(prefix) ? String(s.dropFirst(prefix.count)) : s }
            .filter { !$0.isEmpty } : []

        var pool3: [String] = []
        if recentCommitted.count >= 2 {
            for len in stride(from: min(4, recentCommitted.count), through: 2, by: -1) {
                let p = String(recentCommitted.suffix(len))
                pool3 = wikiCorpus.suggestAllDomains(prefix: p)
                    .map { s in s.hasPrefix(p) ? String(s.dropFirst(p.count)) : s }
                    .filter { !$0.isEmpty }
                if !pool3.isEmpty { break }
            }
        }
        // Single-char domain fallback (e.g. jingjing-ti: "被" → "cue到", "很" → "chill")
        if pool3.isEmpty && recentCommitted.count >= 1 {
            let p = String(recentCommitted.suffix(1))
            pool3 = wikiCorpus.suggestDomainTerms(prefix: p, limit: 5)
        }

        // Jingjing-ti phrase expansion: independent pool, supports single-char prefix
        var poolJJ: [String] = []
        for len in stride(from: min(4, recentCommitted.count), through: 1, by: -1) {
            let p = String(recentCommitted.suffix(len))
            poolJJ = wikiCorpus.suggestJingjing(prefix: p, limit: 5)
            if !poolJJ.isEmpty { break }
        }

        var pool4: [String] = []
        if !isSkipChar && prefs.charSuggest {
            if recentCommitted.count >= 2 {
                let prev2 = String(recentCommitted.suffix(2).prefix(1))
                let prev1 = String(recentCommitted.suffix(1))
                pool4 += wikiCorpus.suggestTrigram(prev2: prev2, prev1: prev1)
            }
            pool4 += bigramSuggest.suggest(after: lastText)
        }

        // Emoji suggestions: first (default — they were being truncated when other
        // pools filled the 10-slot limit), last (text wins, shown only if slots
        // remain), or off.
        var emojiPool: [String] = []
        if prefs.emojiSuggest {
            for e in wikiCorpus.suggestEmoji(for: lastChar, limit: 3) {
                if seen.insert(e).inserted { emojiPool.append(e) }
            }
        }
        func appendTextPool(_ pool: [String]) {
            for s in pool where seen.insert(s).inserted {
                if !wikiCorpus.isRegionDemoted(s) { suggestions.append(s) }
            }
        }

        // FEAT-004：已保存的完整層順序（suggestLayerOrder）優先，emoji 依其位置插入。
        // 沒有或不合法時走下方的舊路徑，行為與加入這個鍵之前相同。
        if let order = SuggestionLayerOrder.validated(prefs.suggestLayerOrder) {
            return SuggestionLayerOrder.merge(
                order: order,
                pools: ["word": pool2 + poolJJ, "domain": pool3, "char": pool4, "emoji": emojiPool],
                keep: { !wikiCorpus.isRegionDemoted($0) },
                limit: 10)
        }

        if prefs.emojiFirst { suggestions.append(contentsOf: emojiPool) }

        let ordered: [[String]]
        switch strategy {
        case "domain": ordered = [poolJJ, pool3, pool2, pool4]
        case "char":   ordered = [pool4, poolJJ, pool2, pool3]
        default:       ordered = [pool2, poolJJ, pool3, pool4]
        }
        for pool in ordered { appendTextPool(pool) }

        // emojiFirst == false：文字聯想填完後才補上，超過 10 格自然截斷
        if !prefs.emojiFirst { suggestions.append(contentsOf: emojiPool) }

        return Array(suggestions.prefix(10))
    }

}
#endif
