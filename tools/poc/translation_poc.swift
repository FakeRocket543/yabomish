import AppKit
import Foundation
import NaturalLanguage

#if canImport(Translation)
import Translation
#endif

/// Standalone PoC for macOS on-device system translation (issue #65).
/// Intentionally not wired into YabomishIM. Verifies availability,
/// source-language detection, translation latency, and error paths.
///
/// Build (repo root):
///   swiftc -parse-as-library -O -target "$(uname -m)-apple-macos14.0" \
///     -sdk "$(xcrun --show-sdk-path)" \
///     tools/poc/translation_poc.swift -o /tmp/translation_poc
/// Run:
///   /tmp/translation_poc --text "今天天氣很好" --target en
///   /tmp/translation_poc --clipboard --target ja
///   /tmp/translation_poc --self-test

struct Options {
    var text: String?
    var readClipboard = false
    var source = "auto"
    var target: String?
    var json = false
    var selfTest = false
    var timeout: Double = 30
}

func usage() -> String {
    """
    Usage: translation_poc (--text <text> | --clipboard) --target <lang>
                           [--source auto|<lang>] [--json] [--timeout <seconds>]
           translation_poc --self-test

    Source defaults to auto (NLLanguageRecognizer, confidence ≥ 0.7 and margin ≥ 0.2).
    Chinese tags must be zh-Hant or zh-Hans (zh-TW/zh-CN are normalized).
    Target is required outside --self-test. Language packs must already be installed;
    this PoC never downloads packs. Translation output is raw UTF-8 on stdout;
    diagnostics/metadata go to stderr. --json emits one JSON object for success or failure.
    --timeout bounds session.translate() after availability/readiness checks.
    """
}

struct OptionError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func parseOptions(_ args: [String]) throws -> Options {
    var o = Options()
    var i = 0
    var sawText = false
    var sawClipboard = false
    var sawSource = false
    var sawTarget = false
    var sawTimeout = false
    var sawJSON = false
    var sawSelfTest = false
    while i < args.count {
        let a = args[i]
        switch a {
        case "--help", "-h":
            print(usage())
            exit(0)
        case "--text":
            guard !sawText, i + 1 < args.count else { throw OptionError(message: "--text needs one value and cannot repeat") }
            sawText = true; o.text = args[i + 1]; i += 2
        case "--clipboard":
            guard !sawClipboard else { throw OptionError(message: "--clipboard cannot repeat") }
            sawClipboard = true; o.readClipboard = true; i += 1
        case "--source":
            guard !sawSource, i + 1 < args.count else { throw OptionError(message: "--source needs one value and cannot repeat") }
            sawSource = true; o.source = args[i + 1]; i += 2
        case "--target":
            guard !sawTarget, i + 1 < args.count else { throw OptionError(message: "--target needs one value and cannot repeat") }
            sawTarget = true; o.target = args[i + 1]; i += 2
        case "--timeout":
            guard !sawTimeout, i + 1 < args.count, let v = Double(args[i + 1]), v > 0, v.isFinite else {
                throw OptionError(message: "--timeout needs a positive number of seconds")
            }
            sawTimeout = true; o.timeout = v; i += 2
        case "--json":
            guard !sawJSON else { throw OptionError(message: "--json cannot repeat") }
            sawJSON = true; o.json = true; i += 1
        case "--self-test":
            guard !sawSelfTest else { throw OptionError(message: "--self-test cannot repeat") }
            sawSelfTest = true; o.selfTest = true; i += 1
        default:
            throw OptionError(message: "unknown argument: \(a)")
        }
    }
    if o.selfTest {
        guard !sawText, !sawClipboard, !sawTarget, !sawSource, !sawTimeout, !sawJSON else {
            throw OptionError(message: "--self-test cannot be combined with other options")
        }
        return o
    }
    if sawText && sawClipboard {
        throw OptionError(message: "--text and --clipboard are mutually exclusive")
    }
    if !sawText && !sawClipboard {
        throw OptionError(message: "provide --text, --clipboard, or --self-test")
    }
    guard let target = o.target, !target.isEmpty else {
        throw OptionError(message: "--target is required (e.g. --target en)")
    }
    o.target = target
    return o
}

