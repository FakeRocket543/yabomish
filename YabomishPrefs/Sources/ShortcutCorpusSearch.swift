#if !MINIMAL
import Foundation

struct CorpusHit: Equatable {
    let label: String
    let words: [String]
}

/// 詞庫（WBMM bin）查詢、斷詞預覽與 CSV 匯出資料。
enum ShortcutCorpusSearch {
    /// 查詢詞在全部詞庫與使用者快捷碼中的匹配結果；找不到時回傳一筆空結果。
    static func search(query: String, shortcuts: [ShortcutItem]) -> [CorpusHit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        var results: [CorpusHit] = []

        let resDirs = PrefsStore.imResourcesCandidates
        let bins: [(String, String)] = DomainData.allDomains.map { ($0.file, $0.label) } + [
            ("chengyu", "成語"), ("phrases", "萌典詞組"), ("ner_phrases", "NER 詞組"),
            ("word_ngram", "維基詞頻"), ("word_news", "新聞詞頻"), ("yoji", "日本熟語"),
        ]
        for (file, label) in bins {
            guard let resDir = resDirs.first(where: {
                FileManager.default.fileExists(atPath: $0 + "/\(file).bin")
            }) else { continue }
            let path = resDir + "/\(file).bin"
            let words = wbmmMatch(path: path, query: q)
            if !words.isEmpty {
                results.append(CorpusHit(label: label, words: words))
            }
        }

        if shortcuts.contains(where: { $0.content.contains(q) || $0.code == q }) {
            let matched = shortcuts.filter { $0.content.contains(q) }.map(\.content)
            results.append(CorpusHit(label: "使用者快捷碼", words: matched.isEmpty ? [q] : Array(matched.prefix(5))))
        }

        if results.isEmpty {
            results.append(CorpusHit(label: "", words: []))
        }
        return results
    }

    /// Return matched words from a WBMM bin for the given query.
    /// All bins use suffix format: key + value = full word.
    private static func wbmmMatch(path: String, query: String) -> [String] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
              data.count >= 16, data[0] == 0x57, data[1] == 0x42, data[2] == 0x4D, data[3] == 0x4D
        else { return [] }
        let kc = Int(PrefsBinaryReader.u32(data, 4))
        let ki = Int(PrefsBinaryReader.u32(data, 8))
        let vi = Int(PrefsBinaryReader.u32(data, 12))
        var found = Set<String>()

        for plen in 1...query.count {
            let prefix = String(query.prefix(plen))
            let prefixBytes = Array(prefix.utf8)
            var lo = 0, hi = kc - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let eo = ki + mid * 12
                guard eo + 12 <= data.count else { break }
                let so = Int(PrefsBinaryReader.u32(data, eo))
                let sl = Int(PrefsBinaryReader.u16(data, eo + 4))
                guard so + sl <= data.count else { break }
                let key = Array(data[so..<(so + sl)])
                if key == prefixBytes {
                    let vs = Int(PrefsBinaryReader.u32(data, eo + 6))
                    let vc = Int(PrefsBinaryReader.u16(data, eo + 10))
                    for j in 0..<vc {
                        let vo = vi + (vs + j) * 6
                        guard vo + 6 <= data.count else { break }
                        let vso = Int(PrefsBinaryReader.u32(data, vo))
                        let vsl = Int(PrefsBinaryReader.u16(data, vo + 4))
                        guard vso + vsl <= data.count else { continue }
                        if let v = String(data: data[vso..<(vso + vsl)], encoding: .utf8) {
                            let full = prefix + v
                            if full.hasPrefix(query) { found.insert(full) }
                        }
                    }
                    break
                }
                if key.lexicographicallyPrecedes(prefixBytes) { lo = mid + 1 } else { hi = mid - 1 }
            }
            if found.count >= 8 { break }
        }
        return Array(found.sorted().prefix(8))
    }

    /// 查詢文字的繁中斷詞預覽（NLTokenizer；純本機，無模型下載）。
    static func segmentationTokens(query: String) -> [String] {
        ChineseWordSegmenter.words(in: query.trimmingCharacters(in: .whitespaces))
    }

    /// 查詢結果 CSV 全文（UTF-8 BOM 讓 Excel 直接開啟中文不亂碼，與查字歷史匯出一致）。
    static func csvText(_ hits: [CorpusHit]) -> String {
        var lines = ["詞庫,詞條"]
        for hit in hits {
            for word in hit.words {
                lines.append("\(csvEscape(hit.label)),\(csvEscape(word))")
            }
        }
        return "\u{FEFF}" + lines.joined(separator: "\n") + "\n"
    }
}
#endif
