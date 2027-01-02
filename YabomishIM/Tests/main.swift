import AppKit
import Foundation

// Minimal test harness
var passed = 0
var failed = 0

func check(_ condition: Bool, _ msg: String = "", file: String = #file, line: Int = #line) {
    if condition { passed += 1; if !msg.isEmpty { print("PASS \(msg)") } }
    else { failed += 1; print("FAIL [\(file):\(line)] \(msg)") }
}

func checkEqual<T: Equatable>(_ a: T, _ b: T, _ msg: String = "", file: String = #file, line: Int = #line) {
    if a == b { passed += 1; if !msg.isEmpty { print("PASS \(msg)") } }
    else { failed += 1; print("FAIL [\(file):\(line)] \(msg) — got \(a), expected \(b)") }
}

// === Tests ===

func testDataDownloaderBackoff() {
    // 退避：30s 起指數成長（30/60/120/240）、300s 封頂；成功歸零；退避期略過。
    // 以現在時間為軸（isInBackoff 用真實 Date()，假 2023 時間會誤判已到期）。
    let t0 = Date()
    DataDownloader.resetBackoff()
    check(!DataDownloader.isInBackoff, "backoff initially off")
    checkEqual(DataDownloader.backoffRemaining(now: t0), 0, "backoff remaining 0 initially")

    DataDownloader.recordFailure(now: t0)  // 1st: +30s
    checkEqual(DataDownloader.backoffRemaining(now: t0), 30, "backoff 1st failure = 30s")
    check(DataDownloader.isInBackoff, "backoff on after failure")

    DataDownloader.recordFailure(now: t0)  // 2nd: +60s
    checkEqual(DataDownloader.backoffRemaining(now: t0), 60, "backoff 2nd failure = 60s")

    DataDownloader.recordFailure(now: t0)  // 3rd: +120s
    checkEqual(DataDownloader.backoffRemaining(now: t0), 120, "backoff 3rd failure = 120s")

    DataDownloader.recordFailure(now: t0)  // 4th: +240s
    checkEqual(DataDownloader.backoffRemaining(now: t0), 240, "backoff 4th failure = 240s")

    DataDownloader.recordFailure(now: t0)  // 5th: capped 300s
    checkEqual(DataDownloader.backoffRemaining(now: t0), 300, "backoff 5th failure capped = 300s")

    DataDownloader.recordFailure(now: t0)  // 6th: still capped
    checkEqual(DataDownloader.backoffRemaining(now: t0), 300, "backoff 6th failure stays capped = 300s")

    // 退避到期後可重試
    checkEqual(DataDownloader.backoffRemaining(now: t0.addingTimeInterval(301)), 0, "backoff expired after window")

    // 成功歸零
    DataDownloader.resetBackoff()
    check(!DataDownloader.isInBackoff, "backoff cleared after success")
    checkEqual(DataDownloader.backoffRemaining(now: t0), 0, "backoff remaining 0 after reset")

    // ensureData 在退避期直接回 false（不發網路請求、不誤報成功）。
    // 若開發機已下載語料，isDataAvailable 會先回 true（與退避無關）——此時改驗退避狀態本身。
    if DataDownloader.isDataAvailable {
        DataDownloader.setBackoffForTesting(failures: 1, nextRetry: Date().addingTimeInterval(60))
        check(DataDownloader.isInBackoff, "backoff active (data already available, ensureData short-circuits true)")
    } else {
        DataDownloader.setBackoffForTesting(failures: 1, nextRetry: Date().addingTimeInterval(60))
        var got: Bool? = nil
        DataDownloader.ensureData { got = $0 }
        checkEqual(got, false, "ensureData returns false during backoff")
    }
    DataDownloader.resetBackoff()
}

func testNeedsDownloadTruthTable() {
    // 方案 C 升級閘真值表(controller 呼叫閘唯一判據):
    // none 永假;無語料 lite/full 皆真;已裝僅「期望 full 且已裝非 full」真。
    check(!DataDownloader.needsDownload(variant: "none", dataAvailable: false, downloadedVariant: "lite"), "none+無語料=false")
    check(!DataDownloader.needsDownload(variant: "none", dataAvailable: true, downloadedVariant: "lite"), "none+有語料=false")
    check(DataDownloader.needsDownload(variant: "lite", dataAvailable: false, downloadedVariant: "lite"), "lite+無語料=true")
    check(!DataDownloader.needsDownload(variant: "lite", dataAvailable: true, downloadedVariant: "lite"), "lite+已裝lite=false")
    check(DataDownloader.needsDownload(variant: "full", dataAvailable: false, downloadedVariant: "lite"), "full+無語料=true")
    check(DataDownloader.needsDownload(variant: "full", dataAvailable: true, downloadedVariant: "lite"), "full+已裝lite=true(升級)")
    check(!DataDownloader.needsDownload(variant: "full", dataAvailable: true, downloadedVariant: "full"), "full+已裝full=false")
    check(!DataDownloader.needsDownload(variant: "lite", dataAvailable: true, downloadedVariant: "full"), "lite+已裝full=false(superset 不動)")
}

func testHarness() {
    check(true, "true is true")
    check(!false, "not-false is true")
    checkEqual(1, 1, "1 == 1")
    checkEqual("abc", "abc", "string equality")
}

func testMockDelegateRecords() {
    let mock = MockEngineDelegate()
    mock.engineDidUpdateComposing("abc")
    mock.engineDidShowToast("A")
    mock.engineDidCommit("好")
    mock.engineDidCommitPair("左", "右")
    mock.engineDidClearComposing()
    mock.engineDidDeleteBack()
    mock.engineDidSuggest(["a", "b"])

    checkEqual(mock.composingUpdates.count, 1, "composing update recorded")
    checkEqual(mock.composingUpdates.first!, "abc", "composing value")
    checkEqual(mock.toasts.count, 1, "toast recorded")
    checkEqual(mock.toasts.first!, "A", "toast value")
    checkEqual(mock.commits.count, 1, "commit recorded")
    checkEqual(mock.commits.first!, "好", "commit value")
    checkEqual(mock.commitPairs.count, 1, "commitPair recorded")
    checkEqual(mock.clearCount, 1, "clear recorded")
    checkEqual(mock.deleteBackCount, 1, "deleteBack recorded")
    checkEqual(mock.suggestions.count, 1, "suggestions recorded")
    checkEqual(mock.suggestions.first!.count, 2, "suggestion items")
}

func testMockDelegateReset() {
    let mock = MockEngineDelegate()
    mock.engineDidCommit("x")
    mock.engineDidShowToast("t")
    mock.engineDidClearComposing()
    mock.engineDidDeleteBack()
    mock.reset()
    checkEqual(mock.commits.count, 0, "commits cleared after reset")
    checkEqual(mock.toasts.count, 0, "toasts cleared after reset")
    checkEqual(mock.clearCount, 0, "clearCount reset")
    checkEqual(mock.deleteBackCount, 0, "deleteBackCount reset")
}

func testMockDelegateMultipleCalls() {
    let mock = MockEngineDelegate()
    mock.engineDidUpdateComposing("a")
    mock.engineDidUpdateComposing("ab")
    mock.engineDidUpdateComposing("abc")
    checkEqual(mock.composingUpdates.count, 3, "three composing updates")
    checkEqual(mock.composingUpdates.last!, "abc", "last composing value")

    mock.engineDidUpdateCandidates(["好", "號"])
    mock.engineDidUpdateCandidates(["好"])
    checkEqual(mock.candidateUpdates.count, 2, "two candidate updates")
    checkEqual(mock.candidateUpdates.last!.count, 1, "last candidate count")
}

// === Real InputEngine tests ===

func testRealEngineInit() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    check(engine.composing.isEmpty, "composing starts empty")
    check(engine.currentCandidates.isEmpty, "no candidates initially")
    check(!engine.isEnglishMode, "starts in Chinese mode")
    check(!engine.isZhuyinMode, "not in zhuyin mode")
    check(!engine.isPinyinMode, "not in pinyin mode")
}

func testRealToggleEnglish() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.toggleEnglishMode()
    check(engine.isEnglishMode, "English after toggle")
    checkEqual(mock.toasts.last ?? "", "A", "toast should be A")
    engine.toggleEnglishMode()
    check(!engine.isEnglishMode, "Chinese after second toggle")
}

func testRealComposing() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter("a")
    check(!engine.composing.isEmpty, "composing after letter")
    check(mock.composingUpdates.count > 0, "delegate notified")
}

func testRealBackspace() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter("a")
    engine.handleLetter("b")
    let len = engine.composing.count
    engine.handleBackspace()
    check(engine.composing.count < len, "backspace removes char")
}

func testRealEscape() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter("a")
    engine.handleEscape()
    check(engine.composing.isEmpty, "escape clears")
    check(mock.clearCount > 0, "clear notified")
}

func testRealModeSwitch() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let label = engine.switchToMode("s")
    check(!label.isEmpty, "mode switch returns label")
    let label2 = engine.switchToMode("t")
    check(!label2.isEmpty, "switch back returns label")
}

func testRealCommaCommand() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter(",")
    engine.handleLetter(",")
    check(engine.composing.hasPrefix(","), "comma command active")
    engine.handleEscape()
    check(engine.composing.isEmpty, "escape exits comma command")
}

func testAFMQuickToggleCommand() {
    let prev = YabomishPrefs.afmSuggest
    defer {
        YabomishPrefs.afmSuggest = prev
        YabomishPrefs.postPrefsChanged()
    }
    YabomishPrefs.afmSuggest = false
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock

    for c in [",", ",", "f", "m"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(YabomishPrefs.afmSuggest, true, ",,FM enables AFM 補句")
    checkEqual(mock.toasts.last, "AFM 補句 ON", ",,FM ON toast")
    check(engine.composing.isEmpty, ",,FM clears composing")
    check(mock.commits.isEmpty, ",,FM does not commit text")

    for c in [",", ",", "f", "m"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(YabomishPrefs.afmSuggest, false, ",,FM disables AFM 補句")
    checkEqual(mock.toasts.last, "AFM 補句 OFF", ",,FM OFF toast")
}

func testCommaCommandTextExpand() {
    // commands.json v2 契約：type:text 跨平台展開
    let tmp = NSTemporaryDirectory() + "/cmd-test-\(UUID().uuidString).json"
    let json = """
    {"auau": {"type": "text", "text": "sudo apt update && sudo apt upgrade"},
     "ss":   {"type": "shell", "run": "echo hi"}}
    """
    try? json.write(toFile: tmp, atomically: true, encoding: .utf8)
    CommaCommandRunner.reload(path: tmp)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: tmp) }

    checkEqual(CommaCommandRunner.expandText("auau"), "sudo apt update && sudo apt upgrade", "expandText returns text payload")
    checkEqual(CommaCommandRunner.expandText("ss"), nil, "shell command is not text-expandable")
    checkEqual(CommaCommandRunner.expandText("nope"), nil, "unknown command returns nil")

    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    CommaCommandRunner.reload(path: tmp) // after engine init (init reloads real config)
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    for c in [",", ",", "a", "u", "a", "u"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.commits.first, "sudo apt update && sudo apt upgrade", ",,auau commits expanded text")
    check(engine.composing.isEmpty, "composing cleared after text expand")
}

func testHermesReplyParsing() {
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"text":"回覆一"}"#), "回覆一", "JSON text key")
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"reply":"回覆二"}"#), "回覆二", "JSON reply key")
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"response":"回覆三"}"#), "回覆三", "JSON response key")
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"content":"回覆四"}"#), "回覆四", "JSON content key")
    checkEqual(CommaCommandRunner._hermesReplyText("純文字回覆"), "純文字回覆", "plain text passthrough")
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"other":"x"}"#), #"{"other":"x"}"#, "unknown JSON falls back to raw body")
    checkEqual(CommaCommandRunner._hermesReplyText(#"{"text":""}"#), #"{"text":""}"#, "empty text falls back to raw body")
}


func testHermesEndpointLoopbackOnly() {
    checkEqual(CommaCommandRunner.hermesEndpoint(nil)?.absoluteString, "http://127.0.0.1:8765/ask", "nil → default loopback")
    checkEqual(CommaCommandRunner.hermesEndpoint("http://127.0.0.1:9000/ask")?.absoluteString, "http://127.0.0.1:9000/ask", "127.0.0.1 allowed")
    checkEqual(CommaCommandRunner.hermesEndpoint("http://localhost:9000/x")?.absoluteString, "http://localhost:9000/x", "localhost allowed")
    check(CommaCommandRunner.hermesEndpoint("http://[::1]:8765/ask") != nil, "ipv6 loopback allowed")
    check(CommaCommandRunner.hermesEndpoint("http://evil.example.com/ask") == nil, "domain rejected")
    check(CommaCommandRunner.hermesEndpoint("http://192.168.1.5/ask") == nil, "LAN IP rejected")
    check(CommaCommandRunner.hermesEndpoint("https://127.0.0.1/ask") == nil, "https rejected")
    check(CommaCommandRunner.hermesEndpoint("ftp://127.0.0.1/ask") == nil, "non-http scheme rejected")
    check(CommaCommandRunner.hermesEndpoint("not a url") == nil, "garbage rejected")
}
func testCommaCommandHermesDecode() {
    let tmp = NSTemporaryDirectory() + "/cmd-hermes-\(UUID().uuidString).json"
    let json = """
    {"ask": {"type": "hermes", "send": "幫我總結", "url": "http://127.0.0.1:9991/ask"}}
    """
    try? json.write(toFile: tmp, atomically: true, encoding: .utf8)
    CommaCommandRunner.reload(path: tmp)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: tmp) }

    checkEqual(CommaCommandRunner.expandText("ask"), nil, "hermes command is not text-expandable")
    // hermes matched by tryExecute (fires async request; no listener here → error toast path)
    var toastSeen = ""
    let matched = CommaCommandRunner.tryExecute("ask", toast: { toastSeen = $0 }) { _ in }
    check(matched, "hermes command matched by tryExecute")
    check(!CommaCommandRunner.tryExecute("nope", toast: { _ in }) { _ in }, "unknown command unmatched")
    // give async request a moment to fail (connection refused) — toast must fire, no crash
    let deadline = Date().addingTimeInterval(1.0)
    while Date() < deadline && toastSeen.isEmpty { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
    check(toastSeen.contains("Hermes"), "refused connection surfaces error toast, got: \(toastSeen)")
}

func testRealEnterCommitsRaw() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleEnter()
    check(mock.commits.count > 0, "enter commits raw text")
}

func testRealZhuyinModeSwitch() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.switchToMode("zh")
    check(engine.isZhuyinMode, "should be in zhuyin mode")
    engine.exitZhuyinMode()
    check(!engine.isZhuyinMode, "should exit zhuyin mode")
}

// === CINTable tests ===

func makeTempCIN() -> String {
    let content = """
    %gen_inp
    %cname Test
    %selkey 1234567890
    %keyname begin
    a a
    b b
    %keyname end
    %chardef begin
    a 好
    a 號
    ab 哈
    b 不
    qrst 測
    %chardef end
    """
    let path = NSTemporaryDirectory() + "test_\(UUID().uuidString).cin"
    try! content.write(toFile: path, atomically: true, encoding: .utf8)
    return path
}

func loadTestCINTable() -> CINTable {
    let table = CINTable()
    let path = makeTempCIN()
    table.load(cinPath: path)
    try? FileManager.default.removeItem(atPath: path)
    return table
}

func testCINTableLoadAndLookup() {
    let table = loadTestCINTable()
    let a = table.lookup("a")
    check(a.contains("好"), "lookup('a') contains 好")
    check(a.contains("號"), "lookup('a') contains 號")
    let ab = table.lookup("ab")
    check(ab.contains("哈"), "lookup('ab') contains 哈")
    let z = table.lookup("z")
    check(z.isEmpty, "lookup('z') is empty")
}

func testCINTableReverseLookup() {
    let table = loadTestCINTable()
    let r = table.reverseLookup("好")
    check(r.contains("a"), "reverseLookup('好') contains 'a'")
    let empty = table.reverseLookup("不存在")
    check(empty.isEmpty, "reverseLookup('不存在') is empty")
}

func testCINTableWildcard() {
    let table = loadTestCINTable()
    // a* regex becomes ^a.+$ — matches "ab" but not "a" itself
    let results = table.wildcardLookup("a*")
    check(results.contains("哈"), "wildcard 'a*' includes 'ab' entry 哈")
    check(!results.isEmpty, "wildcard 'a*' returns results")
}

func testCINTableHasPrefix() {
    let table = loadTestCINTable()
    check(table.hasPrefix("a"), "hasPrefix('a') is true (ab exists)")
    check(!table.hasPrefix("z"), "hasPrefix('z') is false")
}

func testCINTableValidNextKeys() {
    let table = loadTestCINTable()
    let keys = table.validNextKeys(after: "a")
    check(keys.contains("b"), "validNextKeys(after: 'a') contains 'b'")
}

// === FreqTracker tests ===

func testFreqTrackerRecordAndSort() {
    let tracker = FreqTracker()
    let code = "_test_sort_\(UUID().uuidString)"
    tracker.record(code: code, char: "A")
    tracker.record(code: code, char: "A")
    tracker.record(code: code, char: "A")
    tracker.record(code: code, char: "B")
    tracker.flushAll()
    let sorted = tracker.sorted(["B", "A"], forCode: code)
    checkEqual(sorted, ["A", "B"], "A (3x) before B (1x)")
    tracker.reset()
}

func testFreqTrackerBigramBoost() {
    let tracker = FreqTracker()
    for _ in 0..<5 { tracker.recordBigram(prev: "甲", char: "乙") }
    tracker.flushAll()
    let top = tracker.topBigrams(prev: "甲")
    check(top.contains("乙"), "topBigrams(prev: '甲') contains '乙'")
    let boosted = tracker.bigramBoost(prev: "甲", candidates: ["丙", "乙"])
    check(boosted.first == "乙", "bigramBoost moves '乙' before '丙'")
    tracker.reset()
}

func testFreqTrackerImmediateCacheSort() {
    let tracker = FreqTracker()
    let code = "_test_cache_\(UUID().uuidString)"
    tracker.record(code: code, char: "甲")
    tracker.record(code: code, char: "甲")
    tracker.record(code: code, char: "乙")
    // No flushAll: in-memory cache must reflect recordings immediately
    let sorted = tracker.sorted(["乙", "甲"], forCode: code)
    checkEqual(sorted, ["甲", "乙"], "cache sort visible without flush")
    tracker.reset()
}

func testFreqTrackerResetNoResurrect() {
    let tracker = FreqTracker()
    let code = "_test_reset_\(UUID().uuidString)"
    for _ in 0..<10 { tracker.record(code: code, char: "丙") } // < batchSize, stays pending
    tracker.reset()
    tracker.flushAll()
    let sorted = tracker.sorted(["丁", "丙"], forCode: code)
    checkEqual(sorted, ["丁", "丙"], "reset clears pending — no resurrection after flush")
}

// === CandidateRanker tests ===