// MARK: - Language tags

func normalizeLanguageTag(_ raw: String) -> String? {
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

func validateTranslatableText(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    // Digits, punctuation, emoji, and whitespace alone are not translatable text.
    return text.contains { $0.isLetter }
}

// MARK: - Source detection

struct SourceDetectionResult {
    let source: String
    let confidence: Double
    let margin: Double
}

func detectSource(_ text: String) -> Result<SourceDetectionResult, PoCError> {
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
        return .failure(PoCError(code: .ambiguous, name: "ambiguous", message: "unable to detect source language"))
    }
    let margin = confidence - second
    guard confidence >= 0.7, margin >= 0.2 else {
        return .failure(PoCError(
            code: .ambiguous, name: "ambiguous",
            message: "source language is ambiguous (candidate \(candidate) confidence \(String(format: "%.2f", confidence)), pass --source)"))
    }
    return .success(SourceDetectionResult(source: candidate, confidence: confidence, margin: margin))
}

// MARK: - Exit / errors

enum ExitCode: Int32 {
    case ok = 0
    case selfTestFailure = 1
    case usage = 2
    case unsupported = 3
    case notInstalled = 4
    case input = 5
    case ambiguous = 6
    case translationFailure = 7
    case unavailable = 8
}

struct PoCError: Error {
    let code: ExitCode
    let name: String
    let message: String
}

struct TranslationSuccess {
    let text: String
    let source: String
    let target: String
    let responseSource: String
    let responseTarget: String
    let elapsedMs: Int
}

func emitFailure(_ error: PoCError, json: Bool) {
    if json {
        let obj: [String: Any] = [
            "ok": false,
            "error": ["code": error.name, "message": error.message],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            print(s)
        }
    } else {
        FileHandle.standardError.write(Data("error[\(error.name)]: \(error.message)\n".utf8))
    }
}

func emitSuccess(_ result: TranslationSuccess, json: Bool) {
    if json {
        let obj: [String: Any] = [
            "ok": true,
            "source": result.source,
            "target": result.target,
            "responseSource": result.responseSource,
            "responseTarget": result.responseTarget,
            "elapsedMs": result.elapsedMs,
            "text": result.text,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            print(s)
        }
    } else {
        FileHandle.standardOutput.write(Data(result.text.utf8))
    }
}

// MARK: - Translation

#if canImport(Translation)
/// Lets us pass TranslationSession across structured-concurrency closures; the
/// session itself serializes its own work and has an explicit cancel().
@available(macOS 26.0, *)
final class TranslationSessionBox: @unchecked Sendable {
    let session: TranslationSession
    init(_ session: TranslationSession) { self.session = session }
}

@available(macOS 26.0, *)
enum TranslateRace {
    case success(TranslationSession.Response)
    case failure(String)
    case timeout
}

