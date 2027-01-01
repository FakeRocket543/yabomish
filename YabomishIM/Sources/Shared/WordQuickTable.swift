import Foundation

/// User-selectable 4-code H/T pattern for word abbreviations.
/// Position i belongs to character i: H = first code letter, T = last code letter.
enum WordQuickPattern {
    static let defaultPattern = "HHHH"

    static func isValid(_ raw: String) -> Bool {
        let s = raw.uppercased()
        return s.count == 4 && s.allSatisfy { $0 == "H" || $0 == "T" }
    }

    static func normalized(_ raw: String) -> String {
        let s = raw.uppercased()
        return isValid(s) ? s : defaultPattern
    }
}

/// Experimental word-abbreviation lookup table (4-code word shorthand).
///
/// Entries are generated on-device from the user's own Boshiamy table and open
/// word-frequency corpora; no Boshiamy-derived table is bundled in the app.
final class WordQuickTable {
    let codeLength: Int
    private let wordsByCode: [String: [String]]
    private let codePrefixes: Set<String>
    private let wordCountValue: Int

    var isEmpty: Bool { wordsByCode.isEmpty }
    var codeCount: Int { wordsByCode.count }
    var wordCount: Int { wordCountValue }

    init(entries: [String: [String]], codeLength: Int = 4) {
        let len = max(1, min(8, codeLength))
        self.codeLength = len
        var map: [String: [String]] = [:]
        var total = 0
        for (rawCode, words) in entries {
            let code = rawCode.lowercased()
            guard code.count == len,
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
            for n in 1..<len { prefixes.insert(String(code.prefix(n))) }
        }
        self.wordsByCode = map
        self.codePrefixes = prefixes
        self.wordCountValue = total
    }

    /// Load TSV: `<code>\t<word>[\t...]`; lines starting with `#` are comments.
    /// Rows are expected in priority order (highest merged frequency first).
    convenience init?(contentsOf path: String, codeLength: Int = 4,
                      maxBytes: Int64 = 64_000_000, maxLines: Int = 500_000) {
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
            guard code.count == codeLength, !word.isEmpty else { return }
            entries[code, default: []].append(word)
        }
        self.init(entries: entries, codeLength: codeLength)
    }

    func lookup(_ code: String) -> [String] {
        wordsByCode[code.lowercased()] ?? []
    }

    /// Whether `raw` is a strict prefix of any stored 4-code word code.
    /// Used to defer CIN auto-commit while the user is typing a word code.
    func hasPrefix(_ raw: String) -> Bool {
        codePrefixes.contains(raw.lowercased())
    }
}