func testRankerModeFiltering() {
    let table = loadTestCINTable()
    let tracker = FreqTracker()
    let ranker = CandidateRanker()

    // mode .t — no filtering, returns both
    let tResult = ranker.rank(raw: ["好", "號"], code: "a", prev: "", mode: .t, cinTable: table, freqTracker: tracker)
    check(tResult.contains("好"), "mode .t keeps 好")
    check(tResult.contains("號"), "mode .t keeps 號")

    // mode .sp — only chars whose shortest code == "a"
    let spResult = ranker.rank(raw: ["好", "號"], code: "a", prev: "", mode: .sp, cinTable: table, freqTracker: tracker)
    // Both 好 and 號 have shortest code "a" (1 char), so both should remain
    check(spResult.contains("好") || spResult.contains("號"), "mode .sp keeps chars with shortest code 'a'")
}

// === Integration tests: full typing flow ===

func testIntegrationTypeAndCommit() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    // Load a test CIN table
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    // Type "a" → should have candidates 好/號
    engine.handleLetter("a")
    checkEqual(engine.composing, "a", "composing is 'a'")
    check(engine.currentCandidates.count >= 2, "candidates for 'a'")

    // Space on extendable single code → commit first candidate directly (guard removed)
    engine.handleSpace()
    checkEqual(mock.commits.count, 1, "space on single code commits directly")
    let committed = mock.commits.first ?? ""
    check(committed == "好" || committed == "號", "committed a valid char")
    check(engine.composing.isEmpty, "composing cleared after commit")
    check(mock.toasts.isEmpty, "no hint toast on single-code space")
}

func testIntegrationTypeMultiChar() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    // Type "ab" → should have candidate 哈
    engine.handleLetter("a")
    engine.handleLetter("b")
    checkEqual(engine.composing, "ab", "composing is 'ab'")
    check(engine.currentCandidates.contains("哈"), "candidates contain 哈")

    // Space → commit
    engine.handleSpace()
    checkEqual(mock.commits.first, "哈", "committed 哈")
}

func testIntegrationBackspaceAndRetype() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleBackspace()
    checkEqual(engine.composing, "a", "backspace removes last char")
    engine.handleLetter("b")
    checkEqual(engine.composing, "ab", "retype after backspace")
    engine.handleSpace()
    checkEqual(mock.commits.first, "哈", "commit after backspace+retype")
}

func testSingleCodeSpaceDirectCommit() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    // 'a' is single-char and extendable (ab exists) → space commits directly, no guard
    engine.handleLetter("a")
    engine.handleSpace()
    checkEqual(mock.commits.count, 1, "first space on extendable single code commits")
    check(engine.composing.isEmpty, "composing cleared after commit")
    check(mock.toasts.isEmpty, "no hint toast")
    // Extending to a two-char code still commits on first space
    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleSpace()
    checkEqual(mock.commits.count, 2, "two-char code commits on first space")
}

func testIntegrationEscapeCancels() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    engine.handleLetter("a")
    engine.handleEscape()
    check(engine.composing.isEmpty, "escape clears composing")
    check(engine.currentCandidates.isEmpty, "escape clears candidates")
    checkEqual(mock.commits.count, 0, "escape does not commit")
}

func testIntegrationEnterCommitsRawCode() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleEnter()
    check(mock.commits.contains("ab"), "enter commits raw code 'ab'")
}

func testIntegrationDigitSelect() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    engine.handleLetter("a")
    // "a" has 好 and 號 — select second with digit 2
    if engine.currentCandidates.count >= 2 {
        let second = engine.currentCandidates[1]
        engine.selectCandidate(at: 1)
        check(mock.commits.contains(second), "digit 2 selects second candidate")
    }
}

func testIntegrationCommaCommandMode() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock

    // ,,S → switch to simplified Chinese
    engine.handleLetter(",")
    engine.handleLetter(",")
    engine.handleLetter("s")
    engine.handleSpace()
    check(mock.toasts.count > 0, "comma command shows toast")
}

func testIntegrationQuotePassthrough() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock

    // ' key is no longer intercepted — no engine method to call
    // Just verify engine doesn't have any quote-related side effects
    check(engine.composing.isEmpty, "composing stays empty without quote handler")
    checkEqual(mock.commits.count, 0, "no commits without input")
}

func testIntegrationSequentialCommits() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    // Type and commit multiple chars in sequence
    // (single extendable codes now need two spaces — first shows hint)
    engine.handleLetter("a")
    engine.handleSpace()
    engine.handleSpace()
    engine.handleLetter("b")
    engine.handleSpace()
    engine.handleSpace()
    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleSpace()

    check(mock.commits.count == 3, "three sequential commits")
}

func testSnippetOverflowCommitsExpansion() {
    // 回歸：auau 候選為 snippet 顯示字串時，滿碼後續打（overflow）必須送出展開文字，
    // 不是截斷顯示字串（曾 commit "📝 sudo apt update && sudo apt u..."）
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    let realCommands = AppConstants.sharedDir + "/commands.json"
    guard FileManager.default.contents(atPath: realCommands) != nil,
          UserSnippets.shared.expansion(for: "auau") != nil else {
        print("SKIP testSnippetOverflowCommitsExpansion (live commands.json 無 auau)")
        return
    }

    for c in ["a", "u", "a", "u"] { engine.handleLetter(c) }
    engine.handleLetter("x") // 溢出 maxCodeLength → 觸發第一候選 commit
    let joined = mock.commits.joined()
    check(joined.contains("sudo apt update"), "overflow commits snippet expansion")
    check(!joined.contains("📝"), "overflow never commits display string")
    checkEqual(engine.composing, "x", "overflow char starts new composing")
}

func testSnippetAutoCommitSendsExpansion() {
    // 回歸：autoCommit 開啟時，唯一候選為 snippet 也要送展開文字
    let prev = YabomishPrefs.autoCommit
    YabomishPrefs.autoCommit = true
    defer { YabomishPrefs.autoCommit = prev }

    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let cinPath = makeTempCIN()
    engine.cinTable.load(cinPath: cinPath)
    try? FileManager.default.removeItem(atPath: cinPath)

    guard UserSnippets.shared.expansion(for: "auau") != nil else {
        print("SKIP testSnippetAutoCommitSendsExpansion (live commands.json 無 auau)")
        return
    }

    for c in ["a", "u", "a", "u"] { engine.handleLetter(c) }
    let joined = mock.commits.joined()
    check(joined.contains("sudo apt update"), "autoCommit sends snippet expansion")
    check(!joined.contains("📝"), "autoCommit never commits display string")
}

// === Lookup history（查字歷史）tests ===

func makeTempLookupDir() -> String {
    let dir = NSTemporaryDirectory() + "yabo-lh-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

func testLookupHistoryRecordOrderAndClear() {
    let ft = FreqTracker(dir: makeTempLookupDir())
    ft.recordLookup(mode: "to", query: "隆", char: "籠", code: "xlq")
    ft.recordLookup(mode: "zh", query: "ㄒㄩㄣˋ", char: "訊", code: "cnra")
    let recent = ft.recentLookups(limit: 10)
    checkEqual(recent.count, 2, "two lookup entries")
    checkEqual(recent.first?.char ?? "", "訊", "most recent first")
    checkEqual(recent.first?.mode ?? "", "zh", "mode recorded")
    checkEqual(recent.first?.code ?? "", "cnra", "code recorded")
    checkEqual(recent.last?.query ?? "", "隆", "older entry keeps query")
    ft.clearLookups()
    checkEqual(ft.recentLookups(limit: 10).count, 0, "clearLookups empties history")
}

func testLookupHistoryCap1000() {
    let ft = FreqTracker(dir: makeTempLookupDir())
    for i in 0..<1005 {
        ft.recordLookup(mode: "zh", query: "ㄆ\(i)", char: "批\(i)", code: "p\(i)")
    }
    let total = ft.recentLookups(limit: 2000).count
    checkEqual(total, 1000, "history capped at 1000 rows")
    checkEqual(ft.recentLookups(limit: 1).first?.query ?? "", "ㄆ1004", "cap keeps newest")
}

func testLookupHistoryPersistAcrossReopen() {
    let dir = makeTempLookupDir()
    let ft1 = FreqTracker(dir: dir)
    ft1.recordLookup(mode: "pys", query: "xia4", char: "廈", code: "xsa")
    _ = ft1.recentLookups(limit: 10) // barrier: bgQueue insert landed
    let ft2 = FreqTracker(dir: dir)
    let reopened = ft2.recentLookups(limit: 10)
    checkEqual(reopened.count, 1, "history persists across reopen")
    checkEqual(reopened.first?.char ?? "", "廈", "persisted entry intact")
}

func testCommaCommandLHandRH() {
    let ft = FreqTracker(dir: makeTempLookupDir())
    ft.recordLookup(mode: "to", query: "隆", char: "籠", code: "xlq")
    ft.recordLookup(mode: "zh", query: "ㄒㄩㄣˋ", char: "訊", code: "cnra")
    _ = ft.recentLookups(limit: 10) // barrier

    let engine = InputEngine(cinTable: loadTestCINTable(), freqTracker: ft)
    let mock = MockEngineDelegate()
    engine.delegate = mock

    for c in [",", ",", "l", "h"] { engine.handleLetter(c) }
    engine.handleSpace()
    let joined = mock.commits.joined(separator: "|")
    check(joined.contains("查字歷史"), ",,LH commits history list")
    check(joined.contains("訊 cnra"), ",,LH lists newest entry with code")
    check(joined.contains("←隆"), ",,LH shows same-sound base as query")

    for c in [",", ",", "r", "h"] { engine.handleLetter(c) }
    engine.handleSpace()
    check(mock.toasts.contains("查字歷史已清除"), ",,RH toasts confirmation")
    checkEqual(ft.recentLookups(limit: 10).count, 0, ",,RH empties history")

    for c in [",", ",", "l", "h"] { engine.handleLetter(c) }
    engine.handleSpace()
    check(mock.toasts.contains("查字歷史：空白"), ",,LH on empty history toasts")
}

func testSameSoundSpaceSelectRecordsLookup() {
    // ,,TO step2 用空白鍵選首候選走 _commitText 而非 selectCandidate——回歸：此路徑也要記錄。
    // 依賴 ZhuyinLookup.shared 的 zhuyin_data.json（測試機有裝資料才跑，否則 SKIP）。
    guard let first = ZhuyinLookup.shared.lookup("好").first, !first.chars.isEmpty else {
        print("SKIP testSameSoundSpaceSelectRecordsLookup (無 zhuyin_data)")
        return
    }
    let ft = FreqTracker(dir: makeTempLookupDir())
    let engine = InputEngine(cinTable: loadTestCINTable(), freqTracker: ft)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.switchToMode("to")
    engine.handleLetter("a")   // temp CIN: a → 好/號
    engine.handleSpace()       // step1: 好 成為同音基準字，列出同音候選
    check(engine.isSameSoundMode, "same-sound mode stays on after step 1")
    engine.handleSpace()       // step2: 空白鍵選首候選 → _commitText 路徑
    let recent = ft.recentLookups(limit: 10)
    checkEqual(recent.count, 1, "space-selected homophone recorded")
    checkEqual(recent.first?.mode ?? "", "to", "mode is to")
    checkEqual(recent.first?.query ?? "", "好", "query is base char")
    checkEqual(recent.first?.char ?? "", ZhuyinLookup.shared.sortByFreq(first.chars).first ?? "", "recorded char is first homophone")
    engine.handleEscape()
}

// === 指令分派與 commands.json 容錯 ===

/// 在獨立暫存目錄寫入 commands.json（與可選的 ai-endpoints.json），回傳 (目錄, commands.json 路徑)。
func makeCommandFixture(commands: String, endpoints: String? = nil) -> (dir: String, path: String) {
    let dir = NSTemporaryDirectory() + "yabo-cmd-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let path = dir + "/commands.json"
    try? commands.write(toFile: path, atomically: true, encoding: .utf8)
    if let endpoints {
        try? endpoints.write(toFile: dir + "/ai-endpoints.json", atomically: true, encoding: .utf8)
    }
    return (dir, path)
}

func testPresetKeyUppercaseNormalized() {
    // 大寫存檔的 preset 鍵載入後轉小寫，,,IG 能觸發
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: """
    {"IG": {"type": "preset", "name": "IG 貼文", "prompt": "改寫：{clip}"},
     "AUAU": {"type": "text", "text": "UPPER TEXT"}}
    """)
    CommaCommandRunner.reload(path: fx.path) // after engine init (init reloads real config)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    checkEqual(CommaCommandRunner.resolvePreset("ig")?.key ?? "", "ig", "stored key IG loads as ig")
    checkEqual(CommaCommandRunner.resolvePreset("IG")?.key ?? "", "ig", "uppercase typed token resolves")
    checkEqual(CommaCommandRunner.expandText("auau"), "UPPER TEXT", "uppercase text key loads as auau")

    for c in [",", ",", "I", "G"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.llmPrompts, ["改寫：{clip}"], ",,IG opens the preset prompt")
}

func testFourLetterPresetDispatchesThroughEngine() {
    // E2E：真實 InputEngine 收到 ,,insg（4 碼空碼）時開啟對應的一鍵指令提示窗
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: #"{"insg": {"type": "preset", "name": "IG 貼文", "prompt": "改寫為貼文：{clip}"}}"#)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    for c in [",", ",", "i", "n", "s", "g"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.llmPrompts, ["改寫為貼文：{clip}"], ",,insg opens its 4 letter preset prompt")
    check(AIConfigValidation.presetKeyProblem("insg") == nil, "insg passes the settings-app key rule")
}

func testBuiltinSummaryCommandsDispatch() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let empty = makeCommandFixture(commands: "{}")
    let custom = makeCommandFixture(commands: #"{"sumtw": {"type": "preset", "name": "自訂摘要", "prompt": "CUSTOM {clip}"}}"#)
    CommaCommandRunner.reload(path: empty.path)
    defer {
        CommaCommandRunner.reload()
        try? FileManager.default.removeItem(atPath: empty.dir)
        try? FileManager.default.removeItem(atPath: custom.dir)
    }
    for key in ["sum", "sumtw", "sumus", "sumjp"] {
        mock.reset()
        for c in ",," + key { engine.handleLetter(String(c)) }
        engine.handleSpace()
        let expected = AIConfigValidation.defaultPresets.first(where: { $0.key == key })?.prompt ?? ""
        checkEqual(mock.llmPrompts, [expected], ",,\(key) opens built-in summary prompt without import")
    }
    CommaCommandRunner.reload(path: custom.path)
    mock.reset()
    for c in ",,sumtw" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.llmPrompts, ["CUSTOM {clip}"], "imported summary template overrides the built-in prompt")
}

func testPresetNamedSDoesNotCaptureSP() {
    // preset s 不可吃掉內建模式碼 SP，SP 仍切到速打模式
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: #"{"s": {"type": "preset", "name": "S", "prompt": "改寫：{clip}"}}"#)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    for c in [",", ",", "s", "p"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.llmPrompts, [], ",,SP does not open preset s")
    checkEqual(engine.inputMode, .sp, ",,SP still switches to SP mode")
    check(mock.toasts.contains("速"), ",,SP shows the SP mode label")
}