@available(macOS 26.0, *)
func translateOne(text: String, source: String, target: String, timeout: Double) async -> Result<TranslationSuccess, PoCError> {
    let src = Locale.Language(identifier: source)
    let tgt = Locale.Language(identifier: target)
    let status = await LanguageAvailability().status(from: src, to: tgt)
    switch status {
    case .unsupported:
        return .failure(PoCError(code: .unsupported, name: "unsupported", message: "language pair unsupported: \(source) -> \(target)"))
    case .supported:
        return .failure(PoCError(code: .notInstalled, name: "notInstalled", message: "language pack not installed: \(source) -> \(target)"))
    case .installed:
        break
    @unknown default:
        return .failure(PoCError(code: .translationFailure, name: "translationFailed", message: "unknown availability status for \(source) -> \(target)"))
    }
    let session = TranslationSession(installedSource: src, target: tgt)
    guard await session.isReady else {
        return .failure(PoCError(code: .notInstalled, name: "notInstalled", message: "translation session not ready: \(source) -> \(target)"))
    }
    let box = TranslationSessionBox(session)
    let started = Date()
    let timeoutNanos = UInt64(min(timeout, 3_600) * 1_000_000_000)
    let race: TranslateRace = await withTaskGroup(of: TranslateRace.self) { group in
        group.addTask {
            do { return .success(try await box.session.translate(text)) }
            catch { return .failure(error.localizedDescription) }
        }
        group.addTask {
            do {
                try await Task.sleep(nanoseconds: timeoutNanos)
                return .timeout
            } catch {
                return .failure("cancelled")
            }
        }
        let first = await group.next() ?? .failure("no translation result")
        if case .timeout = first { box.session.cancel() }
        group.cancelAll()
        return first
    }
    let elapsedMs = Int(Date().timeIntervalSince(started) * 1000)
    switch race {
    case .success(let response):
        let out = response.targetText
        guard !out.isEmpty else {
            return .failure(PoCError(code: .translationFailure, name: "translationFailed", message: "empty translation result"))
        }
        return .success(TranslationSuccess(
            text: out,
            source: source,
            target: target,
            responseSource: response.sourceLanguage.maximalIdentifier,
            responseTarget: response.targetLanguage.maximalIdentifier,
            elapsedMs: elapsedMs))
    case .timeout:
        return .failure(PoCError(code: .translationFailure, name: "timeout", message: "translation timed out after \(timeout)s"))
    case .failure(let message):
        return .failure(PoCError(code: .translationFailure, name: "translationFailed", message: message))
    }
}

@available(macOS 26.0, *)
func responseMatchesTarget(_ responseTarget: String, _ requested: String) -> Bool {
    let r = responseTarget.lowercased()
    let t = requested.lowercased()
    if t == "zh-hant" { return r == "zh-hant" || r.hasPrefix("zh-hant-") }
    if t == "zh-hans" { return r == "zh-hans" || r.hasPrefix("zh-hans-") }
    return r == t || r.hasPrefix(t + "-")
}
#endif

// MARK: - Self-test

func runSelfTest() async -> Int32 {
    #if canImport(Translation)
    if #available(macOS 26.0, *) {
        var passed = 0
        var skipped = 0
        var failed = 0
        func pass(_ s: String) { passed += 1; print("PASS \(s)") }
        func skip(_ s: String) { skipped += 1; print("SKIP \(s)") }
        func fail(_ s: String) { failed += 1; print("FAIL \(s)") }

        // Explicit-source translation probes: assert structure/language, not wording.
        let cases: [(String, String, String)] = [
            ("今天天氣很好，我們去公園散步。", "zh-Hant", "en"),
            ("今天天氣很好，我們去公園散步。", "zh-Hant", "ja"),
            ("今天天氣很好，我們去公園散步。", "zh-Hant", "fr"),
            ("今天天气很好，我们去公园散步。", "zh-Hans", "en"),
            ("Hello, how are you today?", "en", "zh-Hant"),
        ]
        for (text, source, target) in cases {
            switch await translateOne(text: text, source: source, target: target, timeout: 30) {
            case .success(let r):
                let label = "\(source)->\(target)"
                if !r.text.isEmpty, responseMatchesTarget(r.responseTarget, target) {
                    pass("\(label) \(r.elapsedMs)ms")
                } else {
                    fail("\(label) response target=\(r.responseTarget) text=\(r.text)")
                }
            case .failure(let e):
                if e.code == .notInstalled || e.code == .unsupported {
                    skip("\(source)->\(target) (\(e.name))")
                } else {
                    fail("\(source)->\(target) \(e.message)")
                }
            }
        }

        // Auto-detection contract (thresholds: >= 0.7 confidence, >= 0.2 margin).
        let detectionCases: [(String, String?)] = [
            ("今天天氣很好，我們去公園散步。", "zh-Hant"),
            ("今天天气很好，我们去公园散步。", "zh-Hans"),
            ("The weather is nice today, and we went for a walk in the park.", "en"),
            ("Hello world", nil),
            ("這個 API response 很慢", nil),
        ]
        for (text, expected) in detectionCases {
            switch detectSource(text) {
            case .success(let result):
                if let expected, result.source == expected {
                    pass("detect \(text) -> \(result.source)")
                } else {
                    fail("detect \(text) -> \(result.source), expected \(expected ?? "ambiguous")")
                }
            case .failure:
                if expected == nil {
                    pass("detect \(text) -> ambiguous (guarded)")
                } else {
                    fail("detect \(text) expected \(expected!) but was ambiguous/failed")
                }
            }
        }

        // Input guards.
        if !validateTranslatableText("123。") { pass("reject no-letter input") } else { fail("no-letter input accepted") }
        if !validateTranslatableText("   ") { pass("reject whitespace input") } else { fail("whitespace input accepted") }
        if normalizeLanguageTag("zh") == nil { pass("reject bare zh") } else { fail("bare zh accepted") }
        if normalizeLanguageTag("zh-TW") == "zh-Hant" { pass("normalize zh-TW") } else { fail("zh-TW normalization") }
        if normalizeLanguageTag("zh-CN") == "zh-Hans" { pass("normalize zh-CN") } else { fail("zh-CN normalization") }

        print("self-test: \(passed) passed, \(skipped) skipped, \(failed) failed")
        return failed == 0 ? ExitCode.ok.rawValue : ExitCode.selfTestFailure.rawValue
    }
    #endif
    print("SKIP macOS < 26.0 or Translation framework unavailable")
    return ExitCode.unavailable.rawValue
}

