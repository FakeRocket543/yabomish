import Foundation

/// User-selectable H/T pattern for word abbreviations.
/// Position i belongs to character i: H = first code letter, T = last code letter.
/// A pattern may append one extra position (補碼) for the last character, e.g.
/// 3-char `HHHT` (4 codes) and 4-char `HHHHT` (5 codes).
enum WordQuickPattern {
    static let defaultPattern = "HHHH"
    static let defaultPattern3 = "HHH"

    /// Exact-length validation (legacy helpers; header pattern2 uses length 4).
    static func isValid(_ raw: String, length: Int = 4) -> Bool {
        let s = raw.uppercased()
        return s.count == length && s.allSatisfy { $0 == "H" || $0 == "T" }
    }

    /// Word pattern validation: `wordLength` codes (per-char) or `wordLength + 1`
    /// codes (extra 補碼 position applied to the last character).
    static func isValidForWord(_ raw: String, wordLength: Int) -> Bool {
        let s = raw.uppercased()
        return (s.count == wordLength || s.count == wordLength + 1)
            && s.allSatisfy { $0 == "H" || $0 == "T" }
    }

    static func normalized(_ raw: String, length: Int = 4) -> String {
        let s = raw.uppercased()
        if isValid(s, length: length) { return s }
        return length == 3 ? defaultPattern3 : defaultPattern
    }

    static func normalizedForWord(_ raw: String, wordLength: Int) -> String {
        let s = raw.uppercased()
        if isValidForWord(s, wordLength: wordLength) { return s }
        return wordLength == 3 ? defaultPattern3 : defaultPattern
    }
}

/// Experimental word-abbreviation lookup table (3–5-code word shorthand).
///
/// Entries are generated on-device from the user's own Boshiamy table and open
/// word-frequency corpora; no Boshiamy-derived table is bundled in the app.
final class WordQuickTable {
    /// Maximum code length present in this table (4 for legacy 3/4-code tables;
    /// 5 when a 補碼 table contains HHHHT codes).
    let codeLength: Int
    /// Exact code lengths present in this table (legacy single-length [4], mixed [3, 4], or [3, 4, 5]).
    let codeLengths: Set<Int>
    private let wordsByCode: [String: [String]]
    private let codePrefixes: Set<String>
    private let wordCountValue: Int

    var isEmpty: Bool { wordsByCode.isEmpty }
    var codeCount: Int { wordsByCode.count }
    var wordCount: Int { wordCountValue }
    var maxCodeLength: Int { codeLength }
    func acceptsCodeLength(_ length: Int) -> Bool { codeLengths.contains(length) }

    convenience init(entries: [String: [String]], codeLength: Int = 4) {
        self.init(entries: entries, allowedCodeLengths: [codeLength])
    }

    init(entries: [String: [String]], allowedCodeLengths: Set<Int>) {
        let allowed = allowedCodeLengths.isEmpty
            ? [4]
            : Set(allowedCodeLengths.map { max(1, min(8, $0)) })
        var map: [String: [String]] = [:]
        var total = 0
        for (rawCode, words) in entries {
            let code = rawCode.lowercased()
            guard allowed.contains(code.count),
                  code.unicodeScalars.allSatisfy({ $0.value >= 97 && $0.value <= 122 }) else { continue }
            var seen = Set<String>()
            var kept: [String] = []
            for w in words where !w.isEmpty && seen.insert(w).inserted {
                kept.append(w)
                if kept.count >= 256 { break }
            }
            if !kept.isEmpty {
                map[code] = kept
                total += kept.count
            }
        }
        var prefixes = Set<String>()
        for code in map.keys {
            for n in 1..<code.count { prefixes.insert(String(code.prefix(n))) }
        }
        // Empty tables report no usable code length (0) instead of inheriting
        // the loader's default [3,4,5] max; callers reject empty tables.
        let present = Set(map.keys.map(\.count))
        self.codeLength = present.max() ?? 0
        self.codeLengths = present
        self.wordsByCode = map
        self.codePrefixes = prefixes
        self.wordCountValue = total
    }

    /// Load TSV: `<code>\t<word>[\t...]`; lines starting with `#` are comments.
    /// Rows are expected in priority order (highest merged frequency first).
    convenience init?(contentsOf path: String, allowedLengths: Set<Int> = [3, 4, 5],
                      maxBytes: Int64 = 64_000_000, maxLines: Int = 1_000_000) {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size <= maxBytes,
              let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var entries: [String: [String]] = [:]
        var lines = 0
        content.enumerateLines { line, stop in
            lines += 1
            if lines > maxLines { stop = true; return }
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { return }
            let parts = t.split(separator: "\t", maxSplits: 2).map(String.init)
            guard parts.count >= 2 else { return }
            let code = parts[0].lowercased()
            let word = parts[1].trimmingCharacters(in: .whitespaces)
            guard allowedLengths.contains(code.count), !word.isEmpty else { return }
            entries[code, default: []].append(word)
        }
        self.init(entries: entries, allowedCodeLengths: allowedLengths)
    }

    /// Legacy single-length loader overload (`codeLength: 4` etc.).
    convenience init?(contentsOf path: String, codeLength: Int,
                      maxBytes: Int64 = 64_000_000, maxLines: Int = 1_000_000) {
        self.init(contentsOf: path, allowedLengths: [codeLength],
                  maxBytes: maxBytes, maxLines: maxLines)
    }

    func lookup(_ code: String) -> [String] {
        wordsByCode[code.lowercased()] ?? []
    }

    /// Whether `raw` is a strict prefix of any stored word code (3–5 codes).
    /// Used to defer CIN auto-commit while the user is typing a word code.
    func hasPrefix(_ raw: String) -> Bool {
        codePrefixes.contains(raw.lowercased())
    }
}