func testTextNamedTKeepsModeSwitch() {
    // text 條目 t 不可覆蓋 ,,T 的模式切換
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: #"{"t": {"type": "text", "text": "TXT"}}"#)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    engine.switchToMode("s")
    checkEqual(engine.inputMode, .s, "precondition: simplified mode")
    mock.reset()
    for c in [",", ",", "t"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(engine.inputMode, .t, ",,T switches back to traditional mode")
    check(!mock.commits.contains("TXT"), "text entry t does not commit")
    check(mock.toasts.contains("Yabo"), ",,T shows the traditional mode label")
}

func testTextNamedProdExpandsExact() {
    // text 條目 prod 以 pr 開頭，仍以完整名精確展開
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: #"{"prod": {"type": "text", "text": "PRODUCT TEXT"}}"#)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    for c in [",", ",", "p", "r", "o", "d"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.commits, ["PRODUCT TEXT"], ",,PROD expands the full custom name")
    check(!mock.toasts.contains(where: { $0.hasPrefix("無此 preset") }), "pr picker fallback not triggered")
}

func testCustomOverrideRuleIsNarrow() {
    // 自訂 text 條目只讓位給 pr、ai 前綴；保留碼、精確的 pr／ai、x 與 unpin 家族仍先於自訂條目
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    let fx = makeCommandFixture(commands: """
    {"prod": {"type": "text", "text": "PRODUCT TEXT"}, "xs": {"type": "text", "text": "XS TEXT"},
     "xray": {"type": "text", "text": "XRAY TEXT"}, "unpin1": {"type": "text", "text": "UNPIN TEXT"},
     "sp": {"type": "text", "text": "SP TEXT"}, "pr": {"type": "text", "text": "PR TEXT"},
     "ai": {"type": "text", "text": "AI TEXT"}}
    """)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    check(CommaCommandRunner.customOverridesBuiltin("prod"), "text prod overrides the pr prefix")
    check(!CommaCommandRunner.customOverridesBuiltin("xs"), "text xs does not override the x family")
    check(!CommaCommandRunner.customOverridesBuiltin("xray"), "text xray does not override the x family")
    check(!CommaCommandRunner.customOverridesBuiltin("unpin1"), "text unpin1 does not override unpin")
    check(!CommaCommandRunner.customOverridesBuiltin("sp"), "text sp does not override the mode code")
    check(!CommaCommandRunner.customOverridesBuiltin("pr"), "exact pr is never overridden")
    check(!CommaCommandRunner.customOverridesBuiltin("ai"), "exact ai is never overridden")

    // 端到端：,,XRAY 仍由 x 家族回應（語境碼需 2 字母），不展開同名 text 條目。
    // 不以 ,,XS 做端到端：它會讀寫真實的語境設定與 profile 檔，會動到使用者資料。
    for c in [",", ",", "x", "r", "a", "y"] { engine.handleLetter(c) }
    engine.handleSpace()
    check(!mock.commits.contains("XRAY TEXT"), ",,XRAY does not expand text entry xray")
    check(mock.toasts.contains("語境碼需 2 字母"), ",,XRAY is answered by the x family")

    // 端到端：,,AI 仍開 prompt 浮動窗，不展開同名 text 條目
    mock.reset()
    for c in [",", ",", "a", "i"] { engine.handleLetter(c) }
    engine.handleSpace()
    checkEqual(mock.llmPrompts, [""], ",,AI still opens the prompt window")
    check(!mock.commits.contains("AI TEXT"), ",,AI does not expand text entry ai")
}

func testMalformedCommandEntrySkipped() {
    // 一筆缺 type 的條目不影響其他條目，且被列入略過清單
    let fx = makeCommandFixture(commands: """
    {"good1": {"type": "text", "text": "A1"},
     "bad": {"text": "no type here"},
     "good2": {"type": "text", "text": "B2"}}
    """)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    checkEqual(CommaCommandRunner.expandText("good1"), "A1", "entry before the bad one still loads")
    checkEqual(CommaCommandRunner.expandText("good2"), "B2", "entry after the bad one still loads")
    checkEqual(CommaCommandRunner.expandText("bad"), nil, "entry without type is not loaded")
    check(CommaCommandRunner.skippedEntries.contains(where: {
        $0.file == "commands.json" && $0.key == "bad" && $0.reason.contains("type")
    }), "bad key listed as skipped with the missing field")
}

func testMalformedEndpointEntrySkipped() {
    // ai-endpoints.json 同樣逐條容錯
    let fx = makeCommandFixture(commands: "{}",
                                endpoints: #"{"good": {"baseURL": "http://127.0.0.1:1/v1", "model": "m1"}, "bad": 42}"#)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    checkEqual(CommaCommandRunner.endpoints["good"]?.model, "m1", "valid endpoint still loads")
    check(CommaCommandRunner.endpoints["bad"] == nil, "malformed endpoint is dropped")
    check(CommaCommandRunner.skippedEntries.contains(where: {
        $0.file == "ai-endpoints.json" && $0.key == "bad"
    }), "malformed endpoint listed as skipped")
}

func testSkippedFileAndCaseDuplicates() {
    // 整檔不是 JSON 物件 → 空字典並記錄整檔略過；大小寫重複鍵只留小寫那一條
    let whole = makeCommandFixture(commands: "[1, 2]")
    let dup = makeCommandFixture(commands: #"{"Dup": {"type": "text", "text": "UPPER"}, "dup": {"type": "text", "text": "LOWER"}, "": {"type": "text", "text": "EMPTY"}}"#)
    defer {
        CommaCommandRunner.reload()
        try? FileManager.default.removeItem(atPath: whole.dir)
        try? FileManager.default.removeItem(atPath: dup.dir)
    }

    CommaCommandRunner.reload(path: whole.path)
    checkEqual(CommaCommandRunner.commands.count, 0, "non-object commands.json yields no commands")
    check(CommaCommandRunner.skippedEntries.contains(where: { $0.file == "commands.json" && $0.key.isEmpty }),
          "whole-file skip is recorded")

    CommaCommandRunner.reload(path: dup.path)
    checkEqual(CommaCommandRunner.expandText("dup"), "LOWER", "lowercase key wins over case-only duplicate")
    check(CommaCommandRunner.skippedEntries.contains(where: { $0.key == "Dup" }),
          "case-only duplicate is recorded as skipped")
    check(CommaCommandRunner.expandText("") == nil, "empty key is not loaded")
    check(CommaCommandRunner.skippedEntries.contains(where: { $0.reason.contains("鍵為空") }),
          "empty key is recorded as skipped")
}

func testReservedWordsCoverBuiltinsAndModes() {
    // 保留碼清單：內建碼與模式碼不可被自訂條目覆蓋
    for mode in CommaCommandHelp.modeMap.keys {
        check(CommaCommandRunner.reservedCodes.contains(mode), "mode \(mode) is reserved")
    }
    let builtins = ["rs", "lh", "rh", "rl", "pin", "rp", "sg", "fm", "v", "vt", "vs", "va", "tr", "c", "b", "f", "p", "zh", "h", "pys", "pyt", "to"]
    for code in builtins {
        check(CommaCommandRunner.reservedCodes.contains(code), "builtin \(code) is reserved")
    }
    for prefix in ["pr", "ai", "x", "unpin", "tr"] {
        check(CommaCommandRunner.reservedPrefixes.contains(prefix), "prefix \(prefix) is reserved")
    }
    check(CommaCommandRunner.isReservedToken("ai"), "exact ai is a reserved token")
    check(CommaCommandRunner.isReservedToken("tr"), "tr is a reserved token")
    check(AIConfigValidation.isReserved("tr"), "prefs validation reserves tr")
    check(!CommaCommandRunner.isReservedToken("prod"), "prod is not reserved, it only starts with pr")
}

func testBuildCLIArgvSubstitution() {
    // {prompt}、{clip} 代入；樣板沒有 {prompt} 時 prompt 追加在最後
    checkEqual(CommaCommandRunner.buildCLIArgv(template: "/usr/bin/fm respond {prompt}", prompt: "寫一句 hi", clip: "C"),
               ["/usr/bin/fm", "respond", "寫一句 hi"], "{prompt} becomes one argument")
    checkEqual(CommaCommandRunner.buildCLIArgv(template: "tool --clip {clip} {prompt}", prompt: "P Q", clip: "C L"),
               ["tool", "--clip", "C L", "P Q"], "{clip} and {prompt} each stay one argument")
    checkEqual(CommaCommandRunner.buildCLIArgv(template: "tool --flag", prompt: "P", clip: "C"),
               ["tool", "--flag", "P"], "unplaced prompt is appended as the last argument")
    checkEqual(CommaCommandRunner.buildCLIArgv(template: "t {clip} {prompt}", prompt: "{clip}", clip: "{prompt}"),
               ["t", "{prompt}", "{clip}"], "substituted text is not substituted again")
    checkEqual(CommaCommandRunner.buildCLIArgv(template: "   ", prompt: "P", clip: "C"), [],
               "blank template yields no argv")
}

func testCapForPromptLimit() {
    // 上限 8000 字元；剛好等於上限不算截斷；計數以字元而非位元組
    checkEqual(ClipboardProcessor.promptClipLimit, 8000, "prompt clip limit is 8000")
    let short = ClipboardProcessor.capForPrompt("abc", limit: 5)
    checkEqual(short.text, "abc", "short text is kept")
    checkEqual(short.truncated, false, "short text is not truncated")
    let exact = ClipboardProcessor.capForPrompt("abcd", limit: 4)
    checkEqual(exact.text, "abcd", "text exactly at the limit is kept")
    checkEqual(exact.truncated, false, "text exactly at the limit is not truncated")
    let long = ClipboardProcessor.capForPrompt("abcdef", limit: 4)
    checkEqual(long.text, "abcd", "long text is cut at the limit")
    checkEqual(long.truncated, true, "long text reports truncated")
    let cjk = ClipboardProcessor.capForPrompt("一二三四五", limit: 3)
    checkEqual(cjk.text, "一二三", "limit counts characters, not bytes")
    checkEqual(cjk.truncated, true, "CJK text over the limit reports truncated")
}

func testClipboardAutoConvert() {
    // 純判定：只有簡體中文且信心、領先差距都過門檻才轉繁；其餘原樣
    typealias Action = ClipboardProcessor.AutoConvertAction
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .simplifiedChinese, confidence: 1.0, secondConfidence: 0.0),
               Action.simplifiedToTraditional, "zh-Hans high confidence converts")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .simplifiedChinese, confidence: 0.7, secondConfidence: 0.1),
               Action.simplifiedToTraditional, "zh-Hans at threshold converts")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .simplifiedChinese, confidence: 0.69, secondConfidence: 0.0),
               Action.unchanged, "zh-Hans low confidence stays")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .simplifiedChinese, confidence: 0.8, secondConfidence: 0.65),
               Action.unchanged, "zh-Hans narrow margin stays")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .traditionalChinese, confidence: 1.0, secondConfidence: 0.0),
               Action.unchanged, "zh-Hant stays")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .english, confidence: 1.0, secondConfidence: 0.0),
               Action.unchanged, "English stays")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: .japanese, confidence: 1.0, secondConfidence: 0.0),
               Action.unchanged, "Japanese stays")
    checkEqual(ClipboardProcessor.autoConvertAction(dominant: nil, confidence: 0, secondConfidence: 0),
               Action.unchanged, "no dominant stays")
    checkEqual(Action.simplifiedToTraditional.toast, "簡體 → 繁體", "converted toast")
    checkEqual(Action.unchanged.toast, "未轉換", "unchanged toast")

    // 實際 recognizer：簡體轉繁、繁體／英文／混排原樣
    let simp = ClipboardProcessor.autoConvert("今天天气")
    checkEqual(simp.text, "今天天氣", "simplified converts to traditional")
    checkEqual(simp.action, Action.simplifiedToTraditional, "simplified action")
    checkEqual(ClipboardProcessor.autoConvert("天氣真好").text, "天氣真好", "traditional stays")
    checkEqual(ClipboardProcessor.autoConvert("hello world").text, "hello world", "English stays")
    checkEqual(ClipboardProcessor.autoConvert("這個 API response 很慢").text, "這個 API response 很慢", "mixed stays")
}

func testTaiwanTermsConversion() {
    // 詞表有載入（vendored resource；缺檔時 count=0，測試必須 FAIL）
    check(TaiwanTerms.shared.forwardCount > 500, "tw_terms forward table loaded (got \(TaiwanTerms.shared.forwardCount))")
    check(TaiwanTerms.shared.reverseCount > 500, "tw_terms reverse table loaded (got \(TaiwanTerms.shared.reverseCount))")

    // 正向（,,VA / toTraditionalWithTaiwanTerms）：ICU 字形 + 台灣用語詞彙
    let forwardCases: [(input: String, expected: String, name: String)] = [
        ("软件", "軟體", "forward 软件→軟體"),
        ("鼠标", "滑鼠", "forward 鼠标→滑鼠"),
        ("网络", "網路", "forward 网络→網路"),
        ("内存", "記憶體", "forward 内存→記憶體"),
        ("出租车", "計程車", "forward 出租车→計程車"),
        ("美国的士兵", "美國的士兵", "的士兵 not 計程車兵 (美國)"),
        ("xxx国的士兵", "xxx國的士兵", "的士兵 not 計程車兵 (xxx國)"),
        ("的士兵", "的士兵", "的士兵 unchanged"),
        ("計程車兵", "的士兵", "repair 計程車兵→的士兵 (forward)"),
        ("SQL注入攻擊", "SQL隱碼攻擊", "longest match SQL注入攻擊"),
        ("使用SQL注入攻擊和软件", "使用SQL隱碼攻擊和軟體", "mixed sentence"),
    ]
    for c in forwardCases {
        checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms(c.input), c.expected, c.name)
    }
    check(!ClipboardProcessor.toTraditionalWithTaiwanTerms("美国的士兵").contains("計程車兵"),
          "converted 的士兵 must not contain 計程車兵")

    // 反向（,,VS / toSimplifiedWithTaiwanTerms）：台灣用語還原 + 計程車兵→的士兵 + ICU 簡化
    let reverseCases: [(input: String, expected: String, name: String)] = [
        ("軟體", "软件", "reverse 軟體→软件"),
        ("滑鼠", "鼠标", "reverse 滑鼠→鼠标"),
        ("網路", "网络", "reverse 網路→网络"),
        ("記憶體", "内存", "reverse 記憶體→内存"),
        ("計程車", "出租车", "reverse 計程車→出租车"),
        ("計程車兵", "的士兵", "reverse restore 計程車兵→的士兵"),
        ("的士兵", "的士兵", "reverse 的士兵 unchanged"),
    ]
    for c in reverseCases {
        checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms(c.input), c.expected, c.name)
    }

    // 正／反表往返一致（必備詞彙）
    let roundTrip = [
        ("软件", "軟體"), ("鼠标", "滑鼠"), ("网络", "網路"),
        ("内存", "記憶體"), ("出租车", "計程車"),
    ]
    for (simp, tw) in roundTrip {
        checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms(simp), tw, "roundtrip forward \(simp)")
        checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms(tw), simp, "roundtrip reverse \(tw)")
    }

    // ,,VT 保持純字形轉換（不套詞彙、不修復）
    checkEqual(ClipboardProcessor.toTraditional("软件"), "軟件", ",,VT stays glyph-only 软件→軟件")
    checkEqual(ClipboardProcessor.toTraditional("鼠标"), "鼠標", ",,VT stays glyph-only 鼠标→鼠標")
    checkEqual(ClipboardProcessor.toTraditional("美国的士兵"), "美國的士兵", ",,VT 美国的士兵 unchanged")
    // ,,VS 的純字形 helper 仍存在（詞彙在 WithTaiwanTerms）
    checkEqual(ClipboardProcessor.toSimplified("軟體"), "软体", "glyph-only toSimplified stays 軟體→软体")

    // 全管線：NaturalLanguage 判簡體 → ICU → 台灣用語詞表 → 修復（issue #62）
    let full = ClipboardProcessor.autoConvert("软件和鼠标连接网络，内存足够。")
    checkEqual(full.text, "軟體和滑鼠連線網路，記憶體足夠。", "autoConvert full pipeline (連接→連線)")
    checkEqual(full.action, .simplifiedToTraditional, "autoConvert full pipeline action")
    let soldierUS = ClipboardProcessor.autoConvert("美国的士兵")
    checkEqual(soldierUS.text, "美國的士兵", "autoConvert 美国的士兵 not 計程車兵")
    check(!soldierUS.text.contains("計程車兵"), "autoConvert 美国的士兵 no 計程車兵")
    let soldierXXX = ClipboardProcessor.autoConvert("xxx国的士兵")
    checkEqual(soldierXXX.text, "xxx國的士兵", "autoConvert xxx国的士兵 not 計程車兵")
    checkEqual(soldierXXX.text, "xxx國的士兵", "autoConvert xxx国的士兵 keeps ASCII")
    check(!soldierXXX.text.contains("計程車兵"), "autoConvert xxx国的士兵 no 計程車兵")
    let unpushed = ClipboardProcessor.autoConvert("请问这个软件怎么用")
    checkEqual(unpushed.text, "請問這個軟體怎麼用", "autoConvert 簡體 question with 软件")

    // 反向邊界：計程車士兵不是被誤切的「的士兵」；句尾／標點前的計程車要轉換
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("計程車士兵"), "出租车士兵",
               "reverse 計程車士兵 → 出租车士兵")
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("他搭計程車。"), "他搭出租车。",
               "reverse 計程車 before punctuation")
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("計程車兵和計程車兵"), "的士兵和的士兵",
               "reverse multiple 計程車兵 repaired")
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("使用軟體、滑鼠與網路及記憶體"),
               "使用软件、鼠标与网络及内存", "reverse full phrase set")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("搭的士。"), "搭計程車。",
               "forward 的士 before punctuation converts")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("的士司機"), "計程車司機",
               "forward 的士司機 converts")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("的士兵。"), "的士兵。",
               "forward 的士兵 before punctuation stays")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("計程車兵與計程車兵"), "的士兵與的士兵",
               "forward multiple 計程車兵 repaired")
    checkEqual(ClipboardProcessor.autoConvert("這個 API response 很慢").text, "這個 API response 很慢",
               "autoConvert mixed sentence stays unchanged (NL low confidence)")

    // 獨立 review 回歸（#58 全管線／ICU canonical key／的士邊界／計程車兵合法組合）
    let aliasCases: [(String, String)] = [
        ("大众汽车", "福斯汽車"),
        ("汇编语言", "組合語言"),
        ("方便面", "泡麵"),
        ("僵尸进程", "殭屍行程"),
        ("痴呆症", "失智症"),
        ("伪代码", "虛擬碼"),
        ("分布式", "分散式"),
        ("集群", "叢集"),
        ("调制解调器", "數據機"),
        ("复印", "影印"),
        ("后台进程", "背景處理程序"),
    ]
    for (input, expected) in aliasCases {
        checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms(input), expected,
                   "ICU canonical alias \(input)→\(expected)")
    }
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("他的士气很低"), "他的士氣很低",
               "的士 guard: 士氣 not 計程車氣")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("他的士官很严格"), "他的士官很嚴格",
               "的士 guard: 士官 not 計程車官")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("著名的士林夜市"), "著名的士林夜市",
               "的士 guard: 士林 not 計程車林")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("搭的士。"), "搭計程車。",
               "的士 guard allows punctuation boundary")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("的士司機"), "計程車司機",
               "的士 guard allows 司機")
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("計程車兵分兩路"), "出租车兵分两路",
               "repair guard: 計程車兵分兩路 stays 出租车兵分两路")
    checkEqual(ClipboardProcessor.toSimplifiedWithTaiwanTerms("計程車兵力"), "出租车兵力",
               "repair guard: 計程車兵力 stays 出租车兵力")
    checkEqual(ClipboardProcessor.toTraditionalWithTaiwanTerms("出租车兵分两路"), "計程車兵分兩路",
               "repair guard forward: 出租车兵分两路 → 計程車兵分兩路")

    // 長剪貼簿效能 sanity（10k 字級；無明顯卡頓）
    let longSimplified = String(repeating: "使用软件和鼠标连接网络，内存足够。", count: 500)
    let longExpected = String(repeating: "使用軟體和滑鼠連線網路，記憶體足夠。", count: 500)
    let t0 = Date()
    let longForward = ClipboardProcessor.toTraditionalWithTaiwanTerms(longSimplified)
    let longBack = ClipboardProcessor.toSimplifiedWithTaiwanTerms(longForward)
    let elapsed = Date().timeIntervalSince(t0)
    checkEqual(longForward, longExpected, "long clipboard forward conversion")
    checkEqual(longBack, longSimplified, "long clipboard round-trip")
    check(elapsed < 2.0, "long clipboard conversion under 2s (got \(String(format: "%.3f", elapsed))s)")
}

func testEndpointExtraMergesPerKey() {
    // 端點 extra 與 preset extra 逐鍵合併，同鍵以 preset 為準
    let fx = makeCommandFixture(commands: """
    {"ig": {"type": "preset", "prompt": "p",
            "ai": {"endpoint": "ep", "extra": {"reasoning_effort": "high", "thinking": true}}},
     "plain": {"type": "preset", "prompt": "p", "ai": {"endpoint": "ep"}},
     "bare": {"type": "preset", "prompt": "p", "ai": {"endpoint": "ep2"}}}
    """, endpoints: """
    {"ep": {"baseURL": "http://127.0.0.1:1/v1", "model": "m1",
            "extra": {"reasoning_effort": "low", "top_p": 0.9}},
     "ep2": {"baseURL": "http://127.0.0.1:2/v1"}}
    """)
    CommaCommandRunner.reload(path: fx.path)
    defer { CommaCommandRunner.reload(); try? FileManager.default.removeItem(atPath: fx.dir) }

    let igAI = CommaCommandRunner.presets.first(where: { $0.key == "ig" })?.ai
    let both = CommaCommandRunner.effectiveAI(igAI)
    let expected: [String: CommaCommandRunner.JSONValue] = [
        "reasoning_effort": .string("high"), "top_p": .double(0.9), "thinking": .bool(true),
    ]
    checkEqual(both?.extra, expected, "endpoint and preset extra merge per key, preset wins")
    checkEqual(both?.baseURL, "http://127.0.0.1:1/v1", "endpoint baseURL fills the missing field")
    checkEqual(both?.model, "m1", "endpoint model fills the missing field")

    let plainAI = CommaCommandRunner.presets.first(where: { $0.key == "plain" })?.ai
    let endpointOnly: [String: CommaCommandRunner.JSONValue] = [
        "reasoning_effort": .string("low"), "top_p": .double(0.9),
    ]
    checkEqual(CommaCommandRunner.effectiveAI(plainAI)?.extra, endpointOnly,
               "endpoint extra is used when the preset has none")

    let bareAI = CommaCommandRunner.presets.first(where: { $0.key == "bare" })?.ai
    check(CommaCommandRunner.effectiveAI(bareAI)?.extra == nil, "no extra on either layer stays nil")
}

// === AI 設定驗證（AIConfigValidation，設定程式與測試共用）===

func testPresetKeyProblemRules() {
    // 1 至 3 碼與單字母一律拒絕；內建摘要 sum 是唯一 3 碼例外
    for k in ["a", "z", "ab", "ig", "fy", "abc", "sp", "pin", ""] {
        check(AIConfigValidation.presetKeyProblem(k) != nil, "key \"\(k)\" with 1 to 3 letters is rejected")
    }
    check(AIConfigValidation.presetKeyProblem("sum") == nil, "built-in summary key sum is the 3-letter exception")
    // 4 碼以上的小寫字母接受，含 16 碼上限
    for k in ["abcd", "fany", "insg", "abcdefghijklmnop"] {
        check(AIConfigValidation.presetKeyProblem(k) == nil, "key \"\(k)\" with 4 to 16 letters is accepted")
    }
    check(AIConfigValidation.presetKeyProblem("abcdefghijklmnopq") != nil, "17 letters is rejected")
    check(AIConfigValidation.presetKeyProblem("IGPO") != nil, "uppercase key is rejected")
    check(AIConfigValidation.presetKeyProblem("a b cd") != nil, "key with spaces is rejected")
    check(AIConfigValidation.presetKeyProblem("ig99") != nil, "digits are rejected")
    check(AIConfigValidation.presetKeyProblem("prod") != nil, "key with reserved prefix pr is rejected")
    check(AIConfigValidation.presetKeyProblem("aiwr") != nil, "key with reserved prefix ai is rejected")
    check(AIConfigValidation.presetKeyProblem("xray") != nil, "key with reserved prefix x is rejected")
    check(AIConfigValidation.presetKeyProblem("unpinx") != nil, "key with reserved prefix unpin is rejected")
}

