import Foundation

/// Local-only personal word-quick boost table (issue #83 MVP).
///
/// TSV format: `<code>\t<word>\t<personalScore>`.
/// - codes are ASCII letters, length 3–5, matched case-insensitively;
/// - words are non-empty and trimmed;
/// - scores must be finite and >= 0 (negative/NaN/infinity rows are ignored).
///
/// Scores are normalized per code by dividing by the code's maximum score, so a
/// personal table can store raw occurrence counts or any non-negative weights.
/// Rows are capped (bytes/lines/entries/per-code) to keep a malformed local file
/// from exhausting memory. The table never adds or removes candidates; it only
/// reranks words already present in the base `WordQuickTable`.
final class WordQuickPersonalTable {
    static let defaultLambda: Double = 1.0
    static let maxBytes: Int64 = 8_000_000
    static let maxLines = 100_000
    static let maxEntries = 50_000
    static let maxPerCode = 256
    static let maxWordLength = 256

    private let boostsByCode: [String: [String: Double]]

    var isEmpty: Bool { boostsByCode.isEmpty }
    var codeCount: Int { boostsByCode.count }
    var entryCount: Int { boostsByCode.values.reduce(0) { $0 + $1.count } }

    private init(boostsByCode: [String: [String: Double]]) {
        self.boostsByCode = boostsByCode
    }

    /// Build from raw per-code scores. Invalid codes/words/scores are dropped and
    /// scores are normalized per code; returns nil when nothing usable remains.
    convenience init?(entries: [String: [String: Double]]) {
        let normalized = Self.normalize(entries)
        guard !normalized.isEmpty else { return nil }
        self.init(boostsByCode: normalized)
    }

    /// Safe TSV loader. Missing files, oversized files, and files with no valid
    /// entries return nil; malformed rows inside a valid file are skipped.
    convenience init?(contentsOf path: String,
                      maxBytes: Int64 = WordQuickPersonalTable.maxBytes,
                      maxLines: Int = WordQuickPersonalTable.maxLines,
                      maxEntries: Int = WordQuickPersonalTable.maxEntries) {
        let fm = FileManager.default
        guard maxBytes > 0, maxLines > 0, maxEntries > 0,
              let attrs = try? fm.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size <= maxBytes,
              let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }

        var raw: [String: [String: Double]] = [:]
        var totalEntries = 0
        var lines = 0
        content.enumerateLines { line, stop in
            lines += 1
            if lines > maxLines { stop = true; return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { return }
            let parts = trimmed.split(separator: "\t", maxSplits: 3,
                                      omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3 else { return }
            let code = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            guard (3...5).contains(code.unicodeScalars.count),
                  code.unicodeScalars.allSatisfy({ $0.value >= 97 && $0.value <= 122 }) else { return }
            let word = parts[1].trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, word.unicodeScalars.count <= Self.maxWordLength else { return }
            guard let score = Double(parts[2].trimmingCharacters(in: .whitespaces)),
                  score.isFinite, score >= 0 else { return }

            var codeMap = raw[code] ?? [:]
            if codeMap[word] == nil {
                guard totalEntries < maxEntries, codeMap.count < Self.maxPerCode else { return }
                totalEntries += 1
            }
            codeMap[word] = max(codeMap[word] ?? 0, score)
            raw[code] = codeMap
        }
        let normalized = Self.normalize(raw)
        guard !normalized.isEmpty else { return nil }
        self.init(boostsByCode: normalized)
    }

    /// Per-code normalized boost for a word (0 when absent).
    func boost(forCode code: String, word: String) -> Double {
        boostsByCode[code.lowercased()]?[word] ?? 0
    }

    /// Rerank existing candidates only, preserving the base order on ties.
    /// score = normalized base rank (1.0 for first, down to 1/n for last)
    ///       + lambda * normalized personal boost (0…1).
    func rerank(candidates: [String],
                forCode code: String,
                lambda: Double = WordQuickPersonalTable.defaultLambda) -> [String] {
        guard candidates.count > 1, lambda.isFinite, lambda > 0,
              let boosts = boostsByCode[code.lowercased()], !boosts.isEmpty else { return candidates }
        guard candidates.contains(where: { (boosts[$0] ?? 0) > 0 }) else { return candidates }
        let n = Double(candidates.count)
        let ranked = candidates.enumerated().map { idx, word -> (word: String, score: Double, idx: Int) in
            let base = Double(candidates.count - idx) / n
            let boost = boosts[word] ?? 0
            return (word, base + lambda * boost, idx)
        }
        return ranked.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.idx < b.idx
        }.map(\.word)
    }

    private static func normalize(_ raw: [String: [String: Double]]) -> [String: [String: Double]] {
        var result: [String: [String: Double]] = [:]
        for (rawCode, wordScores) in raw {
            let code = rawCode.lowercased()
            guard (3...5).contains(code.unicodeScalars.count),
                  code.unicodeScalars.allSatisfy({ $0.value >= 97 && $0.value <= 122 }) else { continue }
            var clean: [String: Double] = [:]
            for (rawWord, score) in wordScores {
                let word = rawWord.trimmingCharacters(in: .whitespaces)
                guard !word.isEmpty, word.unicodeScalars.count <= Self.maxWordLength,
                      score.isFinite, score >= 0 else { continue }
                if clean[word] == nil && clean.count >= Self.maxPerCode { continue }
                clean[word] = max(clean[word] ?? 0, score)
            }
            guard let maxScore = clean.values.max(), maxScore > 0 else { continue }
            var normalized: [String: Double] = [:]
            for (word, score) in clean where score > 0 {
                let boost = score / maxScore
                if boost.isFinite, boost > 0 { normalized[word] = min(1.0, boost) }
            }
            if !normalized.isEmpty { result[code] = normalized }
        }
        return result
    }
}
