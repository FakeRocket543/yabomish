import Foundation

#if MINIMAL
/// MINIMAL 版：聯想／詞庫（詞級語料、專業詞典、成語、萌典、兩岸用詞、emoji）整組以編譯旗標移除。
/// 保留最小型別介面（全部回傳空結果），讓 CandidateRanker、AppDelegate 等呼叫端不需逐一加旗標。
final class WikiCorpus {
    static let shared = WikiCorpus()
    static let domainKeys: [(key: String, file: String, label: String)] = []
    var domainBinCount: Int { 0 }
    func reloadDomains() {}
    func isRegionDemoted(_ term: String) -> Bool { false }
    func suggestDomainTerms(prefix: String, limit: Int = 3) -> [String] { [] }
    /// MINIMAL 無詞庫，回 nil 讓校訂略過 OOV 提示（不誤報）。
    func containsWord(_ word: String) -> Bool? { nil }
}
#else
/// Wiki corpus: trigram suggestions + NER phrase completion via mmap binary files.
final class WikiCorpus {
    static let shared = WikiCorpus()

    private let prefs: IMEPreferences

    // Trigram
    private var tgData: Data?
    private var tgKeyCount = 0
    private var tgKeysOff = 0
    private var tgOffsetsOff = 0
    private var tgCountsOff = 0
    private var tgValuesOff = 0

    // NER
    private var nerData: Data?
    private var nerKeyCount = 0
    /// NER 在拖曳順序中的 dense 優先序（只數實際載入成功的來源），
    /// 與 domainBins 的 priority 同一把尺；-1 = 未載入。
    private var nerPri = -1
    private var nerKeysOff = 0
    private var nerOffsetsOff = 0
    private var nerCountsOff = 0
    private var nerPhrasesOff = 0

    private var phData: Data?
    private var phKeyCount = 0
    private var phPri = -1
    private var phKeysOff = 0
    private var phOffsetsOff = 0
    private var phCountsOff = 0
    private var phPhrasesOff = 0

    // Word n-gram (WBMM)
    private var wbData: Data?
    private var wbKeyCount = 0
    private var wbKeyIndexOff = 0
    private var wbValIndexOff = 0

    // Emoji char map
    private var emojiMap: [String: [String]] = [:]

    // Region variant filter
    private var regionTW: Set<String> = []
    private var regionCN: Set<String> = []
    private struct DomainBin { let data: Data; let keyCount: Int; let keyIndexOff: Int; let valIndexOff: Int; let priority: Int }
    private var domainBins: [DomainBin] = []
    var domainBinCount: Int { domainBins.count }

    // Word-level news corpus (WBMM)
    private var wnData: Data?
    private var wnKeyCount = 0
    private var wnKeyIndexOff = 0
    private var wnValIndexOff = 0

    // Jingjing-ti phrase expansion (WBMM, loaded independently from domainBins)
    private var jjData: Data?
    private var jjKeyCount = 0
    private var jjKeyIndexOff = 0
    private var jjValIndexOff = 0