func testPresetKeyStatusStates() {
    let cin: Set<String> = ["abcd", "wxyzq"]
    let sc: Set<String> = ["sscd"]
    let others: Set<String> = ["tool"]
    typealias S = AIConfigValidation.CodeStatus
    func st(_ k: String, cin c: Set<String>? = cin, sc s: Set<String> = sc, o: Set<String> = others) -> S {
        AIConfigValidation.presetKeyStatus(k, cinCodes: c, shortcutCodes: s, otherCommandKeys: o)
    }
    checkEqual(st("ab"), S.tooShort, "2 letters is too short")
    checkEqual(st("abc"), S.tooShort, "3 letters is too short")
    checkEqual(st("sum", cin: ["sum"]), S.usable, "built-in summary sum overrides CIN occupancy")
    checkEqual(st("sum", sc: ["sum"]), S.occupiedShortcut, "built-in summary sum still cannot hijack a shortcut")
    checkEqual(st(""), S.tooShort, "empty is too short")
    checkEqual(st("ab-c"), S.invalidCharacters, "hyphen is an invalid character")
    checkEqual(st("abcdefghijklmnopq"), S.tooLong, "17 letters is too long")
    checkEqual(st("prod"), S.reserved, "pr prefix is reserved")
    checkEqual(st("sscd"), S.occupiedShortcut, "a 快捷碼 code is occupied")
    checkEqual(st("tool"), S.occupiedByOtherCommand, "a code used by another command is occupied")
    checkEqual(st("abcd"), S.occupiedCIN, "an exact 字表 code is occupied")
    checkEqual(st("wxyz"), S.occupiedCIN, "a 4 letter prefix of a longer 字表 code is occupied")
    checkEqual(st("fany"), S.usable, "an empty 4 letter code is usable")
    checkEqual(st("fany", cin: nil), S.cannotVerify, "no 字表 gives cannot verify")
    checkEqual(st("sscd", cin: nil), S.occupiedShortcut, "a 快捷碼 conflict is reported without a 字表")
    checkEqual(st("tool", cin: nil), S.occupiedByOtherCommand, "a command conflict is reported without a 字表")
    checkEqual(st("ab", cin: nil), S.tooShort, "format is checked before the 字表")
    check(S.usable.blocksSave == false && S.cannotVerify.blocksSave && S.occupiedCIN.blocksSave,
          "only usable is allowed to save for presets")
    check(S.usable.message(code: "fany", maxLength: 16) == nil, "usable has no message")
    check((S.occupiedCIN.message(code: "abcd", maxLength: 16) ?? "").contains("abcd"),
          "occupied message names the code")
}

func testShortcutCodeStatusStates() {
    let cin: Set<String> = ["abcd", "wxyzq"]
    let cmd: Set<String> = ["fany", "ss"]
    typealias S = AIConfigValidation.CodeStatus
    func st(_ c: String, cin table: Set<String>? = cin, cmd keys: Set<String> = cmd, existing: Bool = false) -> S {
        AIConfigValidation.shortcutCodeStatus(c, cinCodes: table, commandKeys: keys, existingShortcut: existing)
    }
    checkEqual(st("abc"), S.tooShort, "3 letter shortcut is too short")
    checkEqual(st("abcde"), S.usable, "5 letter shortcut is usable on a 5-code table")
    checkEqual(st("abcde", cin: ["abcd", "wxyz"]), S.tooLong, "5 letter shortcut too long on a 4-code table")
    checkEqual(st("ab1d"), S.invalidCharacters, "digit in a shortcut is invalid")
    checkEqual(st("fany"), S.occupiedByOtherCommand, "a code used by a command cannot be a shortcut")
    checkEqual(st("abcd"), S.occupiedCIN, "an exact 字表 code cannot be a shortcut")
    checkEqual(st("wxyz"), S.occupiedCIN, "a prefix of a longer 字表 code cannot be a shortcut")
    checkEqual(st("zzzz", cin: nil), S.cannotVerify, "no 字表 gives cannot verify")
    checkEqual(st("zzzz"), S.usable, "empty 4 letter shortcut is usable")
    checkEqual(st("zzzz", existing: true), S.overridesShortcut, "existing shortcut is an override warning")
    check(!S.overridesShortcut.blocksSave, "override warning does not block the save")
}

func testCrossAreaConflictsBothDirections() {
    typealias S = AIConfigValidation.CodeStatus
    let shortcutCodes: Set<String> = ["auau", "sshk"]
    let commandKeys: Set<String> = ["auau", "ss", "fany"]
    // 快捷碼 → 指令：快捷碼存檔時，同碼的指令擋下（即使快捷碼已存在）
    checkEqual(AIConfigValidation.shortcutCodeStatus("auau", cinCodes: [], commandKeys: commandKeys,
                                                     existingShortcut: true),
               S.occupiedByOtherCommand, "shortcut save refuses a code held by a command")
    // 指令 → 快捷碼：一鍵指令存檔時，同碼的快捷碼擋下
    checkEqual(AIConfigValidation.presetKeyStatus("sshk", cinCodes: [], shortcutCodes: shortcutCodes,
                                                  otherCommandKeys: []),
               S.occupiedShortcut, "preset save refuses a code held by a shortcut")
    // 指令 → 其他指令：一鍵指令與 text／shell 條目同碼
    checkEqual(AIConfigValidation.presetKeyStatus("auau", cinCodes: [], shortcutCodes: [],
                                                  otherCommandKeys: ["auau"]),
               S.occupiedByOtherCommand, "preset save refuses a code held by another command entry")
    // 載入時回報衝突
    checkEqual(AIConfigValidation.crossAreaConflicts(shortcutCodes: shortcutCodes, commandKeys: commandKeys),
               ["auau"], "loading reports the shared code")
    check(AIConfigValidation.crossAreaConflicts(shortcutCodes: ["sshk"], commandKeys: ["fany"]).isEmpty,
          "no shared code means no conflict")
}

func testBundleKeyProblemsD4() {
    let shortcutCodes: Set<String> = ["sshk"]
    let cin: Set<String> = ["abcd"]
    // 合規的匯入：4 碼空碼 preset 加一個 text 條目
    let good: [String: Any] = [
        "insg": ["type": "preset", "name": "IG", "prompt": "x"],
        "prod": ["type": "text", "text": "產品"],
    ]
    checkEqual(AIConfigValidation.bundleKeyProblems(good, cinCodes: cin, shortcutCodes: shortcutCodes),
               [], "D-4: compliant bundle has no problems")
    // 3 碼與字表占用的 preset 鍵要被擋
    let badPreset: [String: Any] = [
        "ig": ["type": "preset", "prompt": "x"],
        "abcd": ["type": "preset", "prompt": "x"],
    ]
    let p1 = AIConfigValidation.bundleKeyProblems(badPreset, cinCodes: cin, shortcutCodes: shortcutCodes)
    checkEqual(p1.count, 2, "D-4: 3-letter and CIN-occupied preset keys are both reported")
    check(p1.contains { $0.hasPrefix("ig：") }, "D-4: reason line names the 3-letter key")
    check(p1.contains { $0.hasPrefix("abcd：") }, "D-4: reason line names the CIN-occupied key")
    // 與快捷碼同碼：preset 與 text 條目都要擋
    let shortcutClash: [String: Any] = [
        "sshk": ["type": "text", "text": "x"],
        "insg": ["type": "preset", "prompt": "x"],
    ]
    let p2 = AIConfigValidation.bundleKeyProblems(shortcutClash, cinCodes: cin, shortcutCodes: ["sshk", "insg"])
    checkEqual(p2.count, 2, "D-4: shortcut clash blocks text and preset entries alike")
    // 字表讀不到：preset 是 cannotVerify，與存檔一致，整包擋下
    checkEqual(AIConfigValidation.bundleKeyProblems(good, cinCodes: nil, shortcutCodes: []).count, 1,
               "D-4: missing CIN blocks preset keys (cannotVerify)")
    // 超過 5 筆只列 5 筆
    var many: [String: Any] = [:]
    for i in 0..<8 { many["x\(i)"] = ["type": "preset", "prompt": "x"] }
    checkEqual(AIConfigValidation.bundleKeyProblems(many, cinCodes: cin, shortcutCodes: []).count, 5,
               "D-4: at most 5 offending keys are reported")
}

func testSuggestionLayerOrderFEAT004() {
    typealias O = SuggestionLayerOrder
    // 舊推導結果必須與加入 suggestLayerOrder 之前相同（六種組合）
    checkEqual(O.legacyOrder(strategy: "general", emojiFirst: true), ["emoji", "word", "domain", "char"], "FEAT-004 legacy general emoji-first")
    checkEqual(O.legacyOrder(strategy: "general", emojiFirst: false), ["word", "domain", "char", "emoji"], "FEAT-004 legacy general emoji-last")
    checkEqual(O.legacyOrder(strategy: "domain", emojiFirst: true), ["emoji", "domain", "word", "char"], "FEAT-004 legacy domain emoji-first")
    checkEqual(O.legacyOrder(strategy: "domain", emojiFirst: false), ["domain", "word", "char", "emoji"], "FEAT-004 legacy domain emoji-last")
    checkEqual(O.legacyOrder(strategy: "char", emojiFirst: true), ["emoji", "char", "word", "domain"], "FEAT-004 legacy char emoji-first")
    checkEqual(O.legacyOrder(strategy: "char", emojiFirst: false), ["char", "word", "domain", "emoji"], "FEAT-004 legacy char emoji-last")
    // 合法性：必須正好是四個層 id 各一次
    check(O.validated(nil) == nil, "FEAT-004 nil saved order is not valid")
    check(O.validated(["word", "domain", "char"]) == nil, "FEAT-004 three layers is not valid")
    check(O.validated(["word", "word", "char", "emoji"]) == nil, "FEAT-004 duplicate layer is not valid")
    check(O.validated(["word", "domain", "char", "bogus"]) == nil, "FEAT-004 unknown layer is not valid")
    // 解析：沒有或不合法時回落舊推導；合法時使用已保存順序
    checkEqual(O.resolve(saved: nil, strategy: "char", emojiFirst: false),
               O.legacyOrder(strategy: "char", emojiFirst: false), "FEAT-004 missing key falls back to legacy")
    checkEqual(O.resolve(saved: ["word", "domain"], strategy: "domain", emojiFirst: true),
               O.legacyOrder(strategy: "domain", emojiFirst: true), "FEAT-004 invalid key falls back to legacy")
    let custom = ["char", "emoji", "domain", "word"]
    checkEqual(O.resolve(saved: custom, strategy: "general", emojiFirst: true), custom,
               "FEAT-004 valid saved order wins, including emoji in the middle")
    // 舊鍵回寫：設定程式寫出的 suggestStrategy／emojiFirst 讓舊版 IM 仍能重現最接近的設定
    let k1 = O.legacyKeys(for: custom)
    checkEqual(k1.strategy, "char", "FEAT-004 legacy strategy is the first non-emoji layer")
    check(k1.emojiFirst == false, "FEAT-004 emoji not first means emojiFirst false")
    let k2 = O.legacyKeys(for: ["emoji", "domain", "word", "char"])
    checkEqual(k2.strategy, "domain", "FEAT-004 domain first")
    check(k2.emojiFirst, "FEAT-004 emoji first means emojiFirst true")
    for (strategy, first) in [("general", true), ("general", false), ("domain", true), ("domain", false), ("char", true), ("char", false)] {
        let back = O.legacyKeys(for: O.legacyOrder(strategy: strategy, emojiFirst: first))
        checkEqual(back.strategy, strategy, "FEAT-004 legacy keys round-trip strategy \(strategy)/\(first)")
        checkEqual(back.emojiFirst, first, "FEAT-004 legacy keys round-trip emojiFirst \(strategy)/\(first)")
    }
}

func testSuggestionLayerMergeFEAT004() {
    typealias O = SuggestionLayerOrder
    let pools: [String: [String]] = [
        "word": ["w1", "w2", "dup", "demoted"],
        "domain": ["d1", "dup"],
        "char": ["c1", "emoji1"],
        "emoji": ["emoji1", "e2"],
    ]
    // 有降權：demoted 不出現；emoji 不過濾
    let keepAll: (String) -> Bool = { $0 != "demoted" }
    // emoji 放中間：word 之前的 domain 先出，emoji 在 word 與 char 之間
    checkEqual(O.merge(order: ["domain", "emoji", "word", "char"], pools: pools, keep: keepAll, limit: 10),
               ["d1", "dup", "emoji1", "e2", "w1", "w2", "c1"],
               "FEAT-004 merge keeps emoji at its layer position and dedupes")
    // emoji 在最後：文字先，emoji 最後，emoji1 只出現在 emoji 位置（不在 char 位置重複）
    checkEqual(O.merge(order: ["word", "domain", "char", "emoji"], pools: pools, keep: keepAll, limit: 10),
               ["w1", "w2", "dup", "d1", "c1", "emoji1", "e2"],
               "FEAT-004 merge with emoji last matches the legacy general order")
    // 上限 10
    let many = (1...12).map { "t\($0)" }
    checkEqual(O.merge(order: ["word"], pools: ["word": many], keep: { _ in true }, limit: 10).count, 10,
               "FEAT-004 merge caps at the limit")
}

func testContextProfileLayerOrderDecodesOldFiles() {
    // 舊語境檔沒有 suggestLayerOrder：必須仍可解碼，且欄位為 nil（沿用舊策略）
    var p = ContextProfile(name: "測試", icon: "x", code: "ab")
    p.suggestLayerOrder = ["char", "emoji", "domain", "word"]
    guard let data = try? JSONEncoder().encode(p),
          var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { check(false, "FEAT-004 profile encodes"); return }
    check((obj["suggestLayerOrder"] as? [String])?.count == 4, "FEAT-004 new profile writes the order")
    let withKey = try? JSONDecoder().decode(ContextProfile.self, from: JSONSerialization.data(withJSONObject: obj))
    checkEqual(withKey?.suggestLayerOrder, ["char", "emoji", "domain", "word"], "FEAT-004 profile round-trips the order")
    obj.removeValue(forKey: "suggestLayerOrder")
    guard let oldData = try? JSONSerialization.data(withJSONObject: obj),
          let old = try? JSONDecoder().decode(ContextProfile.self, from: oldData)
    else { check(false, "FEAT-004 old profile without the key still decodes"); return }
    check(old.suggestLayerOrder == nil, "FEAT-004 old profile has no saved order")
    checkEqual(old.code, "ab", "FEAT-004 old profile keeps its fields")
}

func testDefaultPresetKeysAreEmptyCodes() {
    // 摘要 sum 為 3 碼刻意例外（只在 ,, 命名空間觸發）；其餘 key 為 4 碼以上空碼。
    let keys = AIConfigValidation.defaultPresets.map { $0.key }
    checkEqual(keys.count, 13, "defaultPresets has exactly 13 templates")
    checkEqual(Set(keys).count, keys.count, "default preset keys are unique")
    for k in keys {
        checkEqual(AIConfigValidation.presetKeyStatus(k, cinCodes: [], shortcutCodes: [], otherCommandKeys: []),
                   AIConfigValidation.CodeStatus.usable, "default key \(k) is usable")
    }
    checkEqual(Set(keys).intersection(AIConfigValidation.summaryTemplateKeys),
               AIConfigValidation.summaryTemplateKeys, "all summary templates are importable")
    check(!keys.contains("ig"), "the 2 letter default ig is replaced")
    check(!keys.contains("summ"), "legacy summ is replaced by the sum family")
}

func testEndpointProblemRules() {
    check(AIConfigValidation.endpointProblem(name: "", baseURL: "https://api.example.com/v1") != nil,
          "empty endpoint name is rejected")
    check(AIConfigValidation.endpointProblem(name: "  ", baseURL: "https://api.example.com/v1") != nil,
          "blank endpoint name is rejected")
    check(AIConfigValidation.endpointProblem(name: "x", baseURL: "not a url") != nil, "non-URL base is rejected")
    check(AIConfigValidation.endpointProblem(name: "x", baseURL: "ftp://example.com/v1") != nil,
          "ftp scheme is rejected")
    check(AIConfigValidation.endpointProblem(name: "x", baseURL: "") != nil, "empty base URL is rejected")
    check(AIConfigValidation.endpointProblem(name: "x", baseURL: "https://") != nil, "URL without host is rejected")
    check(AIConfigValidation.endpointProblem(name: "openai-mini", baseURL: "https://api.example.com/v1") == nil,
          "https endpoint is accepted")
    check(AIConfigValidation.endpointProblem(name: "ollama", baseURL: "http://127.0.0.1:11434/v1") == nil,
          "local http endpoint is accepted")
}

