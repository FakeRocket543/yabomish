import Foundation
import NaturalLanguage

/// Shared, platform-independent rules for clipboard translation (`...,,TR`).
/// The macOS 26 Translation.framework call lives in
/// `ClipboardActionCoordinators.swift`; keeping normalization and
/// validation here makes them testable by the headless test runner.
enum TranslationSupport {
    static let defaultTarget = "zh-Hant"
    static let maxTextLength = 1500
    static let timeoutSeconds: Double = 30
    static let chunkCharacterLimit = 400
    static let customCommandAliasLength = 1...16
    static let maxCustomCommandCount = 64

    struct TargetChoice: Equatable, Sendable {
        let code: String
        let label: String
    }

    /// Curated picker list. Keep codes in sync with `Translation.framework`
    /// language identifiers and with `docs/settings-schema.json` allowed values.
    static let targets: [TargetChoice] = [
        .init(code: "zh-Hant", label: "繁體中文"),
        .init(code: "zh-Hans", label: "簡體中文"),
        .init(code: "en", label: "English"),
        .init(code: "ja", label: "日本語"),
        .init(code: "ko", label: "한국어"),
        .init(code: "fr", label: "Français"),
        .init(code: "de", label: "Deutsch"),
        .init(code: "es", label: "Español"),
        .init(code: "pt-BR", label: "Português (Brasil)"),
        .init(code: "vi", label: "Tiếng Việt"),
        .init(code: "th", label: "ไทย"),
        .init(code: "id", label: "Bahasa Indonesia"),
    ]

    static let targetCodes: Set<String> = Set(targets.map(\.code))