    /// All domain/corpus bins available for the third layer (checkbox + priority)
    /// Group 1: 一般詞庫
    static let generalDomainKeys: [(key: String, file: String, label: String)] = [
        ("domain_ner", "ner_phrases", "NER 詞組"),
        ("domain_phrases", "phrases", "萌典詞組"),
        ("domain_chengyu", "chengyu", "成語"),
        ("domain_jingjing", "terms_jingjing", "晶晶體"),
        ("domain_cn_slang", "terms_cn_slang", "中國流行語"),
        ("domain_xiehouyu", "terms_xiehouyu", "歇後語"),
        ("domain_kautian", "terms_kautian", "台灣俗諺"),
        ("domain_hakka", "terms_hakka", "客語辭典"),
        ("domain_placename", "terms_placename", "台灣地名"),
        ("domain_ttg", "terms_ttg", "學科術語"),
        ("domain_korean", "terms_korean", "韓語漢字詞"),
        ("domain_yoji", "yoji", "日本熟語"),
    ]
    /// Group 2: 專業詞典
    static let proDomainKeys: [(key: String, file: String, label: String)] = [
        ("domain_it", "terms_it", "資訊科技"), ("domain_biz", "terms_biz", "商業金融"),
        ("domain_law", "terms_law", "法律"), ("domain_med", "terms_med", "醫學"),
        ("domain_edu", "terms_edu", "教育"), ("domain_media", "terms_media", "新聞傳播"),
        ("domain_social", "terms_social", "社會行政"), ("domain_govt", "terms_govt", "政府機關"),
        ("domain_ee", "terms_ee", "電機電子"), ("domain_power", "terms_power", "電力"),
        ("domain_eng", "terms_eng", "土木水利"), ("domain_aero", "terms_aero", "航空太空"),
        ("domain_nuclear", "terms_nuclear", "核能"), ("domain_textile", "terms_textile", "紡織食品"),
        ("domain_mech", "terms_mech", "機械"),
        ("domain_math", "terms_math", "數學"), ("domain_phy", "terms_phy", "物理∕計量"),
        ("domain_chem", "terms_chem", "化學"),
        ("domain_bio", "terms_bio", "動物生態"), ("domain_botany", "terms_botany", "植物"),
        ("domain_fish", "terms_fish", "魚類"),
        ("domain_material", "terms_material", "材料∕礦物"),
        ("domain_agri", "terms_agri", "農林畜牧"),
        ("domain_geo", "terms_geo", "地理"), ("domain_placename_intl", "terms_placename_intl", "外國地名"),
        ("domain_marine", "terms_marine", "海事"),
        ("domain_mil", "terms_mil", "軍事"),
        ("domain_art", "terms_art", "藝術"),
    ]
    /// All keys combined
    static let domainKeys: [(key: String, file: String, label: String)] = generalDomainKeys + proDomainKeys

    init(prefs: IMEPreferences = DefaultPreferences.shared) {
        self.prefs = prefs
        loadTrigram()
        loadWordBigram()
        loadWordNews()
        loadJingjing()
        loadEmojiMap()
        loadRegionSets()
        reloadDomains()
    }

    /// 語料下載完成後重讀：與 init 同一組載入器。各 loader 皆為取代語意
    /// （讀檔失敗僅保留原狀），重複呼叫安全。解析約 15MB 表需數秒，
    /// 呼叫端應在 InputEngine.sync 內執行，避免與查詢競態。
    func reload() {
        loadTrigram()
        loadWordBigram()
        loadWordNews()
        loadJingjing()
        loadEmojiMap()
        loadRegionSets()
        reloadDomains()
    }

    private func resolvePath(name: String, ext: String) -> String? {
        let shared = AppConstants.sharedDir + "/\(name).\(ext)"
        if FileManager.default.fileExists(atPath: shared) { return shared }
        return Bundle.main.path(forResource: name, ofType: ext)
    }