func testExtraJSONProblemRules() {
    check(AIConfigValidation.extraJSONProblem("") == nil, "empty extra is valid")
    check(AIConfigValidation.extraJSONProblem(#"{"reasoning_effort":"low"}"#) == nil,
          "object with reasoning_effort is valid")
    check(AIConfigValidation.extraJSONProblem("{}") == nil, "empty object is valid")
    check(AIConfigValidation.extraJSONProblem("[]") != nil, "array is rejected")
    check(AIConfigValidation.extraJSONProblem(#""x""#) != nil, "JSON string is rejected")
    check(AIConfigValidation.extraJSONProblem(#"{"model":"x"}"#) != nil, "model key is rejected")
    check(AIConfigValidation.extraJSONProblem(#"{"messages":[]}"#) != nil, "messages key is rejected")
    check(AIConfigValidation.extraJSONProblem("{") != nil, "broken JSON is rejected")
}

func testSanitizeForExportRemovesPlaintextKeys() {
    let commands: [String: Any] = [
        "ig": ["type": "preset", "name": "IG 貼文", "prompt": "改寫：{clip}",
               "ai": ["mode": "http", "apiKey": "sk-plain-secret",
                      "keyAccount": "endpoint/openai", "baseURL": "https://api.example.com/v1"]],
        "fy": ["type": "preset", "name": "英翻中", "prompt": "翻譯：{clip}"],
        "ss": ["type": "text", "text": "hello"],
    ]
    let result = AIConfigValidation.sanitizeForExport(commands)
    let ai = (result.commands["ig"] as? [String: Any])?["ai"] as? [String: Any]
    check(ai != nil, "ai object survives sanitizing")
    check(ai?["apiKey"] == nil, "plaintext ai.apiKey is removed from the export")
    checkEqual(ai?["keyAccount"] as? String ?? "", "endpoint/openai", "keyAccount reference is kept")
    checkEqual(ai?["baseURL"] as? String ?? "", "https://api.example.com/v1", "other ai fields are kept")
    checkEqual(ai?["mode"] as? String ?? "", "http", "ai mode is kept")
    checkEqual(result.removedPlaintextKeys, 1, "one plaintext key is counted")
    checkEqual((result.commands["fy"] as? [String: Any])?["name"] as? String ?? "", "英翻中",
               "entries without ai are unchanged")
    checkEqual(result.commands.count, 3, "no command entry is dropped")
    let original = ((commands["ig"] as? [String: Any])?["ai"] as? [String: Any])?["apiKey"]
    check(original != nil, "input dictionary is not mutated")
}

func testSanitizeEndpointsRemovesPlaintextKey() {
    let endpoints: [String: Any] = [
        "openai": ["baseURL": "https://api.example.com/v1", "model": "gpt-5-mini",
                   "apiKey": "sk-plain", "keyAccount": "endpoint/openai"],
        "ollama": ["baseURL": "http://127.0.0.1:11434/v1"],
    ]
    let result = AIConfigValidation.sanitizeEndpointsForExport(endpoints)
    let openai = result.endpoints["openai"] as? [String: Any]
    check(openai?["apiKey"] == nil, "endpoint plaintext apiKey is removed")
    checkEqual(openai?["keyAccount"] as? String ?? "", "endpoint/openai", "endpoint keyAccount is kept")
    checkEqual(openai?["model"] as? String ?? "", "gpt-5-mini", "endpoint model is kept")
    checkEqual(result.removedPlaintextKeys, 1, "one endpoint plaintext key is counted")
}

func testBundleProblemRules() {
    let good: [String: Any] = ["version": 1, "commands": ["ig": ["type": "preset"]], "endpoints": [:]]
    check(AIConfigValidation.bundleProblem(good) == nil, "version 1 bundle with object shapes is accepted")
    let v2: [String: Any] = ["version": 2, "commands": [:], "endpoints": [:]]
    check(AIConfigValidation.bundleProblem(v2) != nil, "version 2 bundle is rejected")
    let noVersion: [String: Any] = ["commands": [:], "endpoints": [:]]
    check(AIConfigValidation.bundleProblem(noVersion) != nil, "bundle without version is rejected")
    let badEntry: [String: Any] = ["version": 1, "commands": ["x": "not an object"], "endpoints": [:]]
    check(AIConfigValidation.bundleProblem(badEntry) != nil, "non-object command entry is rejected")
    let badCommands: [String: Any] = ["version": 1, "commands": ["a", "b"], "endpoints": [:]]
    check(AIConfigValidation.bundleProblem(badCommands) != nil, "commands array is rejected")
    let badEndpoint: [String: Any] = ["version": 1, "commands": [:], "endpoints": ["e": 3]]
    check(AIConfigValidation.bundleProblem(badEndpoint) != nil, "non-object endpoint entry is rejected")
    let noEndpoints: [String: Any] = ["version": 1, "commands": [:]]
    check(AIConfigValidation.bundleProblem(noEndpoints) != nil, "bundle without endpoints is rejected")
}

func testShellEntryCountAndDefaultPresets() {
    let commands: [String: Any] = [
        "ss": ["type": "shell", "run": "date"],
        "auau": ["type": "text", "text": "x"],
        "ls2": ["type": "shell", "run": "ls"],
    ]
    checkEqual(AIConfigValidation.shellEntryCount(commands), 2, "two shell entries are counted")
    checkEqual(AIConfigValidation.shellEntryCount([:]), 0, "empty commands have no shell entries")

    let presets = AIConfigValidation.defaultPresets
    checkEqual(presets.count, 13, "defaultPresets has exactly 13 templates")
    let keys = presets.map { $0.key }
    checkEqual(Set(keys).count, keys.count, "default preset keys are unique")
    check(presets.allSatisfy { AIConfigValidation.presetKeyProblem($0.key) == nil },
          "every default preset key passes validation")
    for k in ["sum", "sumtw", "sumus", "sumjp"] {
        check(keys.contains(k), "summary template \(k) is included")
        let prompt = presets.first(where: { $0.key == k })?.prompt ?? ""
        check(prompt.contains("{clip}"), "summary template \(k) uses clipboard")
    }
    let names = Set(presets.map { $0.name })
    check(["英翻中", "中翻英", "日翻中", "找詞釋義", "文言→白話", "公文書體", "摘要（預設）", "摘要（繁體中文）", "摘要（English）", "摘要（日本語）", "IG 貼文", "Threads 短文", "看程式碼"]
          .allSatisfy { names.contains($0) }, "all 13 template names are present")
    let ig = presets.first(where: { $0.name == "IG 貼文" })
    checkEqual(ig?.key ?? "", "insg", "IG template uses the empty 4 letter key insg")
    check((ig?.prompt ?? "").contains("{clip}") && (ig?.prompt ?? "").contains("{input}"),
          "ig prompt has {clip} and {input} placeholders")
}


func testFixedAvoidanceGeometry() {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let size = NSSize(width: 400, height: 32)
    let home = NSPoint(x: 520, y: 12)   // 置中底部家位(窗佔 x 520-920, y 12-44)

    // 1) 無碰撞:游標在螢幕中段,垂直帶不相交 -> 回家位
    let midCaret = NSRect(x: 700, y: 500, width: 2, height: 16)
    checkEqual(FixedAvoidance.resolve(home: home, frameSize: size, caret: midCaret,
                                      mode: "raise", gap: 8, visibleFrame: screen), home,
               "no collision returns home")

    // 2) off 檔:碰撞也不動
    let hitCaret = NSRect(x: 700, y: 10, width: 2, height: 16)  // 行佔 y 10-26,與窗 y 12-44 相交
    checkEqual(FixedAvoidance.resolve(home: home, frameSize: size, caret: hitCaret,
                                      mode: "off", gap: 8, visibleFrame: screen), home,
               "off mode never avoids")

    // 3) raise 碰撞:窗底抬到行頂+gap(行頂=26, +8=34)
    let raised = FixedAvoidance.resolve(home: home, frameSize: size, caret: hitCaret,
                                        mode: "raise", gap: 8, visibleFrame: screen)
    checkEqual(raised?.y ?? -1, 34, "raise lifts panel bottom to caret top + gap")
    checkEqual(raised?.x ?? -1, home.x, "raise keeps home x")

    // 4) 水平不相交不觸發:游標在左緣(x=30),窗置中(x 520-920)——垂直相交但沒蓋到字
    let leftCaret = NSRect(x: 30, y: 10, width: 2, height: 16)
    checkEqual(FixedAvoidance.resolve(home: home, frameSize: size, caret: leftCaret,
                                      mode: "raise", gap: 8, visibleFrame: screen), home,
               "horizontal miss does not trigger")

    // 5) 水平預判 8px:游標在窗右緣外 5px(x=925,窗到920+8=928) -> 觸發
    let nearCaret = NSRect(x: 925, y: 10, width: 2, height: 16)
    let nearHit = FixedAvoidance.resolve(home: home, frameSize: size, caret: nearCaret,
                                         mode: "raise", gap: 8, visibleFrame: screen)
    check(nearHit != nil && nearHit! != home, "8px horizontal anticipation triggers")

    // 6) followCursor 碰撞 -> nil(改走游標定位)
    check(FixedAvoidance.resolve(home: home, frameSize: size, caret: hitCaret,
                                 mode: "followCursor", gap: 8, visibleFrame: screen) == nil,
          "followCursor collision returns nil")
    // followCursor 無碰撞 -> home(不亂跳)
    checkEqual(FixedAvoidance.resolve(home: home, frameSize: size, caret: midCaret,
                                      mode: "followCursor", gap: 8, visibleFrame: screen), home,
               "followCursor no-collision stays home")

    // 7) 頂端 clamp:游標行已接近螢幕頂,抬升不能溢出 visibleFrame
    let topCaret = NSRect(x: 700, y: 880, width: 2, height: 16)  // 行頂 896,+8=904 > 900-32=868
    // 構造碰撞:家位本不相交,此案例直接驗 clamp 數學——把家位放到會相交的高處
    let highHome = NSPoint(x: 520, y: 878)
    let clamped = FixedAvoidance.resolve(home: highHome, frameSize: size, caret: topCaret,
                                         mode: "raise", gap: 8, visibleFrame: screen)
    checkEqual(clamped?.y ?? -1, 868, "raise clamps at visibleFrame top")
}

func testAIConfigReservedCopyMatchesRunner() {
    checkEqual(AIConfigValidation.reservedCodes, CommaCommandRunner.reservedCodes,
               "AIConfigValidation reserved codes match CommaCommandRunner")
    checkEqual(AIConfigValidation.reservedPrefixes, CommaCommandRunner.reservedPrefixes,
               "AIConfigValidation reserved prefixes match CommaCommandRunner")
}

func testTranslationSupport() {
    checkEqual(TranslationSupport.normalizeLanguageTag("zh-TW"), "zh-Hant", "zh-TW normalizes to zh-Hant")
    checkEqual(TranslationSupport.normalizeLanguageTag("zh-CN"), "zh-Hans", "zh-CN normalizes to zh-Hans")
    checkEqual(TranslationSupport.normalizeLanguageTag("zh-HK"), "zh-Hant", "zh-HK normalizes to zh-Hant")
    checkEqual(TranslationSupport.normalizeLanguageTag("zh-SG"), "zh-Hans", "zh-SG normalizes to zh-Hans")
    check(TranslationSupport.normalizeLanguageTag("zh") == nil, "bare zh is rejected")
    check(TranslationSupport.normalizeLanguageTag("en") == "en", "en tag preserved")
    checkEqual(TranslationSupport.normalizeLanguageTag("ja-JP"), "ja-JP", "region tag accepted")
    checkEqual(TranslationSupport.normalizeLanguageTag("en-gb"), "en-GB", "region casing canonicalized")
    checkEqual(TranslationSupport.normalizeLanguageTag("sr-latn"), "sr-Latn", "script casing canonicalized")
    check(TranslationSupport.normalizeLanguageTag("h1") == nil, "digit in primary language rejected")
    check(TranslationSupport.normalizeLanguageTag("ab-c") == nil, "one-letter subtag rejected")
    check(TranslationSupport.normalizeLanguageTag("--bad") == nil, "leading hyphen rejected")
    checkEqual(TranslationSupport.normalizedTarget(nil), "zh-Hant", "default translation target")
    checkEqual(TranslationSupport.normalizedTarget("en"), "en", "valid target preserved")
    checkEqual(TranslationSupport.normalizedTarget("zh-CN"), "zh-Hans", "target aliases canonicalized")
    checkEqual(TranslationSupport.normalizedTarget("bogus"), "zh-Hant", "invalid target falls back")
    check(TranslationSupport.validateTranslatableText("你好 world"), "letters are translatable")
    check(!TranslationSupport.validateTranslatableText("123。!"), "digits/punctuation are rejected")
    checkEqual(TranslationSupport.clipboardTranslationInput(text: "你好", hasImage: true),
               .text("你好"), "clipboard text has priority over an image")
    checkEqual(TranslationSupport.clipboardTranslationInput(text: " \n\t", hasImage: true),
               .image, "whitespace-only text still uses image OCR fallback")
    checkEqual(TranslationSupport.clipboardTranslationInput(text: nil, hasImage: true),
               .image, "image-only clipboard selects OCR fallback")
    checkEqual(TranslationSupport.clipboardTranslationInput(text: nil, hasImage: false),
               .empty, "empty clipboard without image stays empty")
    check(TranslationSupport.lengthError(for: String(repeating: "字", count: 1500)) == nil,
          "exact max length accepted")
    checkEqual(TranslationSupport.lengthError(for: String(repeating: "字", count: 1501)),
               .tooLong(actual: 1501, limit: 1500), "over max length reports exact counts")

    if case .success(let r) = TranslationSupport.detectSource("今天天氣很好，我們去公園散步。") {
        checkEqual(r.source, "zh-Hant", "detect traditional Chinese")
    } else { check(false, "detect traditional Chinese failed") }
    if case .success(let r) = TranslationSupport.detectSource("今天天气很好，我们去公园散步。") {
        checkEqual(r.source, "zh-Hans", "detect simplified Chinese")
    } else { check(false, "detect simplified Chinese failed") }
    if case .success(let r) = TranslationSupport.detectSource("The weather is nice today, and we went for a walk in the park.") {
        checkEqual(r.source, "en", "detect English")
    } else { check(false, "detect English failed") }
    if case .failure(let e) = TranslationSupport.detectSource("Hello world") {
        checkEqual(e, .ambiguousSource, "short English is ambiguous")
    } else { check(false, "short English should be ambiguous") }
    if case .failure(let e) = TranslationSupport.detectSource("這個 API response 很慢") {
        checkEqual(e, .ambiguousSource, "mixed text is ambiguous")
    } else { check(false, "mixed text should be ambiguous") }

    check(TranslationSupport.responseMatchesTarget("zh-Hant-TW", "zh-Hant"), "zh-Hant region suffix matches")
    check(TranslationSupport.responseMatchesTarget("en-US", "en"), "en region suffix matches")
    check(!TranslationSupport.responseMatchesTarget("ja", "en"), "different target does not match")
    checkEqual(TranslationError.notInstalled(from: "zh-Hant", to: "ja").toastMessage,
               "翻譯語言包未安裝：繁體中文 → 日本語（請至系統設定下載）", "not-installed toast wording")
    checkEqual(TranslationSupport.commandTarget(for: "en"), "en", "inline en target")
    checkEqual(TranslationSupport.commandTarget(for: "US"), "en", "inline us alias targets English")
    checkEqual(TranslationSupport.commandTarget(for: "tw"), "zh-Hant", "inline tw target")
    checkEqual(TranslationSupport.commandTarget(for: "cn"), "zh-Hans", "inline cn target")
    checkEqual(TranslationSupport.commandTarget(for: "jp"), "ja", "inline jp target")
    check(TranslationSupport.commandTarget(for: "zz") == nil, "unknown inline target is rejected")
    check(TranslationSupport.commandTarget(for: "") == nil, "empty inline target is rejected")

    // 自定義別名：正規化、JSON 解碼／編碼與覆蓋順序
    checkEqual(TranslationSupport.normalizedAlias("HK"), "hk", "custom alias lowercased")
    check(TranslationSupport.normalizedAlias("") == nil, "empty custom alias rejected")
    check(TranslationSupport.normalizedAlias("h1") == nil, "digit in custom alias rejected")
    let customJSON = #"{"hk":"zh-Hant","ru":"ru","ENG":"en"}"#
    let decodedCustom = TranslationSupport.decodeCustomCommands(customJSON)
    checkEqual(decodedCustom.commands["hk"], "zh-Hant", "custom hk decoded")
    checkEqual(decodedCustom.commands["eng"], "en", "custom uppercase alias lowercased on decode")
    checkEqual(decodedCustom.commands["ru"], "ru", "custom BCP-47 tag kept")
    checkEqual(TranslationSupport.decodeCustomCommands(#"{"eng":"EN"}"#).commands["eng"], "en",
               "custom curated target case canonicalized")
    checkEqual(TranslationSupport.commandTarget(for: "hk", customCommands: customJSON),
               "zh-Hant", "custom alias resolves")
    checkEqual(TranslationSupport.commandTarget(for: "ru", customCommands: customJSON),
               "ru", "custom non-curated target resolves")
    checkEqual(TranslationSupport.commandTarget(for: "en", customCommands: #"{"en":"ja"}"#),
               "ja", "custom alias overrides built-in alias")
    let encodedCustom = TranslationSupport.encodeCustomCommands(decodedCustom.commands)
    checkEqual(TranslationSupport.decodeCustomCommands(encodedCustom).commands,
               ["hk": "zh-Hant", "ru": "ru", "eng": "en"], "custom commands encode/decode round-trip")
    let invalidCustom = TranslationSupport.decodeCustomCommands(#"{"bad-key":"en","x":"not valid!"}"#)
    check(invalidCustom.commands.isEmpty && invalidCustom.problems.count == 2,
          "invalid aliases and targets are reported")
    let dupCustom = TranslationSupport.decodeCustomCommands(#"{"hk":"zh-Hant","hK":"en"}"#)
    check(dupCustom.problems.contains(where: { $0.contains("重複") }),
          "case-insensitive duplicate custom aliases are reported")
    check(TranslationSupport.sameLanguage("en", "en-US"), "region suffix same language")
    check(TranslationSupport.sameLanguage("zh-Hant", "zh-Hant-TW"), "Chinese region suffix same script")
    check(TranslationSupport.sameLanguage("zh-Hant", "zh-HK"), "zh-HK treated as Traditional Chinese")
    check(!TranslationSupport.sameLanguage("zh-Hant", "zh-Hans"), "Traditional vs Simplified are different")
    check(!TranslationSupport.sameLanguage("sr-Latn", "sr-Cyrl"), "different scripts are not same language")
}

func testClipboardDeliveryPolicy() {
    let ok = ClipboardDeliveryPolicy.decide(
        sourceLength: 20, elapsed: 0.3, clipboardUnchanged: true,
        focusUnchanged: true, composing: false, selectionUnchanged: true)
    checkEqual(ok, .autoPaste, "short fast result auto-pastes")
    let atLimit = ClipboardDeliveryPolicy.decide(
        sourceLength: ClipboardDeliveryPolicy.autoPasteMaxCharacters,
        elapsed: ClipboardDeliveryPolicy.autoPasteMaxLatency,
        clipboardUnchanged: true, focusUnchanged: true,
        composing: false, selectionUnchanged: true)
    checkEqual(atLimit, .autoPaste, "at threshold still auto-pastes")

    let clipboardChanged = ClipboardDeliveryPolicy.decide(
        sourceLength: 10, elapsed: 0.1, clipboardUnchanged: false,
        focusUnchanged: false, composing: true, selectionUnchanged: false)
    checkEqual(clipboardChanged, .clipboardOnly(.clipboardChanged),
               "clipboardChanged takes priority and preserves newer clipboard")

    let focusChanged = ClipboardDeliveryPolicy.decide(
        sourceLength: 10, elapsed: 0.1, clipboardUnchanged: true,
        focusUnchanged: false, composing: false, selectionUnchanged: false)
    checkEqual(focusChanged, .clipboardOnly(.focusChanged), "focus change uses clipboard fallback")

    let composing = ClipboardDeliveryPolicy.decide(
        sourceLength: 10, elapsed: 0.1, clipboardUnchanged: true,
        focusUnchanged: true, composing: true, selectionUnchanged: true)
    checkEqual(composing, .clipboardOnly(.composing), "composing uses clipboard fallback")

    let selectionChanged = ClipboardDeliveryPolicy.decide(
        sourceLength: 10, elapsed: 0.1, clipboardUnchanged: true,
        focusUnchanged: true, composing: false, selectionUnchanged: false)
    checkEqual(selectionChanged, .clipboardOnly(.selectionChanged), "cursor/selection change uses clipboard fallback")

    let longText = ClipboardDeliveryPolicy.decide(
        sourceLength: ClipboardDeliveryPolicy.autoPasteMaxCharacters + 1,
        elapsed: 0.1, clipboardUnchanged: true, focusUnchanged: true,
        composing: false, selectionUnchanged: true)
    checkEqual(longText, .clipboardOnly(.longText), "long text never auto-pastes")

    let slow = ClipboardDeliveryPolicy.decide(
        sourceLength: 10, elapsed: ClipboardDeliveryPolicy.autoPasteMaxLatency + 0.01,
        clipboardUnchanged: true, focusUnchanged: true,
        composing: false, selectionUnchanged: true)
    checkEqual(slow, .clipboardOnly(.slow), "slow result never auto-pastes")
}

func testTranslationChunking() {
    checkEqual(TranslationSupport.splitIntoChunks("你好世界"), ["你好世界"],
               "short text stays one chunk")
    checkEqual(TranslationSupport.splitIntoChunks("abc", limit: 0), ["abc"],
               "non-positive limit falls back to whole text")
    check(TranslationSupport.splitIntoChunks("").joined().isEmpty, "empty text chunking is safe")

    let long = String(repeating: "這是一段很長的中文句子。", count: 60)
    let chunks = TranslationSupport.splitIntoChunks(long, limit: 100)
    check(chunks.count > 1, "long text splits into multiple chunks")
    check(chunks.allSatisfy { $0.count <= 100 }, "every chunk respects character limit")
    checkEqual(chunks.joined(), long, "chunks preserve original text order and content")

    let paragraphs = "第一段文字。\n第二段文字。\n第三段文字，內容比較長比較長比較長。"
    let pchunks = TranslationSupport.splitIntoChunks(paragraphs, limit: 16)
    check(pchunks.count > 1, "paragraph text splits")
    check(pchunks.allSatisfy { $0.count <= 16 }, "paragraph chunks respect limit")
    checkEqual(pchunks.joined(), paragraphs, "paragraph chunks reconstruct exactly")
    check(pchunks.first?.hasSuffix("\n") == true, "prefers newline boundary when available")

    let emoji = String(repeating: "👨‍👩‍👧‍👦", count: 30)
    let echunks = TranslationSupport.splitIntoChunks(emoji, limit: 5)
    checkEqual(echunks.joined(), emoji, "chunking preserves grapheme clusters")
    check(echunks.allSatisfy { $0.count <= 5 }, "emoji chunks respect character limit")

    let maxText = String(repeating: "字", count: TranslationSupport.maxTextLength)
    let maxChunks = TranslationSupport.splitIntoChunks(maxText)
    checkEqual(maxChunks.count, 4, "uniform 1500-char max text uses four default chunks")
    check(maxChunks.allSatisfy { $0.count <= TranslationSupport.chunkCharacterLimit },
          "default chunks respect limit")
    checkEqual(maxChunks.joined(), maxText, "default chunking reconstructs max text")

    let boundaryText = String(repeating: "字", count: 199) + "\n"
        + String(repeating: "字", count: 399) + "\n"
        + String(repeating: "字", count: 199) + "\n"
        + String(repeating: "字", count: 399) + "\n"
        + String(repeating: "字", count: 300)
    checkEqual(boundaryText.count, 1500, "boundary fixture is max length")
    let boundaryChunks = TranslationSupport.splitIntoChunks(boundaryText)
    check(boundaryChunks.count >= 4, "boundary-heavy text exercises multiple chunks")
    check(boundaryChunks.allSatisfy { $0.count <= TranslationSupport.chunkCharacterLimit },
          "boundary-heavy chunks respect limit")
    checkEqual(boundaryChunks.joined(), boundaryText, "boundary-heavy chunks reconstruct exactly")
}

func testTranslationTargetPref() {
    let prev = YabomishPrefs.defaults.object(forKey: "translationTargetLanguage")
    defer {
        if let prev = prev as? String {
            YabomishPrefs.translationTargetLanguage = prev
        } else {
            YabomishPrefs.defaults.removeObject(forKey: "translationTargetLanguage")
            YabomishPrefs.postPrefsChanged()
        }
    }
    YabomishPrefs.translationTargetLanguage = "en"
    checkEqual(YabomishPrefs.translationTargetLanguage, "en", "translation target round-trip")
    YabomishPrefs.translationTargetLanguage = "zh-CN"
    checkEqual(YabomishPrefs.translationTargetLanguage, "zh-Hans", "translation target alias normalized")
    YabomishPrefs.translationTargetLanguage = "not-a-language"
    checkEqual(YabomishPrefs.translationTargetLanguage, "zh-Hant", "invalid translation target falls back")
}

func testTranslationCommand() {
    let prev = YabomishPrefs.defaults.object(forKey: "translationTargetLanguage")
    let prevCustom = YabomishPrefs.defaults.object(forKey: "translationCustomCommands")
    defer {
        if let prev = prev as? String {
            YabomishPrefs.translationTargetLanguage = prev
        } else {
            YabomishPrefs.defaults.removeObject(forKey: "translationTargetLanguage")
            YabomishPrefs.postPrefsChanged()
        }
        if let prevCustom = prevCustom as? String {
            YabomishPrefs.translationCustomCommands = prevCustom
        } else {
            YabomishPrefs.translationCustomCommands = ""
        }
    }
    YabomishPrefs.translationTargetLanguage = "ja"
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.handleLetter(",")
    engine.handleLetter(",")
    engine.handleLetter("t")
    engine.handleLetter("r")
    checkEqual(engine.composing, ",,tr", "TR command collects")
    engine.handleSpace()
    check(engine.composing.isEmpty, "TR command clears composing")
    checkEqual(mock.translationTargets, ["ja"], "TR forwards configured target")
    check(mock.toasts.isEmpty, "TR dispatch does not fall through to unknown command")

    mock.reset()
    for c in ",,tren" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["en"], ",,TRen overrides configured target")
    mock.reset()
    for c in ",,trus" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["en"], ",,TRus maps to English")
    mock.reset()
    for c in ",,trtw" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["zh-Hant"], ",,TRtw maps to traditional Chinese")
    mock.reset()
    for c in ",,trcn" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["zh-Hans"], ",,TRcn maps to simplified Chinese")
    mock.reset()
    for c in ",,trzz" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    check(mock.translationTargets.isEmpty, "unknown target does not dispatch translation")
    check(mock.toasts.last?.contains("未知翻譯目標") == true, "unknown target shows toast")
    mock.reset()

    YabomishPrefs.translationCustomCommands = #"{"hk":"zh-Hant","ru":"ru","en":"ja"}"#
    for c in ",,trhk" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["zh-Hant"], "custom ,,TRhk dispatches configured target")
    mock.reset()
    for c in ",,trru" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["ru"], "custom ,,TRru dispatches non-curated target")
    mock.reset()
    for c in ",,tren" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    checkEqual(mock.translationTargets, ["ja"], "custom alias overrides built-in en")
    mock.reset()
    YabomishPrefs.translationCustomCommands = ""
    for c in ",,trhk" { engine.handleLetter(String(c)) }
    engine.handleSpace()
    check(mock.translationTargets.isEmpty, "removed custom alias falls back to unknown")
    mock.reset()

    engine.handleLetter(",")
    engine.handleLetter(",")
    engine.handleLetter("t")
    engine.handleLetter("r")
    engine.handleEscape()
    check(engine.composing.isEmpty, "escape cancels TR command")
    checkEqual(mock.translationTargets.count, 0, "cancelled TR does not dispatch")

    engine.handleLetter(",")
    engine.handleLetter(",")
    engine.handleLetter("t")
    engine.handleSpace()
    checkEqual(engine.inputMode, .t, ",,t mode command still dispatches")
}

func testClipboardOCRAssembly() {
    let fragments: [(text: String, boundingBox: CGRect)] = [
        ("world", CGRect(x: 0.50, y: 0.70, width: 0.20, height: 0.05)),
        ("Hello", CGRect(x: 0.10, y: 0.705, width: 0.20, height: 0.05)),
        ("second line", CGRect(x: 0.10, y: 0.40, width: 0.30, height: 0.05)),
        ("   ", CGRect(x: 0.10, y: 0.20, width: 0.10, height: 0.05)),
    ]
    checkEqual(ClipboardOCR.assembleText(fragments), "Hello world\nsecond line",
               "OCR fragments sort top-to-bottom, left-to-right and drop blanks")
    checkEqual(ClipboardOCR.assembleText([]), "", "empty OCR fragments produce empty text")
    check(ClipboardOCR.defaultRecognitionLanguages.contains("zh-Hans"),
          "OCR includes Simplified Chinese recognition")

    let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    let png = Data(base64Encoded: pngBase64)
    check(png != nil, "1x1 PNG fixture decodes")
    if let png, let image = ClipboardProcessor.decodeImageData(png) {
        checkEqual(image.width, 1, "decoded PNG width")
        checkEqual(image.height, 1, "decoded PNG height")
    } else {
        check(false, "1x1 PNG decoded to CGImage")
    }
    check(ClipboardProcessor.decodeImageData(Data()) == nil, "invalid image data returns nil")
}

func testClipboardOCRImageFallback() {
    let pb = NSPasteboard.general
    let saved: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
        var data: [NSPasteboard.PasteboardType: Data] = [:]
        for type in item.types where !type.rawValue.contains("promised-") {
            if let d = item.data(forType: type) { data[type] = d }
        }
        return data
    }
    defer {
        pb.clearContents()
        if !saved.isEmpty {
            let items = saved.map { savedData -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (type, data) in savedData { item.setData(data, forType: type) }
                return item
            }
            pb.writeObjects(items)
        }
    }

    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    let pngType = NSPasteboard.PasteboardType(rawValue: "public.png")
    pb.clearContents()
    pb.setData(png, forType: pngType)
    check(ClipboardProcessor.hasImage(), "image-only pasteboard is detected")
    check(ClipboardProcessor.clipboardImage() != nil, "image-only pasteboard decodes")
    check(ClipboardProcessor.plainText() == nil, "image-only pasteboard has no plain text for ,,TR")

    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    for ch in [",", ",", "v", "a"] { engine.handleLetter(ch) }
    engine.handleSpace()
    checkEqual(mock.ocrRequests, 1, ",,VA image-only clipboard routes to OCR")
    check(mock.pastedTexts.isEmpty, "image OCR fallback does not paste synchronously")

    pb.clearContents()
    pb.setString("软件和鼠标", forType: .string)
    pb.setData(png, forType: pngType)
    for ch in [",", ",", "v", "a"] { engine.handleLetter(ch) }
    engine.handleSpace()
    checkEqual(mock.ocrRequests, 1, ",,VA text wins when text and image coexist")
    checkEqual(mock.pastedTexts.last, "軟體和滑鼠", ",,VA text conversion still runs")
}

// Run all tests
print("Running YabomishIM tests...")
testHarness()
testMockDelegateRecords()
testMockDelegateReset()
testMockDelegateMultipleCalls()
testRealEngineInit()
testRealToggleEnglish()
testRealComposing()
testRealBackspace()
testRealEscape()
testRealModeSwitch()
testRealCommaCommand()
testAFMQuickToggleCommand()
testCommaCommandTextExpand()
testHermesEndpointLoopbackOnly()
testHermesReplyParsing()
testCommaCommandHermesDecode()
testRealEnterCommitsRaw()
testRealZhuyinModeSwitch()
testCINTableLoadAndLookup()
testCINTableReverseLookup()
testCINTableWildcard()
testCINTableHasPrefix()
testCINTableValidNextKeys()
testFreqTrackerRecordAndSort()
testFreqTrackerBigramBoost()
testFreqTrackerImmediateCacheSort()
testFreqTrackerResetNoResurrect()
testRankerModeFiltering()
testIntegrationTypeAndCommit()
testIntegrationTypeMultiChar()
testIntegrationBackspaceAndRetype()
testSingleCodeSpaceDirectCommit()
testIntegrationEscapeCancels()
testIntegrationEnterCommitsRawCode()
testIntegrationDigitSelect()
testIntegrationCommaCommandMode()
testIntegrationQuotePassthrough()
testIntegrationSequentialCommits()

testSnippetOverflowCommitsExpansion()
testSnippetAutoCommitSendsExpansion()
testLookupHistoryRecordOrderAndClear()
testLookupHistoryCap1000()
testLookupHistoryPersistAcrossReopen()
testCommaCommandLHandRH()
testSameSoundSpaceSelectRecordsLookup()
testPresetKeyUppercaseNormalized()
testPresetNamedSDoesNotCaptureSP()
testTextNamedTKeepsModeSwitch()
testTextNamedProdExpandsExact()
testCustomOverrideRuleIsNarrow()
testMalformedCommandEntrySkipped()
testMalformedEndpointEntrySkipped()
testSkippedFileAndCaseDuplicates()
testReservedWordsCoverBuiltinsAndModes()
testBuildCLIArgvSubstitution()
testCapForPromptLimit()
testClipboardAutoConvert()
testTaiwanTermsConversion()
testTranslationSupport()
testClipboardDeliveryPolicy()
testTranslationChunking()
testSoundEffectPolicy()
testSoundAssets()
testTranslationTargetPref()
testTranslationCommand()
testClipboardOCRAssembly()
testClipboardOCRImageFallback()
testEndpointExtraMergesPerKey()
testPresetKeyProblemRules()
testEndpointProblemRules()
testExtraJSONProblemRules()
testSanitizeForExportRemovesPlaintextKeys()
testSanitizeEndpointsRemovesPlaintextKey()
testBundleProblemRules()
testShellEntryCountAndDefaultPresets()
testAIConfigReservedCopyMatchesRunner()
testFixedAvoidanceGeometry()
testPresetKeyStatusStates()
testShortcutCodeStatusStates()
testCrossAreaConflictsBothDirections()
testBundleKeyProblemsD4()
testSuggestionLayerOrderFEAT004()
testSuggestionLayerMergeFEAT004()
testContextProfileLayerOrderDecodesOldFiles()
testDefaultPresetKeysAreEmptyCodes()
testFourLetterPresetDispatchesThroughEngine()
testBuiltinSummaryCommandsDispatch()
testDataDownloaderBackoff()
testNeedsDownloadTruthTable()
testGlobalEnglishModeRecordsAndReads()
testAFMLanguage()
testAFMLanguagePOC()
testComposingCodeDisplay()
testComposingCodeCasePref()
testEnglishCaseHint()
testModeHintChannel()
testModeSwitchHandoff()
testModeIndicatorPolicy()
testSeparateDisplayTimeouts()
testAFMTriggersWithoutSuggestion()
testWikiWordNgramLiveBin()
testEnglishTrieBundledWordList()

func testComposingCodeDisplay() {
    checkEqual(ComposingCodeDisplay.normalizedPref("lower"), "lower", "lower pref preserved")
    checkEqual(ComposingCodeDisplay.normalizedPref("upper"), "upper", "upper pref preserved")
    checkEqual(ComposingCodeDisplay.normalizedPref("bogus"), "lower", "invalid pref falls back lower")
    checkEqual(ComposingCodeDisplay.display("abc", pref: "lower"), "abc", "lower keeps code lowercase")
    checkEqual(ComposingCodeDisplay.display("abc", pref: "upper"), "ABC", "upper transforms CIN code")
    checkEqual(ComposingCodeDisplay.display("ab*", pref: "upper"), "AB*", "upper keeps wildcard")
    checkEqual(ComposingCodeDisplay.display("hao3", pref: "upper"), "HAO3", "upper transforms pinyin tone code")
    checkEqual(ComposingCodeDisplay.display("", pref: "upper"), "", "empty unchanged")
    checkEqual(ComposingCodeDisplay.display(",,afm", pref: "upper"), ",,afm", "comma command remains unchanged")
    checkEqual(ComposingCodeDisplay.display("PIN:abc", pref: "upper"), "PIN:abc", "pin label remains unchanged")
    checkEqual(ComposingCodeDisplay.display("abc[ㄅ]", pref: "upper"), "abc[ㄅ]", "mixed same-sound text remains unchanged")
    checkEqual(ComposingCodeDisplay.display("ㄅㄆ", pref: "upper"), "ㄅㄆ", "zhuyin remains unchanged")
}

func testComposingCodeCasePref() {
    let prev = YabomishPrefs.defaults.object(forKey: "composingCodeCase")
    defer {
        if let prev = prev as? String { YabomishPrefs.composingCodeCase = prev }
        else { YabomishPrefs.composingCodeCase = "lower" }
    }
    YabomishPrefs.composingCodeCase = "upper"
    checkEqual(YabomishPrefs.composingCodeCase, "upper", "composingCodeCase upper round-trip")
    YabomishPrefs.composingCodeCase = "invalid"
    checkEqual(YabomishPrefs.composingCodeCase, "lower", "composingCodeCase invalid falls back lower")
}

func testEnglishCaseHint() {
    checkEqual(EnglishCaseHint.label(capsLockOn: true), "ABC", "caps lock on label ABC")
    checkEqual(EnglishCaseHint.label(capsLockOn: false), "abc", "caps lock off label abc")
    check(EnglishCaseHint.shouldEmit(previousCapsLockOn: false, capsLockOn: true,
                                     isEnglishMode: true, capsLockToggles: false),
          "English caps off->on emits")
    check(!EnglishCaseHint.shouldEmit(previousCapsLockOn: true, capsLockOn: true,
                                      isEnglishMode: true, capsLockToggles: false),
          "duplicate caps state does not emit")
    check(EnglishCaseHint.shouldEmit(previousCapsLockOn: nil, capsLockOn: true,
                                     isEnglishMode: true, capsLockToggles: false),
          "first observed caps event emits")
    check(!EnglishCaseHint.shouldEmit(previousCapsLockOn: false, capsLockOn: true,
                                      isEnglishMode: false, capsLockToggles: false),
          "Chinese mode emits no case hint")
    check(!EnglishCaseHint.shouldEmit(previousCapsLockOn: false, capsLockOn: true,
                                      isEnglishMode: true, capsLockToggles: true),
          "Caps-as-toggle emits no case hint")
}

func testModeHintChannel() {
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.setEnglishMode(true)
    checkEqual(mock.modeHints, ["A"], "English mode switch routes to mode-hint channel")
    engine.setEnglishMode(false)
    checkEqual(mock.modeHints, ["A", "Yabo"], "Chinese mode switch routes to mode-hint channel")
    mock.reset()
    engine.switchToMode("sp")
    checkEqual(mock.modeHints, ["速"], "switchToMode routes to mode-hint channel")
    checkEqual(mock.toasts, ["速"], "mock compatibility records mode hint toast too")
    mock.reset()
    engine.handleLetter(","); engine.handleLetter(",")
    engine.handleLetter("t"); engine.handleLetter("o"); engine.handleSpace()
    checkEqual(mock.modeHints, ["同音字模式：打碼送字後列同音字"],
               ",,TO entry routes to mode-hint channel")
}

func testModeIndicatorPolicy() {
    // 純規則：正規化／顯示／可見性（off/menubar/floating 三選一互斥）
    checkEqual(ModeIndicatorPolicy.normalizedStyle(nil), "off", "indicator default off")
    checkEqual(ModeIndicatorPolicy.normalizedStyle("menubar"), "menubar", "indicator menubar preserved")
    checkEqual(ModeIndicatorPolicy.normalizedStyle("floating"), "floating", "indicator floating preserved")
    checkEqual(ModeIndicatorPolicy.normalizedStyle("both"), "both", "indicator both preserved")
    checkEqual(ModeIndicatorPolicy.normalizedStyle("hidden"), "off", "indicator unknown falls back off")
    check(!ModeIndicatorPolicy.showsMenubar(style: "off"), "off hides menubar")
    check(!ModeIndicatorPolicy.showsFloating(style: "off"), "off hides floating")
    check(ModeIndicatorPolicy.showsMenubar(style: "menubar"), "menubar shows menubar only")
    check(!ModeIndicatorPolicy.showsFloating(style: "menubar"), "menubar hides floating")
    check(!ModeIndicatorPolicy.showsMenubar(style: "floating"), "floating hides menubar")
    check(ModeIndicatorPolicy.showsFloating(style: "floating"), "floating shows floating only")
    check(ModeIndicatorPolicy.showsMenubar(style: "both"), "both shows menubar")
    check(ModeIndicatorPolicy.showsFloating(style: "both"), "both shows floating")
    checkEqual(ModeIndicatorPolicy.combinedStyle(menubar: false, floating: false), "off", "combined off")
    checkEqual(ModeIndicatorPolicy.combinedStyle(menubar: true, floating: false), "menubar", "combined menubar")
    checkEqual(ModeIndicatorPolicy.combinedStyle(menubar: false, floating: true), "floating", "combined floating")
    checkEqual(ModeIndicatorPolicy.combinedStyle(menubar: true, floating: true), "both", "combined both")
    check(!ModeIndicatorPolicy.shouldShow(style: "off", yabomishSelected: true), "off never shows")
    check(ModeIndicatorPolicy.shouldShow(style: "both", yabomishSelected: true), "both shows when Yabomish selected")
    check(!ModeIndicatorPolicy.shouldShow(style: "both", yabomishSelected: false), "both hidden when ABC selected")
    check(ModeIndicatorPolicy.shouldShow(style: "menubar", yabomishSelected: true), "menubar shows when Yabomish selected")
    check(!ModeIndicatorPolicy.shouldShow(style: "menubar", yabomishSelected: false), "menubar hidden when ABC selected")
    check(ModeIndicatorPolicy.shouldShow(style: "floating", yabomishSelected: true), "floating shows when Yabomish selected")
    check(!ModeIndicatorPolicy.shouldShow(style: "floating", yabomishSelected: false), "floating hidden when ABC selected")
    check(!ModeIndicatorPolicy.indicatorUsesTemplateIcon(english: false),
          "Chinese mode uses colored fried shrimp logo")
    check(ModeIndicatorPolicy.indicatorUsesTemplateIcon(english: true),
          "English mode uses template fried shrimp logo")
    check(ModeIndicatorPolicy.indicatorAccessibilityLabel(english: true).contains("英文"),
          "indicator accessibility label names English mode")
    check(ModeIndicatorPolicy.menubarTooltip(english: true).contains("點擊切換"),
          "menubar tooltip explains click toggle")
    checkEqual(ModeIndicatorPolicy.fullWidthBadge(fullWidth: false), "",
               "half-width indicator shows no badge")
    checkEqual(ModeIndicatorPolicy.fullWidthBadge(fullWidth: true), "全",
               "full-width indicator shows 全 badge")
    check(ModeIndicatorPolicy.indicatorAccessibilityLabel(english: false, fullWidth: true).contains("全型"),
          "indicator accessibility label includes full-width state")
    check(ModeIndicatorPolicy.indicatorAccessibilityLabel(english: true, fullWidth: false).contains("半形"),
          "indicator accessibility label includes half-width state")
    check(ModeIndicatorPolicy.menubarTooltip(english: false, fullWidth: true).contains("全型"),
          "menubar tooltip includes full-width state")
    check(ModeIndicatorPolicy.floatingTooltip(english: true, fullWidth: true).contains("全型"),
          "floating tooltip includes full-width state")
    checkEqual(ModeIndicatorPolicy.floatingSize(iconSize: 13, fullWidth: false),
               CGSize(width: 68, height: 32), "half-width floating indicator keeps base size")
    check(ModeIndicatorPolicy.floatingSize(iconSize: 13, fullWidth: true).width > 68,
          "full-width floating indicator grows for badge")
    let small = ModeIndicatorPolicy.floatingSize(iconSize: 10, fullWidth: false)
    checkEqual(small, CGSize(width: 68, height: 32), "floating indicator keeps minimum tap size")
    let large = ModeIndicatorPolicy.floatingSize(iconSize: 24, fullWidth: false)
    let largeFull = ModeIndicatorPolicy.floatingSize(iconSize: 24, fullWidth: true)
    check(large.width > 68 && large.height > 32, "larger font scales whole floating indicator")
    check(largeFull.width > 92 && largeFull.height > 32,
          "larger font scales full-width floating indicator including badge space")
    let medium = ModeIndicatorPolicy.floatingSize(iconSize: 18, fullWidth: false)
    check(medium.width > 68 && medium.height > 32, "medium font scales floating indicator")
    checkEqual(ModeIndicatorPolicy.floatingSize(iconSize: 13, fullWidth: false),
               CGSize(width: 68, height: 32), "default font keeps base size")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingFontSize(2), 10, "indicator icon size clamps low")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingFontSize(99), 24, "indicator icon size clamps high")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingFontSize(18), 18, "indicator icon size keeps valid value")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingBgOpacity(0.05), 0.3, "indicator bg opacity clamps low")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingBgOpacity(2), 1.0, "indicator bg opacity clamps high")
    checkEqual(ModeIndicatorPolicy.normalizedFloatingBgOpacity(0.6), 0.6, "indicator bg opacity keeps valid value")
    check(ModeIndicatorPolicy.isYabomishInputSourceID("com.yabomishim.inputmethod.YabomishIM",
                                                       bundleID: "com.yabomishim.inputmethod.YabomishIM"),
          "exact bundle id matches")
    check(ModeIndicatorPolicy.isYabomishInputSourceID("com.yabomishim.inputmethod.YabomishIM.English",
                                                       bundleID: "com.yabomishim.inputmethod.YabomishIM"),
          "English mode id matches bundle prefix")
    check(ModeIndicatorPolicy.isYabomishInputSourceID("com.yabomishim.inputmethod.YabomishIMNano",
                                                       bundleID: "com.yabomishim.inputmethod.YabomishIMNano"),
          "nano bundle id matches")
    check(!ModeIndicatorPolicy.isYabomishInputSourceID("com.apple.keylayout.ABC",
                                                        bundleID: "com.yabomishim.inputmethod.YabomishIM"),
          "ABC input source is not Yabomish")
    check(!ModeIndicatorPolicy.isYabomishInputSourceID(nil,
                                                        bundleID: "com.yabomishim.inputmethod.YabomishIM"),
          "nil input source id is not Yabomish")

    // 幾何：預設右下角、拖曳位置夾回 visibleFrame（保留 margin）
    let visible = CGRect(x: 100, y: 50, width: 1200, height: 700)
    let size = CGSize(width: 80, height: 28)
    let home = ModeIndicatorPolicy.defaultFloatingOrigin(size: size, visibleFrame: visible)
    checkEqual(home.x, 1204, "floating default x = visibleFrame.maxX - width - 16")
    checkEqual(home.y, 66, "floating default y = visibleFrame.minY + 16")
    let clampedLow = ModeIndicatorPolicy.clampFloatingOrigin(CGPoint(x: -500, y: -500),
                                                             size: size, visibleFrame: visible)
    checkEqual(clampedLow.x, 116, "floating clamps left margin")
    checkEqual(clampedLow.y, 66, "floating clamps bottom margin")
    let clampedHigh = ModeIndicatorPolicy.clampFloatingOrigin(CGPoint(x: 99999, y: 99999),
                                                              size: size, visibleFrame: visible)
    checkEqual(clampedHigh.x, 1204, "floating clamps right margin")
    checkEqual(clampedHigh.y, 706, "floating clamps top margin")

    // 偏好 setter 正規化與位置儲存 round-trip（沿用 stable suite，測試後還原）
    let ud = YabomishPrefs.defaults
    let prevStyle = ud.object(forKey: "modeIndicatorStyle")
    let prevFontSize = ud.object(forKey: "modeIndicatorFontSize")
    let prevBgOpacity = ud.object(forKey: "modeIndicatorBgOpacity")
    let prevX = ud.object(forKey: "modeIndicatorX")
    let prevY = ud.object(forKey: "modeIndicatorY")
    defer {
        if let prevStyle { ud.set(prevStyle, forKey: "modeIndicatorStyle") }
        else { ud.removeObject(forKey: "modeIndicatorStyle") }
        if let prevFontSize { ud.set(prevFontSize, forKey: "modeIndicatorFontSize") }
        else { ud.removeObject(forKey: "modeIndicatorFontSize") }
        if let prevBgOpacity { ud.set(prevBgOpacity, forKey: "modeIndicatorBgOpacity") }
        else { ud.removeObject(forKey: "modeIndicatorBgOpacity") }
        if let prevX, let prevY { ud.set(prevX, forKey: "modeIndicatorX"); ud.set(prevY, forKey: "modeIndicatorY") }
        else { ud.removeObject(forKey: "modeIndicatorX"); ud.removeObject(forKey: "modeIndicatorY") }
        // 直接還原 ud 後要同步快照；不可再覆寫成 off（會清掉使用者原本的指示器設定）。
        if let prevStyle {
            YabomishPrefs.modeIndicatorStyle = (prevStyle as? String) ?? "off"
        } else {
            YabomishPrefs.modeIndicatorStyle = "off"
        }
    }
    YabomishPrefs.modeIndicatorStyle = "floating"
    checkEqual(YabomishPrefs.modeIndicatorStyle, "floating", "indicator style round-trip")
    YabomishPrefs.modeIndicatorStyle = "both"
    checkEqual(YabomishPrefs.modeIndicatorStyle, "both", "indicator both style round-trip")
    YabomishPrefs.modeIndicatorStyle = "bogus"
    checkEqual(YabomishPrefs.modeIndicatorStyle, "off", "invalid indicator style falls back off")
    YabomishPrefs.modeIndicatorOrigin = CGPoint(x: 321, y: 654)
    checkEqual(YabomishPrefs.modeIndicatorOrigin?.x, 321, "indicator origin x round-trip")
    checkEqual(YabomishPrefs.modeIndicatorOrigin?.y, 654, "indicator origin y round-trip")
    YabomishPrefs.modeIndicatorOrigin = nil
    check(YabomishPrefs.modeIndicatorOrigin == nil, "indicator origin clear restores default")
    YabomishPrefs.modeIndicatorFontSize = 18
    checkEqual(YabomishPrefs.modeIndicatorFontSize, 18, "indicator icon size round-trip")
    YabomishPrefs.modeIndicatorFontSize = 99
    checkEqual(YabomishPrefs.modeIndicatorFontSize, 24, "indicator icon size setter clamps")
    YabomishPrefs.modeIndicatorBgOpacity = 0.6
    checkEqual(YabomishPrefs.modeIndicatorBgOpacity, 0.6, "indicator bg opacity round-trip")
    YabomishPrefs.modeIndicatorBgOpacity = 0.05
    checkEqual(YabomishPrefs.modeIndicatorBgOpacity, 0.3, "indicator bg opacity setter clamps")
}

