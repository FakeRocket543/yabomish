import Foundation

private func wordQuickTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-wordquick-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

func testWordQuickTableParsing() {
    let dir = wordQuickTempDir("parse")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let path = dir + "/words.tsv"
    let content = """
    # comment
    thht\t詞甲\t0.9
    thht\t詞乙\t0.8
    THHT\t詞乙\t0.7
    bad\t忽略
    thh\t太短
    thht\t詞丙
    """
    try? content.write(toFile: path, atomically: true, encoding: .utf8)
    guard let table = WordQuickTable(contentsOf: path) else {
        check(false, "WordQuickTable failed to load valid TSV")
        return
    }
    checkEqual(table.codeLength, 4, "word quick code length")
    checkEqual(table.codeCount, 1, "only valid 4-letter code accepted")
    checkEqual(table.lookup("THHT"), ["詞甲", "詞乙", "詞丙"],
               "word quick lookup preserves priority and deduplicates")
    check(table.lookup("unknown").isEmpty, "unknown word quick code returns empty")
    checkEqual(table.wordCount, 3, "word count counts unique words per code")
    check(WordQuickTable(contentsOf: path, maxBytes: 10) == nil, "word quick file size cap")

    let direct = WordQuickTable(entries: ["aaaa": ["測試詞", "測試詞", ""]], codeLength: 4)
    checkEqual(direct.lookup("AAAA"), ["測試詞"], "programmatic entries normalize and dedupe")

    check(WordQuickPattern.isValid("thht"), "lowercase H/T pattern accepted")
    check(!WordQuickPattern.isValid("HHHX"), "non-H/T pattern rejected")
    checkEqual(WordQuickPattern.normalized("hhhh"), "HHHH", "valid pattern uppercased")
    checkEqual(WordQuickPattern.normalized("xxxx"), "THTH", "invalid pattern falls back to default THTH")
}

func testWordQuickReload() {
    let dir = wordQuickTempDir("reload")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let path = dir + "/word_quick.tsv"
    check(WordQuickTable(contentsOf: path) == nil, "missing table is rejected")
    try? "thht\t詞甲\t0.9\nHHHH\t詞乙\t0.8\n".write(toFile: path, atomically: true, encoding: .utf8)

    let engine = InputEngine(cinTable: CINTable())
    check(engine.reloadWordQuick(enabled: true, tablePath: path), "reload enables word quick")
    check(engine.isWordQuickMode, "word quick active after reload")
    for ch in "thht" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates.first, "詞甲", "reloaded table supplies candidates")

    // Disabling returns to ordinary CIN flow without resetting when already disabled.
    check(!engine.reloadWordQuick(enabled: false, tablePath: path), "disabled reload returns false")
    check(!engine.isWordQuickMode, "word quick inactive after disabling reload")
    engine.handleLetter("t")
    checkEqual(engine.composing, "t", "normal CIN flow after disabled reload")
    engine.handleEscape()

    // Re-enabling reuses a valid cached table; deleting it disables word quick.
    check(engine.reloadWordQuick(enabled: true, tablePath: path), "re-enable with cached table")
    check(engine.isWordQuickMode, "word quick active again")
    try? FileManager.default.removeItem(atPath: path)
    check(!engine.reloadWordQuick(enabled: false, tablePath: path), "disabled reload with missing table")
    check(!engine.reloadWordQuick(enabled: true, tablePath: path), "missing table disables word quick")
    check(!engine.isWordQuickMode, "word quick inactive when table missing")
    engine.handleLetter("t")
    checkEqual(engine.composing, "t", "CIN remains usable when table missing")
    engine.handleEscape()
}

func testWordQuickEngineFlow() {
    let table = WordQuickTable(entries: [
        "thht": ["詞甲", "詞乙", "詞丙", "詞丁", "詞戊", "詞己"],
    ], codeLength: 4)
    let engine = InputEngine(cinTable: CINTable())
    engine.setWordQuickMode(enabled: true, table: table)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    check(engine.isWordQuickMode, "word quick mode enabled")

    // Type 4 letters -> ranked candidates.
    for ch in "thht" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "thht", "word quick keeps 4-letter code")
    checkEqual(engine.currentCandidates, ["詞甲", "詞乙", "詞丙", "詞丁", "詞戊", "詞己"],
               "word quick returns ranked candidates")

    // Space selects #1.
    engine.handleSpace()
    checkEqual(mock.commits.last, "詞甲", "space commits top word")
    check(engine.composing.isEmpty, "commit clears word quick composing")

    // VRSF selects #2..#5.
    for ch in "thht" { engine.handleLetter(String(ch)) }
    check(engine.handleVRSF("v"), "v selects second candidate in word quick mode")
    checkEqual(mock.commits.last, "詞乙", "v commits second word")
    for ch in "thht" { engine.handleLetter(String(ch)) }
    check(engine.handleVRSF("f"), "f selects fifth candidate in word quick mode")
    checkEqual(mock.commits.last, "詞戊", "f commits fifth word")

    // Candidate panel / numeric selection can reach #6.
    for ch in "thht" { engine.handleLetter(String(ch)) }
    engine.selectCandidate(at: 5)
    checkEqual(mock.commits.last, "詞己", "candidate selection reaches word beyond top five")

    // Backspace removes one code letter and restores candidates on re-completion.
    for ch in "thht" { engine.handleLetter(String(ch)) }
    engine.handleBackspace()
    checkEqual(engine.composing, "thh", "backspace removes last code letter")
    check(engine.currentCandidates.isEmpty, "partial code has no word candidates")
    engine.handleLetter("t")
    checkEqual(engine.currentCandidates.first, "詞甲", "re-completing restores ranked words")

    // 5th letter with visible candidates commits top word and starts a new code.
    engine.handleLetter("a")
    checkEqual(mock.commits.last, "詞甲", "overlong word code commits first candidate")
    checkEqual(engine.composing, "a", "overlong letter starts new code")
    engine.handleEscape()

    // ,, commands still work in word quick mode (non-letter path).
    engine.handleLetter(",")
    engine.handleLetter(",")
    checkEqual(engine.composing, ",,", "word quick mode keeps ,, command prefix")
    engine.handleEscape()

    // Disabling returns to ordinary CIN flow.
    engine.setWordQuickMode(enabled: false)
    check(!engine.isWordQuickMode, "word quick mode disabled")
    engine.handleLetter("t")
    checkEqual(engine.composing, "t", "normal CIN letter path after disabling word quick")
    engine.handleEscape()
}

func testOptionalWordQuickGeneratedTable() {
    guard let path = ProcessInfo.processInfo.environment["YABOMISH_TEST_WORDQUICK_TSV"],
          FileManager.default.fileExists(atPath: path) else { return }
    guard let table = WordQuickTable(contentsOf: path) else {
        check(false, "generated word quick TSV failed to load")
        return
    }
    checkEqual(table.codeLength, 4, "generated word quick code length 4")
    check(table.codeCount > 60000 && table.wordCount > 80000,
          "generated 4-code/100 table contains expected volume")
    check(table.lookup("aaaa").contains("不鏽鋼杯"), "generated table lookup keeps top word")
}