    static func displayName(for code: String) -> String {
        targets.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }?.label ?? code
    }

    /// Normalize a BCP-47-ish tag. Reject bare `zh` (Traditional/Simplified
    /// ambiguity) and malformed subtags; accept common aliases and canonicalize
    /// casing (`EN-gb` → `en-GB`, `sr-latn` → `sr-Latn`).
    static func normalizeLanguageTag(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        let aliases: [String: String] = [
            "zh": "", // ambiguous; require script/region
            "zh-tw": "zh-Hant", "zh_tw": "zh-Hant", "zh-hant-tw": "zh-Hant",
            "zh-hk": "zh-Hant", "zh_hk": "zh-Hant", "zh-hant-hk": "zh-Hant",
            "zh-mo": "zh-Hant", "zh_mo": "zh-Hant", "zh-hant-mo": "zh-Hant",
            "zh-hant": "zh-Hant",
            "zh-cn": "zh-Hans", "zh_cn": "zh-Hans", "zh-hans-cn": "zh-Hans",
            "zh-sg": "zh-Hans", "zh_sg": "zh-Hans", "zh-hans-sg": "zh-Hans",
            "zh-hans": "zh-Hans",
        ]
        if let mapped = aliases[lower] { return mapped.isEmpty ? nil : mapped }
        let parts = t.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard (1...8).contains(parts.count), t.count <= 35 else { return nil }
        guard let first = parts.first, (2...8).contains(first.count),
              first.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        for part in parts.dropFirst() {
            guard (2...8).contains(part.count),
                  part.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        }
        return canonicalLanguageTag(t)
    }

    /// BCP-47-ish casing: primary lowercase, 4-letter script Titlecase, 2-letter
    /// region uppercase, everything else lowercase.
    static func canonicalLanguageTag(_ tag: String) -> String {
        let parts = tag.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first else { return tag }
        var out = [first.lowercased()]
        for part in parts.dropFirst() {
            if part.count == 4 && part.allSatisfy({ $0.isASCII && $0.isLetter }) {
                out.append(part.prefix(1).uppercased() + part.dropFirst().lowercased())
            } else if part.count == 2 && part.allSatisfy({ $0.isASCII && $0.isLetter }) {
                out.append(part.uppercased())
            } else {
                out.append(part.lowercased())
            }
        }
        return out.joined(separator: "-")
    }

    /// Resolve a stored target preference. Unknown/invalid values fall back to
    /// the Traditional Chinese default instead of leaving a broken state.
    static func normalizedTarget(_ raw: String?) -> String {
        guard let raw, let tag = normalizeLanguageTag(raw) else { return defaultTarget }
        return targets.first { $0.code.caseInsensitiveCompare(tag) == .orderedSame }?.code ?? defaultTarget
    }

    /// Normalize a target that has already been resolved by a command. Keeps
    /// syntactically valid custom BCP-47 tags (for example `ru` or `en-GB`)
    /// instead of collapsing them to the curated default.
    static func normalizedResolvedTarget(_ raw: String?) -> String? {
        guard let raw, let tag = normalizeLanguageTag(raw) else { return nil }
        return targets.first { $0.code.caseInsensitiveCompare(tag) == .orderedSame }?.code ?? tag
    }

    /// Same-language check used before calling Translation.framework. Treats
    /// region suffixes as equivalent (`en` == `en-US`), while keeping
    /// Traditional/Simplified Chinese distinct.
    static func sameLanguage(_ a: String, _ b: String) -> Bool {
        guard let na = normalizedResolvedTarget(a)?.lowercased(),
              let nb = normalizedResolvedTarget(b)?.lowercased() else { return false }
        if na == nb { return true }
        let pa = na.split(separator: "-").map(String.init)
        let pb = nb.split(separator: "-").map(String.init)
        let baseA = pa.first ?? na
        let baseB = pb.first ?? nb
        guard baseA == baseB else { return false }
        if baseA == "zh" {
            return na.hasPrefix(nb + "-") || nb.hasPrefix(na + "-")
        }
        func script(_ parts: [String]) -> String? {
            parts.dropFirst().first { $0.count == 4 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
        }
        if let sa = script(pa), let sb = script(pb), sa != sb { return false }
        return true
    }

    /// Custom translation command aliases are stored as a JSON object string
    /// (`{"hk":"zh-Hant","ru":"ru"}`). Aliases use 1–16 ASCII letters because
    /// the `,,` command collector only receives letters.
    static func normalizedAlias(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard customCommandAliasLength.contains(key.count) else { return nil }
        guard key.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return key
    }

    /// Decode the custom alias JSON. Invalid entries are reported instead of
    /// silently acting as a different language; callers can show the first
    /// problem in the settings UI. Duplicate case-insensitive aliases keep
    /// the first entry in sorted order and report the duplicate.
    static func decodeCustomCommands(_ raw: String) -> (commands: [String: String], problems: [String]) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([:], []) }
        guard let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return ([:], ["格式錯誤：需為 JSON 物件"])
        }
        var commands: [String: String] = [:]
        var problems: [String] = []
        for key in obj.keys.sorted() {
            guard let alias = normalizedAlias(key) else {
                problems.append("「\(key)」不是合法別名（限 1–16 個英文字母）")
                continue
            }
            guard let value = obj[key] as? String,
                  let target = normalizedResolvedTarget(value) else {
                problems.append("「\(alias)」的目標語言代碼無效")
                continue
            }
            if commands[alias] != nil {
                problems.append("別名「\(alias)」重複（大小寫不同）")
                continue
            }
            commands[alias] = target
        }
        if commands.count > maxCustomCommandCount {
            problems.append("自訂翻譯指令最多 \(maxCustomCommandCount) 筆，超出部分已忽略")
            let kept = commands.sorted { $0.key < $1.key }.prefix(maxCustomCommandCount)
            commands = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        return (commands, problems)
    }

    /// Canonical JSON for storage. Empty map returns an empty string so the
    /// UserDefaults key can be removed / keep the default.
    static func encodeCustomCommands(_ commands: [String: String]) -> String {
        var clean: [String: String] = [:]
        for (key, value) in commands {
            guard let alias = normalizedAlias(key),
                  let target = normalizedResolvedTarget(value) else { continue }
            clean[alias] = target
        }
        if clean.count > maxCustomCommandCount {
            let kept = clean.sorted { $0.key < $1.key }.prefix(maxCustomCommandCount)
            clean = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        guard !clean.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Resolve an inline `,,TR<suffix>` target. Command collection only receives
    /// ASCII letters, so this maps short aliases (`us`/`en`, `tw`/`cn`, `jp`,
    /// `kr`, ...) to curated target codes; full English names are accepted
    /// too. User-defined aliases in `customCommands` take precedence over the
    /// built-in table. Returns nil when the suffix is unknown; callers show an
    /// error instead of silently falling back to the configured target.
    static func commandTarget(for raw: String, customCommands: String = "") -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let custom = decodeCustomCommands(customCommands).commands[key] {
            return custom
        }
        let aliases: [String: String] = [
            "zh": "zh-Hant", "tw": "zh-Hant", "hant": "zh-Hant", "zhhant": "zh-Hant",
            "cn": "zh-Hans", "hans": "zh-Hans", "zhhans": "zh-Hans",
            "en": "en", "us": "en", "eng": "en", "english": "en",
            "ja": "ja", "jp": "ja", "jpn": "ja", "japanese": "ja",
            "ko": "ko", "kr": "ko", "kor": "ko", "korean": "ko",
            "fr": "fr", "fra": "fr", "fre": "fr", "french": "fr",
            "de": "de", "deu": "de", "ger": "de", "german": "de",
            "es": "es", "spa": "es", "spanish": "es",
            "pt": "pt-BR", "br": "pt-BR", "ptbr": "pt-BR", "portuguese": "pt-BR",
            "vi": "vi", "vie": "vi", "vietnamese": "vi",
            "th": "th", "tha": "th", "thai": "th",
            "id": "id", "ind": "id", "indonesian": "id",
        ]
        if let mapped = aliases[key] { return mapped }
        return nil
    }

    /// Digits, punctuation, emoji, and whitespace alone are not translatable.
    static func validateTranslatableText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return text.contains { $0.isLetter }
    }

    enum ClipboardTranslationInput: Equatable, Sendable {
        case text(String)
        case image
        case empty
    }

    /// Choose the `,,TR` input source. Non-whitespace clipboard text has
    /// priority over an image; an image-only clipboard falls back to OCR.
    static func clipboardTranslationInput(text: String?, hasImage: Bool) -> ClipboardTranslationInput {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text(text)
        }
        return hasImage ? .image : .empty
    }

    static func lengthError(for text: String, limit: Int = maxTextLength) -> TranslationError? {
        guard text.count <= limit else { return .tooLong(actual: text.count, limit: limit) }
        return nil
    }

    /// Split long text into deterministic, order-preserving chunks.
    ///
    /// Every chunk is at most `limit` Characters (never splits a grapheme
    /// cluster) and `chunks.joined() == text`. When possible, cut after a
    /// newline, sentence terminator, or whitespace so each chunk translates as
    /// a natural span; otherwise fall back to a hard character boundary.
    static func splitIntoChunks(_ text: String, limit: Int = chunkCharacterLimit) -> [String] {
        guard limit > 0, text.count > limit else { return [text] }
        var chunks: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let remaining = text[start...]
            if remaining.count <= limit {
                chunks.append(String(remaining))
                break
            }
            let hardEnd = text.index(start, offsetBy: limit)
            let preferredStart = text.index(start, offsetBy: max(1, limit / 2))
            var scan = start
            var lastNewline: String.Index?
            var lastSentence: String.Index?
            var lastWhitespace: String.Index?
            while scan < hardEnd {
                let next = text.index(after: scan)
                let ch = text[scan]
                if next >= preferredStart {
                    if ch == "\n" {
                        lastNewline = next
                    } else if "。！？.!?；;".contains(ch) {
                        lastSentence = next
                    } else if ch == " " || ch == "\t" || ch == "　" {
                        lastWhitespace = next
                    }
                }
                scan = next
            }
            let cut = lastNewline ?? lastSentence ?? lastWhitespace ?? hardEnd
            chunks.append(String(text[start..<cut]))
            start = cut
        }
        return chunks
    }

    struct SourceDetectionResult: Equatable, Sendable {
        let source: String
        let confidence: Double
        let margin: Double
    }

    /// Detect the source language with the same conservative thresholds as the
    /// standalone PoC: combined Chinese confidence must beat the runner-up by
    /// 0.2 and reach 0.7; short/mixed text is ambiguous rather than guessed.
    static func detectSource(_ text: String) -> Result<SourceDetectionResult, TranslationError> {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 5)
        let hant = hypotheses[.traditionalChinese] ?? 0
        let hans = hypotheses[.simplifiedChinese] ?? 0
        let zhCombined = min(1.0, hant + hans)
        let zhVariant = hant >= hans ? "zh-Hant" : "zh-Hans"
        let nonChinese = hypotheses.filter { $0.key != .traditionalChinese && $0.key != .simplifiedChinese }
        let topNonChinese = nonChinese.max { $0.value < $1.value }

        let candidate: String
        let confidence: Double
        let second: Double
        if zhCombined > 0, zhCombined >= (topNonChinese?.value ?? 0) {
            candidate = zhVariant
            confidence = zhCombined
            second = topNonChinese?.value ?? 0
        } else if let topNonChinese {
            candidate = topNonChinese.key.rawValue
            confidence = topNonChinese.value
            second = zhCombined
        } else {
            return .failure(.ambiguousSource)
        }
        let margin = confidence - second
        guard confidence >= 0.7, margin >= 0.2 else { return .failure(.ambiguousSource) }
        return .success(SourceDetectionResult(source: candidate, confidence: confidence, margin: margin))
    }

    /// Compact hint for command errors and help.
    static let commandTargetHint = "en／us（英文）、tw（繁體）、cn（簡體）、ja／jp、ko／kr、fr、de、es、pt／br、vi、th、id"

    /// Whether a Translation framework response language matches the requested
    /// target (handles script/region suffixes such as `zh-Hant-TW`, `en-US`).
    /// Kept for the existing Translation harness and tests; controller paths
    /// use `sameLanguage` before starting a request.
    static func responseMatchesTarget(_ responseTarget: String, _ requested: String) -> Bool {
        let r = responseTarget.lowercased()
        let t = requested.lowercased()
        if t == "zh-hant" { return r == "zh-hant" || r.hasPrefix("zh-hant-") }
        if t == "zh-hans" { return r == "zh-hans" || r.hasPrefix("zh-hans-") }
        return r == t || r.hasPrefix(t + "-")
    }
}