func testSeparateDisplayTimeouts() {
    let ud = YabomishPrefs.defaults
    let prevSuggest = ud.object(forKey: "suggestDisplayTimeout")
    let prevAFM = ud.object(forKey: "afmDisplayTimeout")
    defer {
        if let prevSuggest { ud.set(prevSuggest, forKey: "suggestDisplayTimeout") }
        else { ud.removeObject(forKey: "suggestDisplayTimeout") }
        if let prevAFM { ud.set(prevAFM, forKey: "afmDisplayTimeout") }
        else { ud.removeObject(forKey: "afmDisplayTimeout") }
        YabomishPrefs.refreshSnapshot()
        YabomishPrefs.postPrefsChanged()
    }

    // 舊版只有共用 afmDisplayTimeout：新 key 未設定時首次升級 fallback 舊值。
    ud.removeObject(forKey: "suggestDisplayTimeout")
    ud.set(3.0, forKey: "afmDisplayTimeout")
    YabomishPrefs.refreshSnapshot()
    checkEqual(YabomishPrefs.afmDisplayTimeout, 3.0, "afmDisplayTimeout legacy value preserved")
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 3.0, "suggestDisplayTimeout falls back to legacy afmDisplayTimeout")

    YabomishPrefs.suggestDisplayTimeout = 2.0
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 2.0, "suggestDisplayTimeout round-trip")
    checkEqual(YabomishPrefs.afmDisplayTimeout, 3.0, "suggestDisplayTimeout does not change afmDisplayTimeout")
    YabomishPrefs.afmDisplayTimeout = 8.0
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 2.0, "afmDisplayTimeout does not change suggestDisplayTimeout")

    YabomishPrefs.suggestDisplayTimeout = 99
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 10.0, "suggestDisplayTimeout setter clamps high")
    YabomishPrefs.suggestDisplayTimeout = -1
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 0.0, "suggestDisplayTimeout setter clamps low")

    ud.set(0.0, forKey: "suggestDisplayTimeout")
    YabomishPrefs.refreshSnapshot()
    checkEqual(YabomishPrefs.suggestDisplayTimeout, 0.0, "explicit zero suggestDisplayTimeout preserved")
}

