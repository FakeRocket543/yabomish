import Foundation
import NaturalLanguage

/// Shared, platform-independent rules for clipboard translation (`...,,TR`).
/// The macOS 26 Translation.framework call lives in
/// `YabomishInputController+Translation.swift`; keeping normalization and
/// validation here makes them testable by the headless test runner.
enum TranslationSupport {
    static let defaultTarget = "zh-Hant"
    static let maxTextLength = 1500
    static let timeoutSeconds: Double = 30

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
    /// ambiguity) but accept common aliases and the generic ASCII tag shape.
    static func normalizeLanguageTag(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        let aliases: [String: String] = [
            "zh": "", // ambiguous; require script/region
            "zh-tw": "zh-Hant", "zh_tw": "zh-Hant", "zh-hant-tw": "zh-Hant",
            "zh-hant-hk": "zh-Hant", "zh-hant": "zh-Hant",
            "zh-cn": "zh-Hans", "zh_cn": "zh-Hans", "zh-hans-cn": "zh-Hans",
            "zh-hans-sg": "zh-Hans", "zh-hans": "zh-Hans",
        ]
        if let mapped = aliases[lower] { return mapped.isEmpty ? nil : mapped }
        let chars = Array(t)
        guard (2...20).contains(chars.count), let first = chars.first, first.isASCII, first.isLetter else { return nil }
        guard !t.hasPrefix("-"), !t.hasSuffix("-"), !t.contains("--") else { return nil }
        for ch in chars {
            guard ch.isASCII, ch.isLetter || ch.isNumber || ch == "-" else { return nil }
        }
        return t
    }

    /// Resolve a stored target preference. Unknown/invalid values fall back to
    /// the Traditional Chinese default instead of leaving a broken state.
    static func normalizedTarget(_ raw: String?) -> String {
        guard let raw, let tag = normalizeLanguageTag(raw) else { return defaultTarget }
        return targets.first { $0.code.caseInsensitiveCompare(tag) == .orderedSame }?.code ?? defaultTarget
    }

    /// Resolve an inline `,,TR<suffix>` target. Command collection only receives
    /// ASCII letters, so this maps short aliases (`us`/`en`, `tw`/`cn`, `jp`,
    /// `kr`, ...) to the curated target codes; full English names are accepted
    /// too. Returns nil when the suffix is unknown; callers show an error
    /// instead of silently falling back to the configured target.
    static func commandTarget(for raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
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

    static func lengthError(for text: String, limit: Int = maxTextLength) -> TranslationError? {
        guard text.count <= limit else { return .tooLong(actual: text.count, limit: limit) }
        return nil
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