/// User-facing failure reasons for `,,TR`, shared by the controller and tests.
enum TranslationError: Error, Equatable, Sendable {
    case emptyClipboard
    case noTranslatableText
    case tooLong(actual: Int, limit: Int)
    case runtimeUnavailable
    case ambiguousSource
    case sameLanguage(String)
    case unsupportedPair(from: String, to: String)
    case notInstalled(from: String, to: String)
    case timeout(seconds: Int)
    case failed(String)
    case emptyResult

    var toastMessage: String {
        switch self {
        case .emptyClipboard:
            return "剪貼簿為空"
        case .noTranslatableText:
            return "剪貼簿沒有可翻譯的文字"
        case .tooLong(let actual, let limit):
            return "文字太長（\(actual) 字，上限 \(limit) 字）"
        case .runtimeUnavailable:
            return "翻譯需 macOS 26 以上"
        case .ambiguousSource:
            return "無法判斷來源語言（文字太短或混雜）"
        case .sameLanguage(let tag):
            return "來源與目標語言相同：\(TranslationSupport.displayName(for: tag))"
        case .unsupportedPair(let from, let to):
            return "不支援翻譯：\(TranslationSupport.displayName(for: from)) → \(TranslationSupport.displayName(for: to))"
        case .notInstalled(let from, let to):
            return "翻譯語言包未安裝：\(TranslationSupport.displayName(for: from)) → \(TranslationSupport.displayName(for: to))（請至系統設定下載）"
        case .timeout(let seconds):
            return "翻譯逾時（\(seconds) 秒）"
        case .failed(let reason):
            return "翻譯失敗：\(reason)"
        case .emptyResult:
            return "翻譯結果為空"
        }
    }
}
