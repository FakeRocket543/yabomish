import Foundation

/// Non-blocking shortcut ↔ word-quick same-code conflict reporting (#84).
/// Shortcut (Tier 1) remains valid and wins at runtime; callers only display notes.
enum ShortcutWordQuickConflicts {
    /// Read only the code column of `word_quick.tsv` (bounded; no derived table bundled).
    static func wordQuickCodes(at path: String) -> Set<String> {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize, size > 0, size <= 64_000_000,
              let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else { return [] }
        var codes = Set<String>()
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t.hasPrefix("#") { continue }
            guard let code = t.split(separator: "\t", maxSplits: 1).first else { continue }
            let normalized = code.lowercased()
            if (3...5).contains(normalized.count) { codes.insert(normalized) }
        }
        return codes
    }

    static func conflicts(shortcutCodes: [String], wordQuickPath: String) -> [String] {
        let wq = wordQuickCodes(at: wordQuickPath)
        guard !wq.isEmpty else { return [] }
        let unique = Set(shortcutCodes.map { $0.lowercased() })
        let hits = unique.intersection(wq)
        guard !hits.isEmpty else { return [] }
        return shortcutCodes.filter { hits.contains($0.lowercased()) }.sorted()
    }
}
