import Foundation

/// Unified candidate pipeline (#84).
///
/// Explicit tiers replace the old implicit ordering spread across
/// `FreqTracker`, `CandidateRanker`, `UserSnippets`, and `InputEngine`:
///
/// - Tier 1: user shortcut / user snippet / user-authored commands text
/// - Tier 2: built-in / plugin snippet
/// - Tier 3: single pin layer (key = kind + text) across CIN and word-quick
/// - Tier 4: exact CIN candidates (learned/context/freq/domain order preserved)
/// - Tier 5: exact word-quick candidates (corpus/personal order preserved)
/// - Tier 6: fuzzy CIN fallback, only when there is no exact CIN and no word-quick
///
/// Pins never move candidates above Tier 1/2. Suggestions remain a separate
/// layer outside this resolver.
enum CandidateTier: Int, Comparable {
    case userShortcut = 1
    case builtinSnippet = 2
    case pinned = 3
    case cinExact = 4
    case wordQuick = 5
    case fuzzyCIN = 6

    static func < (lhs: CandidateTier, rhs: CandidateTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum CandidateKind: String {
    case snippet
    case char
    case word
}

/// Source provenance for snippet candidates. User-authored sources are Tier 1;
/// built-in/plugin snippets are Tier 2.
enum CandidateSnippetSource: String {
    case builtin
    case plugin
    case command
    case userSnippet
    case userShortcut

    var tier: CandidateTier {
        switch self {
        case .builtin, .plugin:
            return .builtinSnippet
        case .command, .userSnippet, .userShortcut:
            return .userShortcut
        }
    }
}

/// Typed candidate keys used by the unified pin layer. Legacy `freq.db`
/// `pinnedChars` entries are bare text; they normalize to `.char` keys.
enum CandidateKey {
    static func make(kind: CandidateKind, text: String) -> String {
        "\(kind.rawValue):\(text)"
    }

    static func char(_ text: String) -> String { make(kind: .char, text: text) }
    static func word(_ text: String) -> String { make(kind: .word, text: text) }
    static func snippet(_ code: String) -> String { make(kind: .snippet, text: code) }

    /// A bare legacy string is a CIN char pin; an already typed key is preserved.
    static func normalizePin(_ raw: String) -> String {
        if let colon = raw.firstIndex(of: ":"),
           CandidateKind(rawValue: String(raw[..<colon])) != nil {
            return raw
        }
        return char(raw)
    }

    static func parse(_ key: String) -> (kind: CandidateKind, text: String)? {
        let normalized = normalizePin(key)
        guard let colon = normalized.firstIndex(of: ":") else { return nil }
        guard let kind = CandidateKind(rawValue: String(normalized[..<colon])) else { return nil }
        return (kind, String(normalized[normalized.index(after: colon)...]))
    }

    static func text(_ key: String) -> String {
        parse(key)?.text ?? key
    }
}

/// One resolved candidate. `key` includes both kind and text so pins can target
/// a CIN character or a word-quick word independently. `payload` is what gets
/// committed (snippet expansion or char/word text); `display` is panel text.
struct CandidateItem: Equatable {
    let key: String
    let kind: CandidateKind
    let text: String
    let display: String
    let payload: String
    let tier: CandidateTier
    let sourceScore: Double
    let learnedScore: Double
    let sourceOrder: Int

    init(key: String,
         kind: CandidateKind,
         text: String,
         display: String? = nil,
         payload: String? = nil,
         tier: CandidateTier,
         sourceScore: Double = 0,
         learnedScore: Double = 0,
         sourceOrder: Int = 0) {
        self.key = key
        self.kind = kind
        self.text = text
        self.display = display ?? text
        self.payload = payload ?? text
        self.tier = tier
        self.sourceScore = sourceScore
        self.learnedScore = learnedScore
        self.sourceOrder = sourceOrder
    }

    func withTier(_ tier: CandidateTier) -> CandidateItem {
        CandidateItem(key: key, kind: kind, text: text, display: display, payload: payload,
                      tier: tier, sourceScore: sourceScore, learnedScore: learnedScore,
                      sourceOrder: sourceOrder)
    }

    /// Ordered CIN candidates from a ranker or raw lookup. Provider order encodes
    /// learned/context/freq/domain ranking already; `sourceScore` mirrors it.
    static func cinItems(_ texts: [String],
                         tier: CandidateTier = .cinExact) -> [CandidateItem] {
        let count = max(texts.count, 1)
        return texts.enumerated().map { index, text in
            CandidateItem(key: CandidateKey.char(text), kind: .char, text: text,
                          tier: tier,
                          sourceScore: Double(texts.count - index) / Double(count),
                          sourceOrder: index)
        }
    }

    /// Ordered word-quick candidates after base/personal reranking.
    static func wordItems(_ texts: [String]) -> [CandidateItem] {
        let count = max(texts.count, 1)
        return texts.enumerated().map { index, text in
            CandidateItem(key: CandidateKey.word(text), kind: .word, text: text,
                          tier: .wordQuick,
                          sourceScore: Double(texts.count - index) / Double(count),
                          sourceOrder: index)
        }
    }

    /// Exact snippet/shortcut candidate. Display is the panel label; payload is
    /// the expanded text committed by Space/VRSF/numeric/mouse selection.
    static func snippetItem(code: String,
                            expansion: String,
                            display: String,
                            source: CandidateSnippetSource,
                            sourceOrder: Int = 0) -> CandidateItem {
        CandidateItem(key: CandidateKey.snippet(code), kind: .snippet, text: code,
                      display: display, payload: expansion, tier: source.tier,
                      sourceScore: 1, sourceOrder: sourceOrder)
    }
}

/// Provider inputs for the resolver. Each provider array is already in its
/// provider-owned order; the resolver only applies explicit tiers and pins.
struct CandidateProviders {
    var snippets: [CandidateItem] = []
    var pinnedKeys: [String] = []
    var cinExact: [CandidateItem] = []
    var wordQuick: [CandidateItem] = []
    var cinFuzzy: [CandidateItem] = []
}

/// Single explicit-tier resolver. Stable within tiers (input order); fuzzy is
/// ignored whenever an exact CIN or word-quick provider is non-empty.
enum CandidateResolver {
    static func resolve(code: String, providers: CandidateProviders) -> [CandidateItem] {
        _ = code

        // Snippets: Tier 1 then Tier 2, stable by sourceOrder/input order.
        // Multiple snippet items can be present in resolver-level fixtures; the
        // engine itself supplies the merged winning snippet for each code.
        let snippets = providers.snippets
            .filter { $0.kind == .snippet && $0.tier <= .builtinSnippet }
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.tier != rhs.element.tier { return lhs.element.tier < rhs.element.tier }
                if lhs.element.sourceOrder != rhs.element.sourceOrder {
                    return lhs.element.sourceOrder < rhs.element.sourceOrder
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        // Exact providers carry their own tier order (CIN then word). Fuzzy is a
        // true fallback only when both exact providers are empty.
        let allowFuzzy = providers.cinExact.isEmpty && providers.wordQuick.isEmpty
        let fuzzy = allowFuzzy ? providers.cinFuzzy : []
        let lower = providers.cinExact + providers.wordQuick + fuzzy

        // Single pin layer across providers: explicit pins apply only to lower
        // provider candidates, in pin-list order, and never to Tier 1/2 snippets.
        var seenPins = Set<String>()
        let normalizedPins = providers.pinnedKeys
            .map(CandidateKey.normalizePin)
            .filter { seenPins.insert($0).inserted }

        var firstIndexByKey: [String: Int] = [:]
        for (index, item) in lower.enumerated() where firstIndexByKey[item.key] == nil {
            firstIndexByKey[item.key] = index
        }

        var pinnedIndices: [Int] = []
        var pinnedSet = Set<Int>()
        for pin in normalizedPins {
            guard let index = firstIndexByKey[pin], !pinnedSet.contains(index) else { continue }
            pinnedIndices.append(index)
            pinnedSet.insert(index)
        }

        // Lower tiers de-duplicate by display text (e.g. same char from CIN and
        // word provider). Pinned items are emitted first so a pinned word wins a
        // duplicate, while unpinned CIN naturally precedes word-quick.
        var seenLowerText = Set<String>()
        var resolvedLower: [CandidateItem] = []
        resolvedLower.reserveCapacity(lower.count)

        for index in pinnedIndices {
            let item = lower[index]
            guard seenLowerText.insert(item.text).inserted else { continue }
            resolvedLower.append(item.withTier(.pinned))
        }
        for (index, item) in lower.enumerated() where !pinnedSet.contains(index) {
            guard seenLowerText.insert(item.text).inserted else { continue }
            resolvedLower.append(item)
        }

        return snippets + resolvedLower
    }
}

/// Snapshot of snippet sources consumed by `InputEngine` (injected in tests).
protocol CandidateSnippetProviding {
    func expansion(for code: String) -> String?
    func display(for code: String) -> String?
    func source(for code: String) -> CandidateSnippetSource?
    func hasPrefix(_ code: String) -> Bool
}
