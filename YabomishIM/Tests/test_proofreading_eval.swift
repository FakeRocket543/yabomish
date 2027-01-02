import Foundation
import Carbon

/// Fixed deterministic proofreading evaluation set for #91.
/// Uses explicit token sequences (derived from NLTokenizer once) so results are
/// reproducible across macOS versions; classification/false-positive/miss counts
/// are checked exactly.
func testInputProofreaderEval() {
    let lexicon: Set<String> = [
        "牛肉麵", "謝謝", "台北", "中華民國", "世界", "報告", "打", "的",
        "這是", "我用", "Mac", "hello",
    ]
    let known: (String) -> Bool? = { lexicon.contains($0) }

    struct Case {
        let name: String
        let text: String
        let tokens: [String]
        let expected: [InputProofIssueKind]
        let expectSoftUnknown: Bool
    }
    let cases: [Case] = [
        Case(name: "correct_word", text: "牛肉麵", tokens: ["牛肉麵"], expected: [], expectSoftUnknown: false),
        Case(name: "correct_polite_redup", text: "謝謝", tokens: ["謝謝"], expected: [], expectSoftUnknown: false),
        Case(name: "correct_long_word", text: "中華民國", tokens: ["中華民國"], expected: [], expectSoftUnknown: false),
        Case(name: "repeated_chars_3", text: "打打打", tokens: ["打打", "打"], expected: [.repeatedCharacters], expectSoftUnknown: false),
        Case(name: "repeated_particle", text: "的的", tokens: ["的", "的"], expected: [.repeatedCharacters], expectSoftUnknown: false),
        Case(name: "repeated_word", text: "台北 台北", tokens: ["台北", "台北"], expected: [.repeatedWord], expectSoftUnknown: false),
        Case(name: "repeated_unknown_word", text: "火星 火星", tokens: ["火星", "火星"], expected: [.repeatedWord], expectSoftUnknown: false),
        Case(name: "repeated_english", text: "hello hello", tokens: ["hello", "hello"], expected: [.repeatedWord], expectSoftUnknown: false),
        Case(name: "unknown_typo", text: "這是火星詞", tokens: ["這", "是", "火星", "詞"], expected: [.unknownWord], expectSoftUnknown: false),
        Case(name: "proper_noun_soft_hint", text: "台積電", tokens: ["台積", "電"], expected: [.unknownWord], expectSoftUnknown: true),
        Case(name: "non_particle_redup_unknown", text: "猩猩", tokens: ["猩猩"], expected: [.unknownWord], expectSoftUnknown: false),
        Case(name: "mixed_chinese_english", text: "我用 Mac 打報告", tokens: ["我", "Mac", "打", "報告"], expected: [], expectSoftUnknown: false),
        Case(name: "code_switch", text: "hello 世界", tokens: ["hello", "世界"], expected: [], expectSoftUnknown: false),
        Case(name: "punctuation_only", text: "。，！", tokens: [], expected: [], expectSoftUnknown: false),
        Case(name: "empty", text: "", tokens: [], expected: [], expectSoftUnknown: false),
    ]

    var falsePositives = 0
    var misses = 0
    var mismatches = 0
    var softHintVerified = 0
    var expectedSoftCount = 0
    var totalIssues = 0
    var totalChars = 0
    let start = Date()
    for c in cases {
        if c.expectSoftUnknown { expectedSoftCount += 1 }
        let issues = InputProofreader.analyze(
            c.text,
            tokenize: { _ in c.tokens },
            containsWord: known
        )
        totalChars += c.text.count
        totalIssues += issues.count
        let kinds = issues.map(\.kind)
        for expected in c.expected where !kinds.contains(expected) {
            misses += 1
            check(false, "proofread eval miss [\(c.name)] expected \(expected) got \(kinds)")
        }
        for kind in kinds where !c.expected.contains(kind) {
            falsePositives += 1
            check(false, "proofread eval false positive [\(c.name)] got \(kind) issues=\(issues)")
        }
        if kinds != c.expected {
            mismatches += 1
            check(false, "proofread eval exact mismatch [\(c.name)] expected \(c.expected) got \(kinds)")
        }
        checkEqual(issues.count, c.expected.count, "eval case [\(c.name)] exact issue count")
        if c.expectSoftUnknown {
            if let issue = issues.first(where: { $0.kind == .unknownWord }),
               issue.message.contains("仍可送出") {
                softHintVerified += 1
            } else {
                check(false, "soft hint [\(c.name)] must contain 仍可送出: \(issues)")
            }
        }
    }
    let elapsedMs = Date().timeIntervalSince(start) * 1000.0
    checkEqual(falsePositives, 0, "proofread eval false positives = 0")
    checkEqual(misses, 0, "proofread eval misses = 0")
    checkEqual(mismatches, 0, "proofread eval exact mismatches = 0")
    checkEqual(softHintVerified, expectedSoftCount, "proofread eval soft hints verified")
    check(cases.count == 15, "proofread eval covers all required categories")
    check(elapsedMs < 5000, "proofread eval elapsed reasonable: \(String(format: "%.2f", elapsedMs))ms")
    check(true, "proofread eval summary cases=\(cases.count) chars=\(totalChars) issues=\(totalIssues) fp=\(falsePositives) fn=\(misses) mismatches=\(mismatches) soft=\(softHintVerified) ms=\(String(format: "%.2f", elapsedMs))")
}

/// Test-only preference double for proofreading hint gating.
private struct ProofHintGatePrefs: IMEPreferences {
    let proofreadEnabled: Bool
    var suggestEnabled = false
    var autoCommit = false
    var fuzzyMatch = false
    var showCodeHint = false
    var suggestStrategy = ""
    var wordCorpus = ""
    var wordQuickEnabled = false
    var charSuggest = false
    var emojiSuggest = false
    var emojiFirst = false
    var suggestLayerOrder: [String] = []
    var regionVariant = ""
    var punctuationPairing = false
    var homophoneAutoExit = false
    var afmSuggest = false
    var afmNextSentence = false
    var afmPauseSeconds = 0.0
    var afmCandidateCount = 0
    var afmInEnglishMode = false
    var outputSimplified = false
    func domainEnabled(_ key: String) -> Bool { false }
    func domainPriority(_ key: String) -> Int { 0 }
}

/// #91 settings/engine path: deterministic proof hint only fires when the
/// independent proofreadEnabled switch is on; disabling it stays silent.
func testProofreadingEngineHintGate() {
    let onDelegate = MockEngineDelegate()
    let onEngine = InputEngine(cinTable: CINTable(), prefs: ProofHintGatePrefs(proofreadEnabled: true))
    onEngine.delegate = onDelegate
    onEngine._commitText("打打打")
    if IsSecureEventInputEnabled() {
        check(!onDelegate.codeHints.contains(where: { $0.contains("可能重複") }),
              "secure input suppresses proof hint")
    } else {
        check(onDelegate.codeHints.contains(where: { $0.contains("可能重複") && $0.contains("打打打") }),
              "proofreadEnabled=true emits deterministic proof hint: \(onDelegate.codeHints)")
    }

    let offDelegate = MockEngineDelegate()
    let offEngine = InputEngine(cinTable: CINTable(), prefs: ProofHintGatePrefs(proofreadEnabled: false))
    offEngine.delegate = offDelegate
    offEngine._commitText("打打打")
    check(!offDelegate.codeHints.contains(where: { $0.contains("可能重複") }),
          "proofreadEnabled=false emits no proof hint")
}