func testAFMTriggersWithoutSuggestion() {
    let prevSuggest = YabomishPrefs.suggestEnabled
    let prevAFM = YabomishPrefs.afmSuggest
    defer {
        YabomishPrefs.suggestEnabled = prevSuggest
        YabomishPrefs.afmSuggest = prevAFM
        YabomishPrefs.postPrefsChanged()
    }
    YabomishPrefs.suggestEnabled = false
    YabomishPrefs.afmSuggest = true

    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.recordExternalCommitForAFM("測試語境")

    checkEqual(mock.afmContexts.count, 1, "AFM 可在 suggestEnabled=false 時獨立觸發")
    check(mock.suggestions.isEmpty, "suggestEnabled=false 時不產生一般聯想")

    YabomishPrefs.afmSuggest = false
    engine.recordExternalCommitForAFM("再測試")
    checkEqual(mock.afmContexts.count, 1, "afmSuggest=false 時不再觸發 AFM")
}

func testModeSwitchHandoff() {
    // — 純規則：
    checkEqual(ModeSwitchHandoff.literalForEnglish(composing: "ab", isSpecialMode: false), "ab",
               "中文一般字根切英文→保留為英文字面")
    checkEqual(ModeSwitchHandoff.literalForEnglish(composing: "Ab", isSpecialMode: false), "Ab",
               "literalForEnglish 保留輸入大小寫")
    check(ModeSwitchHandoff.literalForEnglish(composing: "ab", isSpecialMode: true) == nil,
          "特殊模式不交接")
    check(ModeSwitchHandoff.literalForEnglish(composing: ",,afm", isSpecialMode: false) == nil,
          ",, 指令不交接")
    check(ModeSwitchHandoff.literalForEnglish(composing: "PIN:ab", isSpecialMode: false) == nil,
          "PIN 標籤不交接")
    check(ModeSwitchHandoff.literalForEnglish(composing: "a*b", isSpecialMode: false) == nil,
          "萬用碼 * 不交接")
    check(ModeSwitchHandoff.literalForEnglish(composing: "ab[ㄅ]", isSpecialMode: false) == nil,
          "同音字括號不交接")
    check(ModeSwitchHandoff.literalForEnglish(composing: "", isSpecialMode: false) == nil,
          "空組字不交接")

    checkEqual(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "AbC", maxLength: 5), "abc",
               "英文 prefix 回填 CIN 碼轉小寫")
    checkEqual(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "hello", maxLength: 5), "hello",
               "長度等於 maxCodeLength 可回填")
    check(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "hello", maxLength: 4) == nil,
          "超過 maxCodeLength 不回填")
    check(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "ab1", maxLength: 5) == nil,
          "非字母不回填")
    check(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "a*b", maxLength: 5) == nil,
          "萬用碼字元不回填")
    check(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "", maxLength: 5) == nil,
          "空 prefix 不回填")
    check(ModeSwitchHandoff.chineseCode(fromEnglishPrefix: "ab", maxLength: 0) == nil,
          "maxLength 0 不回填")

    // — Engine API：
    let engine = InputEngine()
    let mock = MockEngineDelegate()
    engine.delegate = mock
    check(engine.adoptComposingCode("AB"), "engine 接受合法英文 prefix")
    checkEqual(engine.composing, "ab", "回填後 engine.composing 為小寫 CIN 碼")
    checkEqual(mock.composingUpdates.last, "ab", "回填會通知 composing")
    engine.handleEscape()
    mock.reset()

    engine.setEnglishMode(true)
    check(!engine.adoptComposingCode("ab"), "英文模式不接受回填")
    check(mock.composingUpdates.isEmpty, "拒絕時不通知 composing")
    engine.setEnglishMode(false)
    check(!engine.adoptComposingCode(String(repeating: "a", count: 100)),
          "超長碼不投入 engine composing")
    check(!engine.adoptComposingCode("a*b"), "非字母碼不投入 engine composing")
}

func testAFMLanguage() {
    // 英文模式語言跟隨模式：即使前文仍是中文，也不回落中文指令／中文回覆。
    check(AFMLanguage.targetEnglish(inputModeEnglish: true, context: "你好"), "英文模式+中文語境→英文")
    check(!AFMLanguage.targetEnglish(inputModeEnglish: false, context: "你好"), "中文模式+中文語境→中文")
    check(AFMLanguage.targetEnglish(inputModeEnglish: false, context: "你好 hello"), "中文模式+英文尾巴→英文")
    check(AFMLanguage.targetEnglish(inputModeEnglish: false, context: "hello？"), "標點尾不影響最後字母判定")
    check(!AFMLanguage.targetEnglish(inputModeEnglish: false, context: "123。"), "無字母回落中文")
    check(AFMLanguage.modelInput("你好", english: true, nextSentence: true).contains("Next sentence in English:"),
          "英文模式模型輸入使用英文框架")
    check(AFMLanguage.modelInput("你好", english: false, nextSentence: true) == "你好",
          "中文模式維持原語境輸入")
    check(AFMLanguage.responseMatchesLanguage("Hello world", english: true), "純英文回覆通過")
    check(!AFMLanguage.responseMatchesLanguage("是否涉及聯想？", english: true), "英文模式擋中文回覆")
    check(!AFMLanguage.responseMatchesLanguage("Hello 世界", english: true), "英文模式擋中英混雜")
    check(AFMLanguage.responseMatchesLanguage("考慮替代方案", english: false), "中文模式允許中文回覆")
    check(!AFMLanguage.responseMatchesLanguage("123", english: true), "英文模式回覆需有字母")
}