// MARK: - Main

@main
struct TranslationPoC {
    static func main() async {
        let parsed: Options
        do {
            parsed = try parseOptions(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let wantsJSON = CommandLine.arguments.contains("--json")
            if wantsJSON {
                emitFailure(PoCError(code: .usage, name: "usage", message: "\(error)"), json: true)
            } else {
                FileHandle.standardError.write(Data("error: \(error)\n\(usage())\n".utf8))
            }
            exit(ExitCode.usage.rawValue)
        }

        if parsed.selfTest {
            exit(await runSelfTest())
        }

        #if canImport(Translation)
        guard #available(macOS 26.0, *) else {
            FileHandle.standardError.write(Data("error: macOS 26.0+ with Translation.framework is required\n".utf8))
            exit(ExitCode.unavailable.rawValue)
        }

        let rawText: String?
        if parsed.readClipboard {
            rawText = await MainActor.run { NSPasteboard.general.string(forType: .string) }
        } else {
            rawText = parsed.text
        }
        guard let text = rawText, validateTranslatableText(text) else {
            emitFailure(PoCError(code: .input, name: "input", message: "input is empty, missing, or contains no letters"), json: parsed.json)
            exit(ExitCode.input.rawValue)
        }

        let source: String
        if parsed.source == "auto" {
            switch detectSource(text) {
            case .success(let result):
                source = result.source
            case .failure(let e):
                emitFailure(e, json: parsed.json)
                exit(e.code.rawValue)
            }
        } else {
            guard let normalized = normalizeLanguageTag(parsed.source) else {
                emitFailure(PoCError(code: .usage, name: "usage", message: "invalid --source language tag: \(parsed.source)"), json: parsed.json)
                exit(ExitCode.usage.rawValue)
            }
            source = normalized
        }

        guard let rawTarget = parsed.target, let target = normalizeLanguageTag(rawTarget) else {
            emitFailure(PoCError(code: .usage, name: "usage", message: "invalid --target language tag: \(parsed.target ?? "")"), json: parsed.json)
            exit(ExitCode.usage.rawValue)
        }
        guard source.lowercased() != target.lowercased() else {
            emitFailure(PoCError(code: .usage, name: "usage", message: "source and target language are identical: \(source)"), json: parsed.json)
            exit(ExitCode.usage.rawValue)
        }

        let outcome = await translateOne(text: text, source: source, target: target, timeout: parsed.timeout)
        switch outcome {
        case .success(let result):
            emitSuccess(result, json: parsed.json)
            exit(ExitCode.ok.rawValue)
        case .failure(let e):
            emitFailure(e, json: parsed.json)
            exit(e.code.rawValue)
        }
        #else
        FileHandle.standardError.write(Data("error: Translation framework unavailable in this SDK\n".utf8))
        exit(ExitCode.unavailable.rawValue)
        #endif
    }
}
