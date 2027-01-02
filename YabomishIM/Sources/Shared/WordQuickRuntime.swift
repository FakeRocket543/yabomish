import Foundation

/// Word-quick mode state and lookup helpers extracted from `InputEngine`.
/// Callers hold `InputEngine`'s recursive lock; this type has no lock of its own.
final class WordQuickRuntime {
    private(set) var table: WordQuickTable?
    private(set) var personal: WordQuickPersonalTable?
    private(set) var enabled = false
    private var signature: String?
    private var personalSignature: String?

    var isActive: Bool { enabled && table != nil }
    var codeLength: Int { table?.codeLength ?? 0 }

    static func fileSignature(_ path: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else { return nil }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(size)|\(mtime)"
    }

    /// Enable/disable mode; `nil` table keeps the existing table.
    func setMode(enabled: Bool, table newTable: WordQuickTable? = nil) {
        if let newTable {
            table = newTable
            signature = nil
        }
        self.enabled = enabled && table != nil
    }

    /// Returns true if the mode was active (and was disabled); mirrors reload(false).
    func disableIfActiveClearingSignature() -> Bool {
        guard enabled else { return false }
        enabled = false
        signature = nil
        return true
    }

    /// Attach/detach the local personal rerank table. Missing/invalid personal
    /// data is represented by `nil` and never disables word-quick mode.
    func setPersonal(_ personalTable: WordQuickPersonalTable?) {
        personal = personalTable
        personalSignature = nil
    }

    func cachedPersonal(for sig: String) -> WordQuickPersonalTable? {
        personalSignature == sig ? personal : nil
    }

    func installPersonal(_ personalTable: WordQuickPersonalTable?, signature sig: String?) {
        personal = personalTable
        personalSignature = personalTable == nil ? nil : sig
    }

    /// Clear table/signature and disable; returns whether the mode was active.
    func clearTable() -> Bool {
        table = nil
        personal = nil
        personalSignature = nil
        signature = nil
        let was = enabled
        enabled = false
        return was
    }

    func cachedTable(for sig: String) -> WordQuickTable? {
        signature == sig ? table : nil
    }

    /// Activate a cached table when currently disabled; returns true if activation
    /// happened (caller must reset composing, matching setWordQuickMode behavior).
    func activateCached(table cached: WordQuickTable, signature sig: String) -> Bool {
        guard !enabled else { return false }
        table = cached
        signature = sig
        enabled = true
        return true
    }

    func installLoaded(table loaded: WordQuickTable, signature sig: String) {
        table = loaded
        signature = sig
        enabled = true
    }

    func hasPrefix(_ code: String, isEnglishMode: Bool) -> Bool {
        guard enabled, !isEnglishMode, let table else { return false }
        return table.hasPrefix(code)
    }

    /// Strict prefix OR a complete accepted code (VRSF must defer to completing a code).
    func extendsOrCompletes(_ code: String, isEnglishMode: Bool) -> Bool {
        guard enabled, !isEnglishMode, let table else { return false }
        return table.hasPrefix(code) || (table.acceptsCodeLength(code.count) && !table.lookup(code).isEmpty)
    }

    /// Exact word-quick candidates for an accepted code length (3–5 codes).
    /// A valid local personal table reranks only the existing base candidates.
    func candidates(for code: String, isEnglishMode: Bool) -> [String] {
        guard enabled, !isEnglishMode, let table,
              table.acceptsCodeLength(code.count), !code.contains("*") else { return [] }
        let words = table.lookup(code)
        guard let personal else { return words }
        return personal.rerank(candidates: words, forCode: code)
    }
}