func testAFMLanguagePOC() {
    // issue #56 評估：NL 主語言＋信心 POC；混排／低信心／未知一律 fallback 現行 heuristic。
    struct Case {
        let label: String
        let englishMode: Bool
        let context: String
        let dominant: String?
        let confidence: Double
        let second: String?
        let secondConfidence: Double
        let expected: Bool
    }
    // 除「合成」外，NL 數值為 macOS 27 SDK NLLanguageRecognizer 實測輸出。
    let cases: [Case] = [
        .init(label: "英文模式+中文語境→英文", englishMode: true, context: "你好", dominant: "zh-Hant", confidence: 0.804, second: "zh-Hans", secondConfidence: 0.196, expected: true),
        .init(label: "英文模式+低信心 NL→英文", englishMode: true, context: "hello", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: true),
        .init(label: "hello 你好", englishMode: false, context: "hello 你好", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: false),
        .init(label: "你好 hello", englishMode: false, context: "你好 hello", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: true),
        .init(label: "純中文（簡繁合併信心）", englishMode: false, context: "你好", dominant: "zh-Hant", confidence: 0.804, second: "zh-Hans", secondConfidence: 0.196, expected: false),
        .init(label: "純中文長句", englishMode: false, context: "我們今天要討論的主題是如何在保持效能的同時，改善輸入法的語言判斷邏輯，並且確保不確定時退回原本的行為。", dominant: "zh-Hant", confidence: 0.997, second: "ja", secondConfidence: 0.003, expected: false),
        .init(label: "純英文短句低信心 fallback", englishMode: false, context: "Hello world", dominant: "en", confidence: 0.308, second: "id", secondConfidence: 0.105, expected: true),
        .init(label: "純英文長句高信心", englishMode: false, context: "NaturalLanguage may add latency and subtle language drift.", dominant: "en", confidence: 0.990, second: "nl", secondConfidence: 0.006, expected: true),
        .init(label: "晶晶體 API response（id/en 混淆）", englishMode: false, context: "這個 API response 很慢", dominant: "id", confidence: 0.394, second: "en", secondConfidence: 0.357, expected: false),
        .init(label: "晶晶體長句（NL 誤判 id）", englishMode: false, context: "請幫我 review 這個 PR，重點看 API response 的處理邏輯是否正確。", dominant: "id", confidence: 0.506, second: "en", secondConfidence: 0.400, expected: false),
        .init(label: "中英混排 zh 高信心仍 fallback", englishMode: false, context: "我們今天用 Swift 寫了一個 NaturalLanguage 的評估腳本，結果還算穩定。", dominant: "zh-Hant", confidence: 1.000, second: "ja", secondConfidence: 0.000, expected: false),
        .init(label: "中英混排 en 高信心仍 fallback", englishMode: false, context: "這是一個測試，包含 English words 和中文 mixed 在一起，最後以英文 ending.", dominant: "en", confidence: 0.949, second: "nb", secondConfidence: 0.015, expected: true),
        .init(label: "數字結尾", englishMode: false, context: "hello 123", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: true),
        .init(label: "emoji 結尾", englishMode: false, context: "hello 😀", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: true),
        .init(label: "標點結尾", englishMode: false, context: "hello？！", dominant: "en", confidence: 0.133, second: "nl", secondConfidence: 0.107, expected: true),
        .init(label: "中文+數字", englishMode: false, context: "你好 123", dominant: "zh-Hant", confidence: 0.804, second: "zh-Hans", secondConfidence: 0.196, expected: false),
        .init(label: "純數字句號（NL 誤判 ja）", englishMode: false, context: "123。", dominant: "ja", confidence: 0.735, second: "zh-Hans", secondConfidence: 0.140, expected: false),
        .init(label: "純 emoji（無 dominant）", englishMode: false, context: "😀🎉", dominant: nil, confidence: 0, second: nil, secondConfidence: 0, expected: false),
        .init(label: "全形括號縮寫", englishMode: false, context: "（API）", dominant: "id", confidence: 0.267, second: "en", secondConfidence: 0.164, expected: true),
        .init(label: "中文+全形括號縮寫（混排 fallback）", englishMode: false, context: "請參考（API）", dominant: "zh-Hant", confidence: 1.000, second: "ja", secondConfidence: 0.000, expected: true),
        .init(label: "中文+英文括號縮寫（混排 fallback）", englishMode: false, context: "請參考 API（e.g.）", dominant: "en", confidence: 0.611, second: "it", secondConfidence: 0.140, expected: true),
        .init(label: "英文括號縮寫高信心", englishMode: false, context: "call the function (e.g.)", dominant: "en", confidence: 0.934, second: "pt", secondConfidence: 0.016, expected: true),
        .init(label: "純 URL", englishMode: false, context: "https://example.com/api/v1/users?id=42", dominant: "en", confidence: 0.671, second: "pt", secondConfidence: 0.077, expected: true),
        .init(label: "中文+URL（混排 fallback）", englishMode: false, context: "打開 https://example.com/foo", dominant: "en", confidence: 0.744, second: "nl", secondConfidence: 0.076, expected: true),
        .init(label: "程式碼 identifier", englishMode: false, context: "func fetchUser(id: Int) -> User", dominant: "es", confidence: 0.496, second: "pt", secondConfidence: 0.149, expected: true),
        .init(label: "程式碼賦值", englishMode: false, context: "let x = 123", dominant: "cs", confidence: 0.210, second: "tr", secondConfidence: 0.163, expected: true),
        .init(label: "snake_case identifier", englishMode: false, context: "user_id=123", dominant: "id", confidence: 0.721, second: "pl", secondConfidence: 0.069, expected: true),
        .init(label: "中文+404（簡繁合併信心）", englishMode: false, context: "404 找不到", dominant: "zh-Hant", confidence: 0.639, second: "zh-Hans", secondConfidence: 0.361, expected: false),
        .init(label: "法文結尾 fallback 維持 heuristic", englishMode: false, context: "hello résumé", dominant: "fr", confidence: 0.853, second: "hu", secondConfidence: 0.037, expected: false),
        // 合成訊號（非實測）：驗證各分支護欄。
        .init(label: "合成：en 高信心但末尾非 ASCII 字母", englishMode: false, context: "hello café", dominant: "en", confidence: 0.900, second: nil, secondConfidence: 0, expected: true),
        .init(label: "合成：en 高信心但語境有 CJK 不覆寫", englishMode: false, context: "你好", dominant: "en", confidence: 0.950, second: nil, secondConfidence: 0, expected: false),
        .init(label: "合成：zh 高信心但語境無 CJK 不覆寫", englishMode: false, context: "hello", dominant: "zh-Hant", confidence: 0.950, second: nil, secondConfidence: 0, expected: true),
        .init(label: "合成：中文合併第二順位達門檻", englishMode: false, context: "你好", dominant: "zh-Hant", confidence: 0.500, second: "zh-Hans", secondConfidence: 0.400, expected: false),
    ]
    for c in cases {
        let got = AFMLanguage.targetEnglishPOC(
            inputModeEnglish: c.englishMode,
            context: c.context,
            dominantLanguage: c.dominant,
            confidence: c.confidence,
            secondLanguage: c.second,
            secondConfidence: c.secondConfidence
        )
        checkEqual(got, c.expected, "POC \(c.label)")
    }

    // fallback 等價：低信心／無訊號／未知語言／混排時，POC 必與現行 heuristic 一致。
    let fallbackContexts = [
        "你好 hello", "hello 你好", "你好", "hello", "這個 API response 很慢",
        "123。", "😀🎉", "（API）", "請參考（API）",
        "https://example.com/api/v1/users?id=42", "hello résumé", "404 找不到",
    ]
    let signals: [(String?, Double, String?, Double)] = [
        (nil, 0, nil, 0),
        ("en", 0.133, "nl", 0.107),
        ("id", 0.394, "en", 0.357),
        ("zh-Hant", 0.3, "zh-Hans", 0.2),
        ("ja", 0.735, "zh-Hans", 0.140),
    ]
    for ctx in fallbackContexts {
        let expected = AFMLanguage.targetEnglish(inputModeEnglish: false, context: ctx)
        for sig in signals {
            let got = AFMLanguage.targetEnglishPOC(
                inputModeEnglish: false,
                context: ctx,
                dominantLanguage: sig.0,
                confidence: sig.1,
                secondLanguage: sig.2,
                secondConfidence: sig.3
            )
            checkEqual(got, expected, "POC fallback 等價: \(ctx) / \(String(describing: sig.0)) \(sig.1)")
        }
        check(
            AFMLanguage.targetEnglishPOC(
                inputModeEnglish: true,
                context: ctx,
                dominantLanguage: "zh-Hant",
                confidence: 1.0,
                secondLanguage: "zh-Hans",
                secondConfidence: 0
            ),
            "POC 英文模式一律英文: \(ctx)"
        )
    }
}

func testGlobalEnglishModeRecordsAndReads() {
    // issue #31:recordEnglishMode 同寫 per-app 表+全域鍵(最後切換者贏);
    // 未記錄時全域讀回落中文(false)。寫入咽喉收斂在 recordEnglishMode 單點。
    let ud = YabomishPrefs.defaults
    let memKey = "appModeMemory"
    let gKey = "globalEnglishMode"
    let prevMem = ud.object(forKey: memKey)
    let prevG = ud.object(forKey: gKey)
    defer {
        if let prevMem = prevMem { ud.set(prevMem, forKey: memKey) } else { ud.removeObject(forKey: memKey) }
        if let prevG = prevG { ud.set(prevG, forKey: gKey) } else { ud.removeObject(forKey: gKey) }
    }

    ud.removeObject(forKey: gKey)
    check(!YabomishPrefs.readGlobalEnglishMode(), "global mode defaults to Chinese")

    YabomishPrefs.recordEnglishMode(bundleID: "test.issue31.probe", english: true)
    check(YabomishPrefs.readGlobalEnglishMode(), "global key follows toggle to English")
    check(YabomishPrefs.rememberedEnglishMode(bundleID: "test.issue31.probe") == true, "per-app table still written")

    YabomishPrefs.recordEnglishMode(bundleID: "test.issue31.other", english: false)
    check(!YabomishPrefs.readGlobalEnglishMode(), "last toggle wins across bundle-ids")
}


// 中文詞級 ngram(bin 清洗版):真實資料目錄載入+查詢命中+污染阻絕
/// 英文常用詞表(english_10k.txt,Tatoeba 衍生 CC BY 2.0):讀檔注入 trie 鎖
/// 詞數與頭部詞——詞表換料/建置器壞掉時必 FAIL。
func testEnglishTrieBundledWordList() {
    let rel = "Resources/english_10k.txt"  // cwd=YabomishIM/(run_tests.sh)
    guard let text = try? String(contentsOfFile: rel, encoding: .utf8) else {
        check(false, "english_10k.txt 讀不到(\(rel))--詞表缺席即 FAIL,不 SKIP")
        return
    }
    let words = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    check(words.count == 10000, "詞表恰 10,000 詞,實得 \(words.count)")
    check(words.prefix(4) == ["the", "to", "i", "a"],
          "頭部頻率序 the/to/i/a(Tatoeba 口語序),實得 \(Array(words.prefix(4)))")
    check(words.allSatisfy { $0.range(of: "^[a-z]+$", options: .regularExpression) != nil },
          "全表純小寫 [a-z]")
    check(!words.contains("tom") && !words.contains("mary"), "denylist tom/mary 不入表")
    let trie = EnglishTrie(words: Array(words.prefix(100)))
    check(trie.search(prefix: "th", limit: 3).first == "the", "trie 前綴 th -> the 首選")
    check(trie.search(prefix: "zzzz").isEmpty, "無命中回空")
}

func testWikiWordNgramLiveBin() {
    // 測試二進位無 bundle id,sharedDir 落 stable ~/Library/Application Support/Yabomish——
    // bin 已部署該處(與 dev 同一份);loader 失敗時此測試必須 FAIL 而非 SKIP,否則假信心。
    // 部署相依消除+隔離:永遠從 git 追蹤的 json 即席建 bin(順便端到端驗 builder),
    // 備份還原既有 bin——不吃部署殘影,也不污染使用者的语料目錄。
    let jsonRel = "../yabomish_data/word_ngram/word_bigram.json"  // cwd=YabomishIM/(run_tests.sh)
    guard FileManager.default.fileExists(atPath: jsonRel) else {
        print("SKIP word-ngram: json 不在 \(jsonRel)(非完整 checkout)")
        return
    }
    let tmpBin = "/tmp/word_ngram_test.bin"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["python3", "../tools/build_wbmm.py", "bigram_json", jsonRel, tmpBin]
    do {
        try p.run()
        p.waitUntilExit()
    } catch {
        print("SKIP word-ngram: python3 不可用(\(error.localizedDescription))")
        return
    }
    guard p.terminationStatus == 0,
          FileManager.default.fileExists(atPath: tmpBin) else {
        print("SKIP word-ngram: builder 失敗(exit \(p.terminationStatus))")
        return
    }
    let binPath = AppConstants.sharedDir + "/word_ngram.bin"
    let backupPath = binPath + ".test-backup"
    try? FileManager.default.removeItem(atPath: backupPath)
    let hadOriginal = FileManager.default.fileExists(atPath: binPath)
    if hadOriginal { try? FileManager.default.moveItem(atPath: binPath, toPath: backupPath) }
    try? FileManager.default.createDirectory(atPath: AppConstants.sharedDir, withIntermediateDirectories: true)
    try? FileManager.default.copyItem(atPath: tmpBin, toPath: binPath)
    defer {
        try? FileManager.default.removeItem(atPath: binPath)
        if hadOriginal { try? FileManager.default.moveItem(atPath: backupPath, toPath: binPath) }
        try? FileManager.default.removeItem(atPath: tmpBin)
    }
    WikiCorpus.shared.reload()
    let hits = WikiCorpus.shared.suggestWordNgram(context: ["中華"], limit: 5)
    check(!hits.isEmpty, "word_ngram.bin 載入並命中「中華」(空=loader 失敗或 bin 缺)")
    check(hits.contains("人民"), "「中華」接續含「人民」,實得 \(hits.prefix(3))")
    // 污染阻絕:markup 殘渣不得出現在任何命中
    let junk = hits.filter { $0.contains("&") || $0.contains("User:") || $0.hasPrefix("\"") || $0.hasPrefix("-") }
    check(junk.isEmpty, "命中零 markup 污染,實得垃圾 \(junk)")
    // 長 key 剪枝後語義不變:2-4 字 context 仍命中
    let hits2 = WikiCorpus.shared.suggestWordNgram(context: ["人民"], limit: 3)
    check(hits2.contains("共和國"), "「人民」接續含「共和國」,實得 \(hits2.prefix(3))")
    // 異體別名回歸:台灣慣用「台」形必命中,且與「臺」形同值——builder 別名機制防默默弄丟
    let hitsT = WikiCorpus.shared.suggestWordNgram(context: ["台灣"], limit: 4)
    let hitsTT = WikiCorpus.shared.suggestWordNgram(context: ["臺灣"], limit: 4)
    check(!hitsT.isEmpty, "異體別名:「台灣」命中,實得 \(hitsT.prefix(3))")
    check(hitsT == hitsTT, "台/臺 同值:\(hitsT.prefix(2)) vs \(hitsTT.prefix(2))")

    // 英文 next-word bigram:loader+語義命中(bin 已部署 stable 目錄)
    EnglishBigram.shared.reload()
    let en = EnglishBigram.shared.nextWords(after: "thank", limit: 5)
    check(en.contains("you"), "英文 next-word:thank→you,實得 \(en.prefix(3))")
    let en2 = EnglishBigram.shared.nextWords(after: "going", limit: 3)
    check(en2.first == "to", "going→to 為首選,實得 \(en2)")
    // 洗白版签名品質:口語寄存器縮寫鏈(Norvig 版無此——撇號被濾)
    let enI = EnglishBigram.shared.nextWords(after: "i", limit: 3)
    check(enI.first == "don't", "i→don't 榜首(口語寄存器),實得 \(enI)")
    let enDont = EnglishBigram.shared.nextWords(after: "don't", limit: 5)
    check(enDont.contains("know") || enDont.contains("think"), "don't 接 think/know,實得 \(enDont)")

    // 英文候選窗定位解析三檔(純函式):兩路徑共用答案的鎖
    check(EnglishPanelPosition.fixed(mode: "cursor", globalFixed: true) == false,
          "cursor 檔無視全局 fixed--跟隨游標")
    check(EnglishPanelPosition.fixed(mode: "fixed", globalFixed: false) == true,
          "fixed 檔無視全局 cursor--固定")
    check(EnglishPanelPosition.fixed(mode: "inherit", globalFixed: true) == true,
          "inherit 檔跟隨全局 fixed")
    check(EnglishPanelPosition.fixed(mode: "inherit", globalFixed: false) == false,
          "inherit 檔跟隨全局 cursor")
    check(EnglishPanelPosition.fixed(mode: "garbage", globalFixed: true) == false,
          "未知值回落 cursor(安全預設)")
}

func testFullWidthInputMapping() {
    let full = String("0123456789".map { FullWidthInput.fullWidthDigit($0) })
    checkEqual(full, "０１２３４５６７８９", "full-width digits ０-９")
    checkEqual(FullWidthInput.digitOutput("7", fullWidth: true), "７", "full-width digit output")
    checkEqual(FullWidthInput.digitOutput("7", fullWidth: false), "7", "half-width digit output")
    checkEqual(FullWidthInput.fullWidthSpace, "\u{3000}", "full-width space U+3000")
    checkEqual(FullWidthInput.fullWidthDigit("a"), "a", "non-digit unchanged")
    checkEqual(String("abcxyz".map { FullWidthInput.fullWidthLetter($0) }), "ａｂｃｘｙｚ",
               "full-width lowercase English letters")
    checkEqual(String("abcxyz".map { FullWidthInput.fullWidthLetter($0, upper: true) }), "ＡＢＣＸＹＺ",
               "full-width uppercase English letters")
    checkEqual(FullWidthInput.fullWidthLetter("!"), "!", "non-letter unchanged")
}

testChineseWordSegmenter()
testInputProofreader()
testInputProofreaderEval()
testProofreadingEngineHintGate()
testWordQuickGeneralDictionarySource()
testFullWidthInputMapping()
testFullWidthInputProperties()
testCINTableProfileSelectionAndPaths()
testCangjieCompileMaxCodeLengthAndLookup()
testCangjieProfileLoadIsolated()
testCangjieEngineTypingAndCommaCommands()
testArray30ProfileAndRouting()
testDayiProfileAndRouting()
testDayiCommandLeaderConflictValidation()
testCommandLeaderOverride()
testCINAdvancedMetadata()
testOptionalRealArray30Table()
testOptionalRealDayiTable()
testOptionalRealCangjieTables()
testClipboardDeliveryPolicyProperties()
testAuthorizedKeyAccountProperties()
testCorpusAllowlistProperties()
testCINFuzzProperties()
testCorpusBinaryFuzz()
testWordQuickTableParsing()
testWordQuickPersonalTable()
testWordQuickPersonalEngineIntegration()
testWordQuickEngineFlow()
testWordQuickReload()
testWordQuickHybridWithCIN()
testWordQuickMixedLengths()
testWordQuickSupplementMixedLengths()
testWordQuickSupplementEdgeCases()
testWordQuickSupplementAutoCommit()
testWordQuickSwiftGeneratorSmall()
testOptionalWordQuickGeneratedTable()
testOptionalRealCINWordQuickHybrid()
testOptionalSwiftGeneratorRealParity()
testOptionalSwiftGeneratorSupplementParity()
testOptionalSwiftGeneratorAdv()

// #84 unified candidate pipeline collision matrix
testCandidateCollisionMatrixResolver()
testCandidateCollisionMatrixSnippetSourceTiers()
testCandidateCollisionMatrixEngineVRSFAndPayloads()
testCandidateCollisionMatrixEnginePinCrossProvider()
testCandidateCollisionMatrixPinModeCrossProvider()
testCandidateCollisionMatrixEngineFuzzy()
testCandidateCollisionMatrixPersistenceConversionAndWarnings()
testMcpSidecarPlanner()

// Security regressions
testSecurityCINScriptInjectionIsInert()
testSecurityCINCompilerLimits()
testSecurityCorpusZipAllowlist()
testSecurityCorpusSHA256Verification()
testSecurityReloadShellCommandCount()
testSecurityAIKeyAccountBinding()
testSecuritySuppressedFrequencyRecording()
testSecurityPrivateFilePermissions()

print("\n\(passed) passed, \(failed) failed")
exit(failed > 0 ? 1 : 0)