    private func loadEmojiMap() {
        guard let p = resolvePath(name: "emoji_char_map", ext: "json") else { return }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p)) }
        catch { DebugLog.log("WikiCorpus loadEmojiMap: \(error.localizedDescription)"); return }
        guard let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: [String]] else {
            DebugLog.log("WikiCorpus: failed to parse emoji_char_map.json")
            return
        }
        emojiMap = obj
    }

    func suggestEmoji(for char: String, limit: Int = 2) -> [String] {
        Array((emojiMap[char] ?? []).prefix(limit))
    }

    private func loadRegionSets() {
        // 兩岸詞集載入：找不到檔或讀取失敗都要留下線索（檔案路徑＋錯誤描述），
        // 不再 silently try? — 否則過濾功能靜默失效難以診斷。
        if let p = resolvePath(name: "region_tw", ext: "txt") {
            do {
                let s = try String(contentsOfFile: p, encoding: .utf8)
                regionTW = Set(s.split(separator: "\n").map(String.init))
            } catch {
                DebugLog.log("WikiCorpus loadRegionSets: read region_tw failed (\(p)): \(error.localizedDescription)")
            }
        } else {
            DebugLog.log("WikiCorpus loadRegionSets: region_tw.txt not found")
        }
        if let p = resolvePath(name: "region_cn", ext: "txt") {
            do {
                let s = try String(contentsOfFile: p, encoding: .utf8)
                regionCN = Set(s.split(separator: "\n").map(String.init))
            } catch {
                DebugLog.log("WikiCorpus loadRegionSets: read region_cn failed (\(p)): \(error.localizedDescription)")
            }
        } else {
            DebugLog.log("WikiCorpus loadRegionSets: region_cn.txt not found")
        }
        DebugLog.log("WikiCorpus: region sets loaded — TW \(regionTW.count), CN \(regionCN.count)")
    }

    /// Returns true if the term should be demoted based on current region variant.
    func isRegionDemoted(_ term: String) -> Bool {
        if prefs.regionVariant == "tw" { return regionCN.contains(term) }
        if prefs.regionVariant == "cn" { return regionTW.contains(term) }
        return false
    }

    func reloadDomains() {
        domainBins.removeAll()
        nerData = nil; nerKeyCount = 0; nerPri = -1
        phData = nil; phKeyCount = 0; phPri = -1
        loadJingjing()
        // Use DomainOrderManager order (drag-reorder position = priority)
        let orderedKeys = DomainOrderManager.shared.allOrderedKeys()
        let keyToFile = Dictionary(uniqueKeysWithValues: Self.domainKeys.map { ($0.key, $0.file) })
        // dense 計數：只有實際載入成功的來源才佔優先序位置，NER/詞組/bin 同一把尺
        var nextPri = 0
        for key in orderedKeys {
            guard prefs.domainEnabled(key),
                  let file = keyToFile[key] else { continue }
            if key == "domain_ner" { if loadNER() { nerPri = nextPri; nextPri += 1 }; continue }
            if key == "domain_phrases" { if loadPhrases() { phPri = nextPri; nextPri += 1 }; continue }
            if key == "domain_jingjing" { continue } // loaded independently
            guard let p = resolvePath(name: file, ext: "bin") else { continue }
            let d: Data
            do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
            catch { DebugLog.log("WikiCorpus reloadDomains \(file): \(error.localizedDescription)"); continue }
            guard let h = Self.validWBMMHeader(d) else { continue }
            // priority = dense position among loaded sources (no domainPriority pref)
            domainBins.append(DomainBin(data: d, keyCount: h.keyCount,
                                        keyIndexOff: h.keyIndexOff, valIndexOff: h.valIndexOff, priority: nextPri))
            nextPri += 1
        }
    }

    /// Query all enabled domain bins + NER/phrases, sorted by priority
    func suggestAllDomains(prefix: String, limit: Int = 5) -> [String] {
        var results: [String] = []
        var seen = Set<String>()

        // Collect (priority, results) pairs
        var ranked: [(pri: Int, vals: [String])] = []

        // NER／萌典詞組：dense 優先序在 reloadDomains 記錄（與 domainBins 同尺）
        // NER phrases
        if nerData != nil && nerKeyCount > 0 {
            let pri = nerPri
            let hits = suggestPhrases(after: String(prefix.suffix(1)), limit: 5)
                .filter { $0.hasPrefix(prefix) }
                .map { String($0.dropFirst(prefix.count)) }
                .filter { !$0.isEmpty }
            if !hits.isEmpty { ranked.append((pri, hits)) }
        }

        // Phrase dictionary
        if phData != nil && phKeyCount > 0 {
            let pri = phPri
            let hits = phraseCompletions(for: prefix)
            if !hits.isEmpty { ranked.append((pri, hits)) }
        }

        // WBMM bins
        for bin in domainBins {
            let hits = queryWBMM(data: bin.data, keyCount: bin.keyCount, keyIndexOff: bin.keyIndexOff,
                                 valIndexOff: bin.valIndexOff, key: prefix, limit: 3)
            if !hits.isEmpty { ranked.append((bin.priority, hits)) }
        }

        ranked.sort { $0.pri < $1.pri }
        for (_, vals) in ranked {
            for v in vals where seen.insert(v).inserted {
                results.append(v)
                if results.count >= limit { return results }
            }
        }
        return results
    }

    func suggestDomainTerms(prefix: String, limit: Int = 3) -> [String] {
        guard !domainBins.isEmpty else { return [] }
        var results: [String] = []
        var seen = Set<String>()
        for bin in domainBins {
            for s in queryWBMM(data: bin.data, keyCount: bin.keyCount, keyIndexOff: bin.keyIndexOff,
                               valIndexOff: bin.valIndexOff, key: prefix, limit: limit - results.count)
            where seen.insert(s).inserted { results.append(s) }
            if results.count >= limit { return results }
        }
        return results
    }

    // MARK: - Load

    private static func validWBMMHeader(_ d: Data) -> (keyCount: Int, keyIndexOff: Int, valIndexOff: Int)? {
        guard d.count >= 16, d[0] == 0x57, d[1] == 0x42, d[2] == 0x4D, d[3] == 0x4D else { return nil }
        let kc = Int(d.u32(4)), ki = Int(d.u32(8)), vi = Int(d.u32(12))
        guard ki >= 16, ki < vi, vi <= d.count else { return nil }
        guard kc >= 0, kc <= (vi - ki) / 12 else { return nil }
        return (kc, ki, vi)
    }

    private static func validPhraseHeader(_ d: Data, magic: [UInt8]) -> (keyCount: Int, keysOff: Int, offsetsOff: Int, countsOff: Int, phrasesOff: Int)? {
        guard d.count >= 12, d[0] == magic[0], d[1] == magic[1], d[2] == magic[2], d[3] == magic[3] else { return nil }
        let kc = Int(d.u32(4))
        guard kc >= 0, kc <= (d.count - 8) / 10 else { return nil }
        let keysOff = 8
        let offsetsOff = keysOff + kc * 4
        let countsOff = offsetsOff + kc * 4
        let phrasesOff = countsOff + kc * 2
        guard phrasesOff <= d.count else { return nil }
        return (kc, keysOff, offsetsOff, countsOff, phrasesOff)
    }

    private func loadTrigram() {
        guard let p = resolvePath(name: "trigram", ext: "bin") else { return }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch { DebugLog.log("WikiCorpus loadTrigram: \(error.localizedDescription)"); return }
        guard d.count >= 12, d[0] == 0x54, d[1] == 0x47, d[2] == 0x4D, d[3] == 0x4D else { return }
        let kc = Int(d.u32(4))
        guard kc >= 0, kc <= (d.count - 8) / 14 else { return }
        let keysOff = 8
        let offsetsOff = keysOff + kc * 8
        let countsOff = offsetsOff + kc * 4
        let valuesOff = countsOff + kc * 2
        guard valuesOff <= d.count else { return }
        tgKeyCount = kc; tgKeysOff = keysOff; tgOffsetsOff = offsetsOff
        tgCountsOff = countsOff; tgValuesOff = valuesOff
        tgData = d
    }

    @discardableResult
    private func loadNER() -> Bool {
        guard let p = resolvePath(name: "ner_phrases", ext: "bin") else { return false }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch { DebugLog.log("WikiCorpus loadNER: \(error.localizedDescription)"); return false }
        guard let h = Self.validPhraseHeader(d, magic: [0x4E, 0x52, 0x4D, 0x4D]) else { return false }
        nerKeyCount = h.keyCount; nerKeysOff = h.keysOff; nerOffsetsOff = h.offsetsOff
        nerCountsOff = h.countsOff; nerPhrasesOff = h.phrasesOff
        nerData = d
        return true
    }

    @discardableResult
    private func loadPhrases() -> Bool {
        guard let p = resolvePath(name: "phrases", ext: "bin") else { return false }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch { DebugLog.log("WikiCorpus loadPhrases: \(error.localizedDescription)"); return false }
        guard let h = Self.validPhraseHeader(d, magic: [0x50, 0x48, 0x4D, 0x4D]) else { return false }
        phKeyCount = h.keyCount; phKeysOff = h.keysOff; phOffsetsOff = h.offsetsOff
        phCountsOff = h.countsOff; phPhrasesOff = h.phrasesOff
        phData = d
        return true
    }

    private func loadWordBigram() {
        guard let p = resolvePath(name: "word_ngram", ext: "bin")
                    ?? resolvePath(name: "word_bigram", ext: "bin") else { return }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch { DebugLog.log("WikiCorpus loadWordBigram: \(error.localizedDescription)"); return }
        guard let h = Self.validWBMMHeader(d) else { return }
        wbKeyCount = h.keyCount; wbKeyIndexOff = h.keyIndexOff; wbValIndexOff = h.valIndexOff
        wbData = d
    }

    private func loadWordNews() {
        guard let p = resolvePath(name: "word_news", ext: "bin") else { return }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch { DebugLog.log("WikiCorpus loadWordNews: \(error.localizedDescription)"); return }
        guard let h = Self.validWBMMHeader(d) else { return }
        wnKeyCount = h.keyCount; wnKeyIndexOff = h.keyIndexOff; wnValIndexOff = h.valIndexOff
        wnData = d
    }

    private func loadJingjing() {
        guard prefs.domainEnabled("domain_jingjing"),
              let p = resolvePath(name: "terms_jingjing", ext: "bin") else {
            jjData = nil; jjKeyCount = 0; jjKeyIndexOff = 0; jjValIndexOff = 0
            return
        }
        let d: Data
        do { d = try Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe) }
        catch {
            DebugLog.log("WikiCorpus loadJingjing: \(error.localizedDescription)")
            jjData = nil; jjKeyCount = 0; jjKeyIndexOff = 0; jjValIndexOff = 0
            return
        }
        guard let h = Self.validWBMMHeader(d) else {
            jjData = nil; jjKeyCount = 0; jjKeyIndexOff = 0; jjValIndexOff = 0
            return
        }
        jjKeyCount = h.keyCount; jjKeyIndexOff = h.keyIndexOff; jjValIndexOff = h.valIndexOff
        jjData = d
        DebugLog.log("WikiCorpus: jingjing loaded — \(jjKeyCount) keys")
    }

    /// Jingjing-ti phrase expansion: single-char prefix → suffix completions
    func suggestJingjing(prefix: String, limit: Int = 5) -> [String] {
        queryWBMM(data: jjData, keyCount: jjKeyCount, keyIndexOff: jjKeyIndexOff,
                  valIndexOff: jjValIndexOff, key: prefix, limit: limit)
    }

    /// Second layer: query word corpus based on user preference (moedict/wiki/news)
    func suggestWordCorpus(prefix: String, limit: Int = 5) -> [String] {
        let corpus = prefs.wordCorpus
        switch corpus {
        case "moedict":
            return phraseCompletions(for: prefix, limit: limit)
        case "news":
            return queryWBMM(data: wnData, keyCount: wnKeyCount, keyIndexOff: wnKeyIndexOff,
                             valIndexOff: wnValIndexOff, key: prefix, limit: limit)
        default: // "wiki"
            return suggestWordNgram(context: [prefix], limit: limit)
        }
    }

    // MARK: - Trigram query

    func suggestTrigram(prev2: String, prev1: String, limit: Int = 4) -> [String] {
        guard let d = tgData, tgKeyCount > 0,
              let s0 = prev2.unicodeScalars.first, let s1 = prev1.unicodeScalars.first else { return [] }
        let t0 = s0.value, t1 = s1.value
        var lo = 0, hi = tgKeyCount - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let off = tgKeysOff + mid * 8
            let k0 = d.u32(off), k1 = d.u32(off + 4)
            if k0 == t0 && k1 == t1 {
                return Self.readTgValues(d, offsetsOff: tgOffsetsOff, countsOff: tgCountsOff,
                                         valuesOff: tgValuesOff, at: mid, limit: limit)
            }
            else if k0 < t0 || (k0 == t0 && k1 < t1) { lo = mid + 1 }
            else { hi = mid - 1 }
        }
        return []
    }

    private static func readTgValues(_ d: Data, offsetsOff: Int, countsOff: Int,
                                       valuesOff: Int, at idx: Int, limit: Int) -> [String] {
        let lim = max(0, limit)
        guard lim > 0 else { return [] }
        let valOff = Int(d.u32(offsetsOff + idx * 4))
        let count = min(Int(d.u16(countsOff + idx * 2)), lim)
        var r: [String] = []
        for i in 0..<count {
            let off = valuesOff + (valOff + i) * 4
            guard off + 4 <= d.count else { break }
            if let s = Unicode.Scalar(d.u32(off)) { r.append(String(s)) }
        }
        return r
    }

    // MARK: - NER / Phrase queries

    func suggestPhrases(after char: String, limit: Int = 4) -> [String] {
        guard let d = nerData, nerKeyCount > 0,
              let s = char.unicodeScalars.first else { return [] }
        let target = s.value
        var lo = 0, hi = nerKeyCount - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let k = d.u32(nerKeysOff + mid * 4)
            if k == target { return Self.readPhrases(d, keysOff: nerKeysOff, offsetsOff: nerOffsetsOff,
                                                       countsOff: nerCountsOff, phrasesOff: nerPhrasesOff, at: mid, limit: limit) }
            else if k < target { lo = mid + 1 } else { hi = mid - 1 }
        }
        return []
    }

    func phraseCompletions(for prefix: String, limit: Int = 3) -> [String] {
        guard prefix.count >= 2, let first = prefix.first else { return [] }
        var results: [String] = []
        for phrase in phraseLookup(char: String(first), limit: 30) {
            if phrase.hasPrefix(prefix) && phrase.count > prefix.count {
                results.append(String(phrase.dropFirst(prefix.count)))
                if results.count >= limit { break }
            }
        }
        return results
    }

    /// Given a prefix (e.g. "馬達"), return completions (e.g. "加斯加")
    func completions(for prefix: String, limit: Int = 3) -> [String] {
        guard prefix.count >= 2, let first = prefix.first else { return [] }
        // Search both NER and phrase dictionary
        var results: [String] = []
        var seen = Set<String>()

        // Phrase dictionary first (broader coverage)
        for phrase in phraseLookup(char: String(first), limit: 30) {
            if phrase.hasPrefix(prefix) && phrase.count > prefix.count {
                let remainder = String(phrase.dropFirst(prefix.count))
                if seen.insert(remainder).inserted { results.append(remainder) }
                if results.count >= limit { return results }
            }
        }

        // Then NER
        let all = suggestPhrases(after: String(first), limit: 20)
        for phrase in all {
            if phrase.hasPrefix(prefix) && phrase.count > prefix.count {
                let remainder = String(phrase.dropFirst(prefix.count))
                if seen.insert(remainder).inserted { results.append(remainder) }
                if results.count >= limit { break }
            }
        }
        return results
    }

    private func phraseLookup(char: String, limit: Int = 30) -> [String] {
        guard let d = phData, phKeyCount > 0,
              let s = char.unicodeScalars.first else { return [] }
        let target = s.value
        var lo = 0, hi = phKeyCount - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let k = d.u32(phKeysOff + mid * 4)
            if k == target { return Self.readPhrases(d, keysOff: phKeysOff, offsetsOff: phOffsetsOff,
                                                       countsOff: phCountsOff, phrasesOff: phPhrasesOff, at: mid, limit: limit) }
            else if k < target { lo = mid + 1 } else { hi = mid - 1 }
        }
        return []
    }

    private static func readPhrases(_ d: Data, keysOff: Int, offsetsOff: Int,
                                    countsOff: Int, phrasesOff: Int, at idx: Int, limit: Int) -> [String] {
        let lim = max(0, limit)
        guard lim > 0 else { return [] }
        var pos = phrasesOff + Int(d.u32(offsetsOff + idx * 4))
        let count = min(Int(d.u16(countsOff + idx * 2)), lim)
        var r: [String] = []
        for _ in 0..<count {
            guard pos >= 0, pos < d.count else { break }
            let len = Int(d[pos]); pos += 1
            guard pos + len * 4 <= d.count else { break }
            var s = ""
            for _ in 0..<len {
                if let sc = Unicode.Scalar(d.u32(pos)) { s.append(Character(sc)) }
                pos += 4
            }
            r.append(s)
        }
        return r
    }

    // MARK: - Word n-gram

    func suggestWordNgram(context: [String], limit: Int = 3) -> [String] {
        if context.count >= 2 {
            let key3 = context[context.count - 2] + "\t" + context[context.count - 1]
            let r = queryWBMM(data: wbData, keyCount: wbKeyCount, keyIndexOff: wbKeyIndexOff,
                              valIndexOff: wbValIndexOff, key: key3, limit: limit)
            if !r.isEmpty { return r }
        }
        if let last = context.last {
            return queryWBMM(data: wbData, keyCount: wbKeyCount, keyIndexOff: wbKeyIndexOff,
                             valIndexOff: wbValIndexOff, key: last, limit: limit)
        }
        return []
    }

    // MARK: - WBMM binary search

    private func queryWBMM(data d: Data?, keyCount: Int, keyIndexOff: Int,
                           valIndexOff: Int, key: String, limit: Int) -> [String] {
        let lim = max(0, limit)
        guard let d = d, keyCount > 0, lim > 0 else { return [] }
        let target = Array(key.utf8)
        var lo = 0, hi = keyCount - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let entryOff = keyIndexOff + mid * 12
            guard entryOff + 12 <= d.count else { return [] }
            let strOff = Int(d.u32(entryOff))
            let strLen = Int(d.u16(entryOff + 4))
            guard strOff >= 0, strOff + strLen <= d.count else { return [] }
            let cmp = compareUTF8(d, off: strOff, len: strLen, with: target)
            if cmp == 0 {
                let valStart = Int(d.u32(entryOff + 6))
                let valCount = min(Int(d.u16(entryOff + 10)), lim)
                var r: [String] = []
                for i in 0..<valCount {
                    let vOff = valIndexOff + (valStart + i) * 6
                    guard vOff + 6 <= d.count else { break }
                    let vStrOff = Int(d.u32(vOff))
                    let vStrLen = Int(d.u16(vOff + 4))
                    guard vStrOff >= 0, vStrOff + vStrLen <= d.count else { continue }
                    if let s = String(data: d[vStrOff..<(vStrOff + vStrLen)], encoding: .utf8) { r.append(s) }
                }
                return r
            } else if cmp < 0 { lo = mid + 1 } else { hi = mid - 1 }
        }
        return []
    }

    /// Test-only raw WBMM parser probe for fuzz coverage (#80): validates header and
    /// exercises the same queryWBMM/wbmmContains bounds checks used by corpus bins.
    func fuzzWBMMRawForTesting(_ d: Data, key: String, limit: Int = 3) -> [String] {
        guard let h = Self.validWBMMHeader(d) else { return [] }
        return queryWBMM(data: d, keyCount: h.keyCount, keyIndexOff: h.keyIndexOff,
                         valIndexOff: h.valIndexOff, key: key, limit: limit)
    }

    func fuzzWBMMContainsForTesting(_ d: Data, word: String) -> Bool {
        guard let h = Self.validWBMMHeader(d) else { return false }
        return wbmmContains(data: d, keyCount: h.keyCount, keyIndexOff: h.keyIndexOff,
                            valIndexOff: h.valIndexOff, word: word)
    }

    /// Test-only deep reader probes for TGMM/NRMM/PHMM payload fuzz (#80).
    func fuzzTGReadersForTesting(_ d: Data, limit: Int = 3) -> Int {
        guard d.count >= 12, d[0] == 0x54, d[1] == 0x47, d[2] == 0x4D, d[3] == 0x4D else { return 0 }
        let kc = Int(d.u32(4)); guard kc >= 0, kc <= (d.count - 8) / 14 else { return 0 }
        let keysOff = 8, offsetsOff = keysOff + kc * 8, countsOff = offsetsOff + kc * 4
        let valuesOff = countsOff + kc * 2
        guard valuesOff <= d.count else { return 0 }
        var total = 0
        for idx in 0..<min(kc, 8) {
            total += Self.readTgValues(d, offsetsOff: offsetsOff, countsOff: countsOff,
                                       valuesOff: valuesOff, at: idx, limit: limit).count
        }
        return total
    }

    func fuzzPhraseReadersForTesting(_ d: Data, magic: [UInt8], limit: Int = 3) -> Int {
        guard let h = Self.validPhraseHeader(d, magic: magic) else { return 0 }
        var total = 0
        for idx in 0..<min(h.keyCount, 8) {
            total += Self.readPhrases(d, keysOff: h.keysOff, offsetsOff: h.offsetsOff,
                                      countsOff: h.countsOff, phrasesOff: h.phrasesOff,
                                      at: idx, limit: limit).count
        }
        return total
    }

    /// Test-only header validation probes for TGMM/NRMM/PHMM fuzz coverage (#80).
    func fuzzCorpusHeadersForTesting(_ d: Data) -> (tg: Bool, nr: Bool, ph: Bool) {
        let tg: Bool = {
            guard d.count >= 12, d[0] == 0x54, d[1] == 0x47, d[2] == 0x4D, d[3] == 0x4D else { return false }
            let kc = Int(d.u32(4)); guard kc >= 0, kc <= (d.count - 8) / 14 else { return false }
            return 8 + kc * 14 <= d.count
        }()
        let nr = Self.validPhraseHeader(d, magic: [0x4E, 0x52, 0x4D, 0x4D]) != nil
        let ph = Self.validPhraseHeader(d, magic: [0x50, 0x48, 0x4D, 0x4D]) != nil
        return (tg, nr, ph)
    }

    /// 詞庫是否收錄此詞（精確比對 WBMM 的 key+suffix；資料未載入時回 nil）。
    func containsWord(_ word: String) -> Bool? {
        guard word.count >= 2 else { return nil }
        var searched = false
        if let d = wbData, wbKeyCount > 0 {
            searched = true
            if wbmmContains(data: d, keyCount: wbKeyCount, keyIndexOff: wbKeyIndexOff,
                            valIndexOff: wbValIndexOff, word: word) { return true }
        }
        if let d = wnData, wnKeyCount > 0 {
            searched = true
            if wbmmContains(data: d, keyCount: wnKeyCount, keyIndexOff: wnKeyIndexOff,
                            valIndexOff: wnValIndexOff, word: word) { return true }
        }
        return searched ? false : nil
    }

    private func wbmmContains(data d: Data, keyCount: Int, keyIndexOff: Int,
                              valIndexOff: Int, word: String) -> Bool {
        guard word.count >= 1 else { return false }
        for plen in 1...word.count {
            let prefix = String(word.prefix(plen))
            let target = Array(prefix.utf8)
            var lo = 0, hi = keyCount - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let eo = keyIndexOff + mid * 12
                guard eo + 12 <= d.count else { break }
                let so = Int(d.u32(eo))
                let sl = Int(d.u16(eo + 4))
                guard so >= 0, so + sl <= d.count else { break }
                let cmp = compareUTF8(d, off: so, len: sl, with: target)
                if cmp == 0 {
                    let vs = Int(d.u32(eo + 6))
                    let vc = min(Int(d.u16(eo + 10)), 128)
                    for j in 0..<vc {
                        let vo = valIndexOff + (vs + j) * 6
                        guard vo + 6 <= d.count else { break }
                        let vso = Int(d.u32(vo))
                        let vsl = Int(d.u16(vo + 4))
                        guard vso >= 0, vso + vsl <= d.count else { continue }
                        if let suffix = String(data: d[vso..<(vso + vsl)], encoding: .utf8),
                           prefix + suffix == word { return true }
                    }
                    break
                }
                if cmp < 0 { lo = mid + 1 } else { hi = mid - 1 }
            }
        }
        return false
    }

    private func compareUTF8(_ d: Data, off: Int, len: Int, with target: [UInt8]) -> Int {
        let n = min(len, target.count)
        for i in 0..<n {
            guard off + i < d.count else { return -1 }
            let a = d[off + i], b = target[i]
            if a != b { return a < b ? -1 : 1 }
        }
        return len < target.count ? -1 : (len > target.count ? 1 : 0)
    }
}
#endif

// MARK: - Data helpers (MINIMAL 版也需要 — CINTable 讀 .bin 用)
extension Data {
    func u32(_ off: Int) -> UInt32 {
        guard off >= 0, off + 4 <= count else { return 0 }
        // loadUnaligned: .bin offsets are not guaranteed 4-byte aligned;
        // aligned load would trap. iOS DataBinaryHelpers already uses this.
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self).littleEndian }
    }
    func u16(_ off: Int) -> UInt16 {
        guard off >= 0, off + 2 <= count else { return 0 }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt16.self).littleEndian }
    }
}
