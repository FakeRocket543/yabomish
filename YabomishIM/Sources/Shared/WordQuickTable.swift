import Foundation

/// User-selectable 4-code H/T pattern for word abbreviations.
/// Position i belongs to character i: H = first code letter, T = last code letter.
enum WordQuickPattern {
    static let defaultPattern = "HHHH"
    static let defaultPattern3 = "HHH"

    static func isValid(_ raw: String, length: Int = 4) -> Bool {
        let s = raw.uppercased()
        return s.count == length && s.allSatisfy { $0 == "H" || $0 == "T" }
    }

    static func normalized(_ raw: String, length: Int = 4) -> String {
        let s = raw.uppercased()
        if isValid(s, length: length) { return s }
        return length == 3 ? defaultPattern3 : defaultPattern
    }
}

/// Experimental word-abbreviation lookup table (4-code word shorthand).
///
/// Entries are generated on-device from the user's own Boshiamy table and open
/// word-frequency corpora; no Boshiamy-derived table is bundled in the app.
final class WordQuickTable {
    /// Maximum allowed code length (4 for 4-code-only and mixed 3/4-code tables).
    let codeLength: Int
    /// Exact code lengths accepted by this table (legacy single-length [4], or mixed [3, 4]).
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
        let len = allowed.max() ?? 4
        self.codeLength = len
        self.codeLengths = allowed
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
        self.wordsByCode = map
        self.codePrefixes = prefixes
        self.wordCountValue = total
    }

    /// Load TSV: `<code>\t<word>[\t...]`; lines starting with `#` are comments.
    /// Rows are expected in priority order (highest merged frequency first).
    convenience init?(contentsOf path: String, allowedLengths: Set<Int> = [3, 4],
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

    /// Whether `raw` is a strict prefix of any stored 4-code word code.
    /// Used to defer CIN auto-commit while the user is typing a word code.
    func hasPrefix(_ raw: String) -> Bool {
        codePrefixes.contains(raw.lowercased())
    }
}
