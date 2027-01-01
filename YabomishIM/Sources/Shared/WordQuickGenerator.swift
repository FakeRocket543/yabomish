import CoreFoundation
import Foundation

/// Pure-Foundation, on-device generator for 蝦米詞快拼 tables.
///
/// Nothing is bundled, downloaded or uploaded: the generator reads the user's own
/// `liu.cin` + user-selected local open corpora, writes `word_quick.tsv` locally
/// (0600), and leaves the result in Application Support for the input method.
struct WordQuickBuildConfig: Sendable {
    var cinPath: String
    var moedictPath: String?
    var newsPath: String?
    var wikiPath: String?
    var lengths: Set<Int>
    var pattern4: String
    var pattern3: String
    var pattern2: String
    var threshold: Int
    var maxSourceBytes: Int64
    /// General dictionaries: local general-domain WBMM bins (enabled on 一般詞庫 page).
    var generalPaths: [String]
    var generalBoost: Double
    /// Advanced mode: local professional-dictionary WBMM bins (enabled on 專業詞庫 page).
    var advPaths: [String]
    var advBoost: Double

    init(cinPath: String,
         moedictPath: String? = nil,
         newsPath: String? = nil,
         wikiPath: String? = nil,
         lengths: Set<Int> = [2, 3, 4],
         pattern4: String = WordQuickPattern.defaultPattern,
         pattern3: String = WordQuickPattern.defaultPattern3,
         pattern2: String = "HTHT",
         threshold: Int = 100,
         maxSourceBytes: Int64 = 256_000_000,
         generalPaths: [String] = [],
         generalBoost: Double = 0.5,
         advPaths: [String] = [],
         advBoost: Double = 0.5) {
        self.cinPath = cinPath
        self.moedictPath = moedictPath
        self.newsPath = newsPath
        self.wikiPath = wikiPath
        self.lengths = lengths
        self.pattern4 = pattern4
        self.pattern3 = pattern3
        self.pattern2 = pattern2
        self.threshold = threshold
        self.maxSourceBytes = maxSourceBytes
        self.generalPaths = generalPaths
        self.generalBoost = generalBoost
        self.advPaths = advPaths
        self.advBoost = advBoost
    }
}

struct WordQuickBuildResult: Sendable, Equatable {
    let outputPath: String
    let wordCount: Int
    let codeCount: Int
    let maxPerCode: Int
    let words2: Int
    let words3: Int
    let words4: Int
    let codes3: Int
    let codes4: Int
    let max3: Int
    let max4: Int
    let missing: Int
    let fileBytes: Int64
    let header: String
    let generalTerms: Int
    let advTerms: Int
}

enum WordQuickBuildError: Error, LocalizedError, Equatable {
    case missingInput(String)
    case tooLarge(String)
    case unreadable(String)
    case unsupported(String)
    case invalidPattern(String)
    case invalidCIN(String)
    case invalidJSON(String)
    case noWords
    case exceedsLimits(String)
    case invalidBinary(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingInput(let path):
            return "找不到檔案：\(path)"
        case .tooLarge(let path):
            return "來源檔案過大（上限 256MB）：\(path)"
        case .unreadable(let path):
            return "無法讀取檔案：\(path)"
        case .unsupported(let message):
            return message
        case .invalidPattern(let message):
            return message
        case .invalidCIN(let message):
            return message
        case .invalidJSON(let message):
            return message
        case .noWords:
            return "選定的字表與語料中沒有可轉成詞碼的 2／3／4 字詞"
        case .exceedsLimits(let message):
            return "詞碼表超過可載入上限：\(message)"
        case .invalidBinary(let message):
            return message
        case .writeFailed(let message):
            return "寫入詞碼表失敗：\(message)"
        }
    }
}

enum WordQuickGenerator {
    private struct Entry {
        let word: String
        let score: Double
        let news: Int
        let wiki: Int
    }

    private static let validLengths: Set<Int> = [2, 3, 4]

    private static func scalarLess(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars)
    }

    /// Generate a mixed 2/3/4-code 蝦米詞快拼 TSV locally.
    static func generate(config: WordQuickBuildConfig, outputPath: String) throws -> WordQuickBuildResult {
        let lengths = config.lengths
        guard !lengths.isEmpty, lengths.isSubset(of: validLengths) else {
            throw WordQuickBuildError.invalidPattern("--lengths 只能是 2,3,4 的子集")
        }
        let pat4 = try validatedPattern(config.pattern4, wordLength: 4, allowExtra: true, name: "4字排列")
        let pat3 = try validatedPattern(config.pattern3, wordLength: 3, allowExtra: true, name: "3字排列")
        let pat2 = try validatedPattern(config.pattern2, wordLength: 4, allowExtra: false, name: "2字排列")

        guard config.moedictPath != nil || config.newsPath != nil || config.wikiPath != nil
                || !config.generalPaths.isEmpty || !config.advPaths.isEmpty else {
            throw WordQuickBuildError.missingInput("至少需要開啟一個語料（萌典／維基／新聞）、一般詞庫或專業詞庫 adv")
        }

        let canon = try loadBoshiamy(path: config.cinPath, maxBytes: config.maxSourceBytes)
        guard !canon.isEmpty else {
            throw WordQuickBuildError.invalidCIN("字表中找不到只含 a–z 的單字碼（請確認是嘸蝦米 .cin）")
        }

        var moe = Set<String>()
        if let path = config.moedictPath {
            moe = try loadMoedict(path: path, lengths: lengths, maxBytes: config.maxSourceBytes)
            moe = moe.filter { $0.allSatisfy { canon[$0] != nil } }
        }
        var news: [String: Int] = [:]
        if let path = config.newsPath {
            news = try loadFrequency(path: path, lengths: lengths, canon: canon,
                                     maxBytes: config.maxSourceBytes, exactColumns: false)
        }
        var wiki: [String: Int] = [:]
        if let path = config.wikiPath {
            wiki = try loadFrequency(path: path, lengths: lengths, canon: canon,
                                     maxBytes: config.maxSourceBytes, exactColumns: true)
        }
        var generalWords = Set<String>()
        if !config.generalPaths.isEmpty {
            generalWords = try loadDomainTerms(paths: config.generalPaths, label: "一般詞庫",
                                               lengths: lengths, canon: canon,
                                               maxBytes: config.maxSourceBytes)
        }
        var advWords = Set<String>()
        if !config.advPaths.isEmpty {
            advWords = try loadDomainTerms(paths: config.advPaths, label: "專業詞庫",
                                           lengths: lengths, canon: canon,
                                           maxBytes: config.maxSourceBytes)
        }
        let domainWords = generalWords.union(advWords)
        let domainBoost = max(config.generalBoost, config.advBoost)

        var newsTotals: [Int: Int] = [:]
        var wikiTotals: [Int: Int] = [:]
        for (w, fq) in news { addClamped(&newsTotals[lengthOf(w), default: 0], fq) }
        for (w, fq) in wiki { addClamped(&wikiTotals[lengthOf(w), default: 0], fq) }

        var words = moe
        words.formUnion(news.keys)
        for (w, fq) in wiki where fq >= config.threshold {
            words.insert(w)
        }
        words.formUnion(domainWords)
        guard !words.isEmpty else { throw WordQuickBuildError.noWords }

        var entries: [String: [Entry]] = [:]
        entries.reserveCapacity(words.count)
        var missing = 0
        for word in words.sorted(by: scalarLess) {
            let chars = Array(word)
            guard chars.count >= 2, chars.count <= 4, chars.allSatisfy({ isHan($0) }) else { continue }
            let codes = chars.compactMap { canon[$0] }
            guard codes.count == chars.count else { missing += 1; continue }
            let code: String
            switch chars.count {
            case 2: code = buildCode2(codes, pattern: pat2)
            case 3: code = buildCode(codes, pattern: pat3)
            case 4: code = buildCode(codes, pattern: pat4)
            default: continue
            }
            let n = chars.count
            let nTotal = max(newsTotals[n] ?? 1, 1)
            let wTotal = max(wikiTotals[n] ?? 1, 1)
            let baseScore = Double(news[word] ?? 0) / Double(nTotal)
                + Double(wiki[word] ?? 0) / Double(wTotal)
            let score = baseScore + (domainWords.contains(word) ? domainBoost : 0)
            entries[code, default: []].append(Entry(word: word,
                                                      score: score,
                                                      news: news[word] ?? 0,
                                                      wiki: wiki[word] ?? 0))
        }
        guard !entries.isEmpty else { throw WordQuickBuildError.noWords }

        let sortedCodes = entries.keys.sorted()
        for code in sortedCodes {
            entries[code]?.sort { a, b in
                if a.score != b.score { return a.score > b.score }
                if a.news != b.news { return a.news > b.news }
                if a.wiki != b.wiki { return a.wiki > b.wiki }
                return scalarLess(a.word, b.word)
            }
        }

        var wordsByLen: [Int: Int] = [2: 0, 3: 0, 4: 0]
        var maxPerCode = 0
        // Per-word-length code stats (not code-length stats) so HHHHT/HHHT tables
        // still report meaningful 3字／4字 counts and max collisions.
        var codes3 = 0
        var codes4 = 0
        var max3 = 0
        var max4 = 0
        var outRows = 0
        for code in sortedCodes {
            let vals = entries[code] ?? []
            maxPerCode = max(maxPerCode, vals.count)
            outRows += vals.count
            var has3 = false
            var has4 = false
            for e in vals {
                let n = lengthOf(e.word)
                if wordsByLen[n] != nil { wordsByLen[n, default: 0] += 1 }
                if n == 3 { has3 = true } else if n == 4 { has4 = true }
            }
            if has3 { codes3 += 1; max3 = max(max3, vals.count) }
            if has4 { codes4 += 1; max4 = max(max4, vals.count) }
        }
        let lengthsHeader = lengths.sorted().map(String.init).joined(separator: ",")
        if maxPerCode > 256 {
            throw WordQuickBuildError.exceedsLimits("單碼同碼候選 \(maxPerCode) 個，超過上限 256")
        }
        if outRows + 2 > 1_000_000 {
            throw WordQuickBuildError.exceedsLimits("詞條 \(outRows) 列（加 2 行表頭）超過上限 1,000,000 列")
        }
        var sourceParts: [String] = []
        if config.moedictPath != nil { sourceParts.append("moedict") }
        if config.newsPath != nil { sourceParts.append("news") }
        if config.wikiPath != nil { sourceParts.append("wiki") }
        let sourcesToken = sourceParts.joined(separator: ",")
        let header = "# word-quick pattern=\(pat4) pattern3=\(pat3) pattern2=\(pat2) "
            + "lengths=\(lengthsHeader) wiki_threshold=\(config.threshold) "
            + "sources=\(sourcesToken) source_words=\(words.count) words=\(outRows) "
            + "codes=\(sortedCodes.count) max_per_code=\(maxPerCode) missing=\(missing) "
            + "words2=\(wordsByLen[2] ?? 0) words3=\(wordsByLen[3] ?? 0) "
            + "words4=\(wordsByLen[4] ?? 0) codes3=\(codes3) codes4=\(codes4) "
            + "max3=\(max3) max4=\(max4)"
            + (generalWords.isEmpty ? "" : " general=1 general_terms=\(generalWords.count)")
            + (advWords.isEmpty ? "" : " adv=1 adv_terms=\(advWords.count)") + "\n"

        var output = header
        output.reserveCapacity(max(14_000_000, outRows * 24))
        output.append("# code\tword\tscore\n")
        let posix = Locale(identifier: "en_US_POSIX")
        for code in sortedCodes {
            for e in entries[code] ?? [] {
                output.append(code)
                output.append("\t")
                output.append(e.word)
                output.append("\t")
                output.append(String(format: "%.9f", locale: posix, e.score))
                output.append("\n")
            }
        }

        let fm = FileManager.default
        let outputURL = URL(fileURLWithPath: outputPath)
        let dir = outputURL.deletingLastPathComponent().path
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let tmp = outputPath + ".tmp-\(UUID().uuidString.prefix(8))"
        defer { try? fm.removeItem(atPath: tmp) }
        guard let data = output.data(using: .utf8) else {
            throw WordQuickBuildError.unreadable(outputPath)
        }
        if data.count > 64_000_000 {
            throw WordQuickBuildError.exceedsLimits("表檔案 \(data.count) bytes，超過上限 64MB")
        }
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
            guard fm.createFile(atPath: tmp, contents: data,
                                attributes: [.posixPermissions: 0o600]) else {
                throw WordQuickBuildError.writeFailed(outputPath)
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
            if let destAttrs = try? fm.attributesOfItem(atPath: outputPath),
               (destAttrs[.type] as? FileAttributeType) != .typeRegular {
                throw WordQuickBuildError.exceedsLimits("輸出位置不是一般檔案：\(outputPath)")
            }
            if fm.fileExists(atPath: outputPath) {
                _ = try fm.replaceItemAt(outputURL, withItemAt: URL(fileURLWithPath: tmp))
            } else {
                try fm.moveItem(atPath: tmp, toPath: outputPath)
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: outputPath)
        } catch let e as WordQuickBuildError {
            throw e
        } catch {
            throw WordQuickBuildError.writeFailed(error.localizedDescription)
        }
        let fileBytes = ((try? fm.attributesOfItem(atPath: outputPath)[.size] as? NSNumber)?.int64Value) ?? Int64(data.count)

        return WordQuickBuildResult(outputPath: outputPath,
                                    wordCount: outRows,
                                    codeCount: sortedCodes.count,
                                    maxPerCode: maxPerCode,
                                    words2: wordsByLen[2] ?? 0,
                                    words3: wordsByLen[3] ?? 0,
                                    words4: wordsByLen[4] ?? 0,
                                    codes3: codes3,
                                    codes4: codes4,
                                    max3: max3,
                                    max4: max4,
                                    missing: missing,
                                    fileBytes: fileBytes,
                                    header: header,
                                    generalTerms: generalWords.count,
                                    advTerms: advWords.count)
    }

    // MARK: - Parsing

    private static func validatedPattern(_ raw: String, wordLength: Int, allowExtra: Bool,
                                         name: String) throws -> String {
        let p = raw.uppercased()
        let maxCount = allowExtra ? wordLength + 1 : wordLength
        let validLength = p.count == wordLength || (allowExtra && p.count == maxCount)
        guard validLength, p.allSatisfy({ $0 == "H" || $0 == "T" }) else {
            let example = String(repeating: "H", count: wordLength)
            let example2 = allowExtra ? " 或 \(String(repeating: "H", count: wordLength))T" : ""
            let countText = allowExtra ? "\(wordLength) 或 \(maxCount)" : "\(wordLength)"
            throw WordQuickBuildError.invalidPattern("\(name)需為 \(countText) 個 H／T（例：\(example)\(example2)）")
        }
        return p
    }

    private static func decodeText(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        let big5Raw = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue))
        if let big5 = String(data: data, encoding: String.Encoding(rawValue: big5Raw)) { return big5 }
        return String(decoding: data, as: UTF8.self)
    }

    private struct MoedictEntry: Decodable {
        let title: String?
    }

    private static func readData(_ path: String, maxBytes: Int64) throws -> Data {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { throw WordQuickBuildError.missingInput(path) }
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              (attrs[.type] as? FileAttributeType) == .typeRegular else {
            throw WordQuickBuildError.unreadable(path)
        }
        if let size = (attrs[.size] as? NSNumber)?.int64Value, size > maxBytes {
            throw WordQuickBuildError.tooLarge(path)
        }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
            guard data.count <= maxBytes else { throw WordQuickBuildError.tooLarge(path) }
            return Data(data)
        } catch let e as WordQuickBuildError {
            throw e
        } catch { throw WordQuickBuildError.unreadable(path) }
    }

    private static func readText(_ path: String, maxBytes: Int64) throws -> String {
        decodeText(try readData(path, maxBytes: maxBytes))
    }

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 97 && scalar.value <= 122
    }

    private static func isHan(_ ch: Character) -> Bool {
        guard ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else { return false }
        let cp = scalar.value
        return (0x3400...0x4DBF).contains(cp) || (0x4E00...0x9FFF).contains(cp)
            || (0xF900...0xFAFF).contains(cp) || (0x20000...0x2FA1F).contains(cp)
            || (0x30000...0x323AF).contains(cp)
    }

    private static func lengthOf(_ word: String) -> Int {
        word.unicodeScalars.count
    }

    private static func addClamped(_ target: inout Int, _ value: Int) {
        let (sum, overflow) = target.addingReportingOverflow(value)
        target = overflow ? (value >= 0 ? Int.max : Int.min) : sum
    }

    private static func loadBoshiamy(path: String, maxBytes: Int64) throws -> [Character: String] {
        let text = try readText(path, maxBytes: maxBytes)
        var byChar: [Character: Set<String>] = [:]
        var inChardef = false
        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("%chardef begin") { inChardef = true; return }
            if line.hasPrefix("%chardef end") { inChardef = false; return }
            guard inChardef, !line.isEmpty, !line.hasPrefix("#") else { return }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { return }
            let code = parts[0].lowercased()
            guard !code.isEmpty, code.unicodeScalars.allSatisfy(isASCIILetter) else { return }
            let word = parts[1]
            guard word.count == 1, let ch = word.first, ch.unicodeScalars.count == 1 else { return }
            byChar[ch, default: []].insert(code)
        }
        var canon: [Character: String] = [:]
        for (ch, codes) in byChar {
            if let best = codes.min(by: { a, b in
                if a.count != b.count { return a.count < b.count }
                return a < b
            }) { canon[ch] = best }
        }
        return canon
    }

    private static func loadMoedict(path: String, lengths: Set<Int>, maxBytes: Int64) throws -> Set<String> {
        if path.lowercased().hasSuffix(".xz") {
            throw WordQuickBuildError.unsupported("萌典 .json.xz 需先解壓縮成 .json 再選取（管理程式在裝置端處理，不上傳）")
        }
        let data = try readData(path, maxBytes: maxBytes)
        let list: [MoedictEntry]
        do { list = try JSONDecoder().decode([MoedictEntry].self, from: data) }
        catch { throw WordQuickBuildError.invalidJSON("萌典 JSON 解析失敗（需為含 title 的物件陣列）：\(path)") }
        var out = Set<String>()
        for e in list {
            guard let title = e.title else { continue }
            let scalarCount = title.unicodeScalars.count
            guard lengths.contains(scalarCount) else { continue }
            let chars = Array(title)
            guard chars.allSatisfy(isHan) else { continue }
            out.insert(title)
        }
        return out
    }

    private static func loadFrequency(path: String, lengths: Set<Int>,
                                      canon: [Character: String],
                                      maxBytes: Int64,
                                      exactColumns: Bool) throws -> [String: Int] {
        let text = try readText(path, maxBytes: maxBytes)
        var out: [String: Int] = [:]
        text.enumerateLines { rawLine, _ in
            if rawLine.isEmpty { return }
            let parts = rawLine.split(separator: "\t", omittingEmptySubsequences: false)
            guard exactColumns ? parts.count == 2 : parts.count >= 2 else { return }
            let word = String(parts[0])
            guard lengths.contains(word.unicodeScalars.count) else { return }
            let chars = Array(word)
            guard chars.allSatisfy(isHan), chars.allSatisfy({ canon[$0] != nil }) else { return }
            guard let fq = Int(String(parts[1]).trimmingCharacters(in: .whitespaces)),
                  fq >= 0, fq <= 1_000_000_000 else { return }
            addClamped(&out[word, default: 0], fq)
        }
        return out
    }

    // MARK: - General / professional dictionaries (WBMM)

    /// Extract 2/3/4-char terms from domain-dictionary WBMM bins (prefix+suffix),
    /// used only in opt-in general/adv modes; no network, no bundled derived table output.
    private static func loadDomainTerms(paths: [String], label: String,
                                        lengths: Set<Int>,
                                        canon: [Character: String],
                                        maxBytes: Int64) throws -> Set<String> {
        var out = Set<String>()
        for path in paths {
            let data = try readData(path, maxBytes: maxBytes)
            guard data.count >= 16, data[0] == 0x57, data[1] == 0x42,
                  data[2] == 0x4D, data[3] == 0x4D else {
                throw WordQuickBuildError.invalidBinary("\(label)檔案格式錯誤（非 WBMM）：\(path)")
            }
            func u16(_ off: Int) -> Int {
                Int(data[off]) | Int(data[off + 1]) << 8
            }
            func u32(_ off: Int) -> Int {
                Int(data[off]) | Int(data[off + 1]) << 8 | Int(data[off + 2]) << 16 | Int(data[off + 3]) << 24
            }
            func str(_ off: Int, _ len: Int) -> String? {
                guard off >= 16, len >= 0, off + len <= data.count else { return nil }
                return String(decoding: data[off..<(off + len)], as: UTF8.self)
            }
            let keyCount = u32(4), keyOff = u32(8), valOff = u32(12)
            guard keyCount >= 0, keyCount <= 2_000_000, keyOff >= 16, valOff >= keyOff,
                  keyOff + keyCount * 12 <= valOff, valOff <= data.count else {
                throw WordQuickBuildError.invalidBinary("\(label)索引損毀：\(path)")
            }
            let valCount = (data.count - valOff) / 6
            var vals: [String] = []
            vals.reserveCapacity(valCount)
            for i in 0..<valCount {
                let base = valOff + i * 6
                let off = u32(base), len = u16(base + 4)
                vals.append(str(off, len) ?? "")
            }
            for i in 0..<keyCount {
                let base = keyOff + i * 12
                let keyOffStr = u32(base), keyLen = u16(base + 4)
                let valStart = u32(base + 6), count = u16(base + 10)
                guard let key = str(keyOffStr, keyLen), !key.isEmpty,
                      valStart >= 0, valStart + count <= vals.count else { continue }
                for j in valStart..<(valStart + count) {
                    let suffix = vals[j]
                    guard !suffix.isEmpty else { continue }
                    let term = key + suffix
                    let chars = Array(term)
                    guard lengths.contains(chars.count), chars.allSatisfy(isHan),
                          chars.allSatisfy({ canon[$0] != nil }) else { continue }
                    out.insert(term)
                }
            }
        }
        return out
    }

    // MARK: - Codes

    private static func buildCode(_ codes: [String], pattern: String) -> String {
        let p = Array(pattern)
        guard p.count == codes.count || p.count == codes.count + 1 else { return "" }
        var out = ""
        out.reserveCapacity(p.count)
        for i in 0..<codes.count {
            let code = codes[i]
            out.append((p[i] == "H" ? code.first : code.last) ?? "?")
        }
        // Extra 補碼 position applies to the last character (e.g. HHHT / HHHHT).
        if p.count == codes.count + 1, let lastCode = codes.last {
            let last = codes.count - 1
            out.append((p[last + 1] == "H" ? lastCode.first : lastCode.last) ?? "?")
        }
        return out
    }

    /// 2-char word: each char contributes 2 letters (head/tail per pair in pattern2).
    private static func buildCode2(_ codes: [String], pattern: String) -> String {
        let p = Array(pattern)
        var out = ""
        out.reserveCapacity(4)
        for i in 0..<2 {
            let code = codes[i]
            let head = code.first ?? "?"
            let tail = code.last ?? "?"
            out.append(p[i * 2] == "H" ? head : tail)
            out.append(p[i * 2 + 1] == "H" ? head : tail)
        }
        return out
    }
}
