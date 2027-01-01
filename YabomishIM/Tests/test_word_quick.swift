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
    checkEqual(WordQuickPattern.normalized("xxxx"), "HHHH", "invalid pattern falls back to default HHHH")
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

func testWordQuickHybridWithCIN() {
    let table = WordQuickTable(entries: [
        "abhh": ["詞甲", "詞乙"],
        "caoo": ["中華民國"],
    ], codeLength: 4)
    check(table.hasPrefix("ab"), "word quick prefix ab tracked")
    check(table.hasPrefix("cao"), "word quick prefix cao tracked")
    check(!table.hasPrefix("abhh"), "exact 4-letter code is not a strict prefix")
    check(!table.hasPrefix("zz"), "unrelated prefix is absent")

    let cinPath = NSTemporaryDirectory() + "yabomish-wordquick-cin-\(UUID().uuidString).cin"
    defer { try? FileManager.default.removeItem(atPath: cinPath) }
    let keys = (97...122).compactMap { v in UnicodeScalar(v).map { "\(Character($0)) \(Character($0))" } }
        .joined(separator: "\n")
    let cin = """
    %gen_inp
    %cname Test
    %selkey 1234567890
    %keyname begin
    \(keys)
    %keyname end
    %chardef begin
    a 好
    ab 哈
    ab 蛤
    abv 黑
    abhh 字
    caop 鬼
    %chardef end
    """
    try? cin.write(toFile: cinPath, atomically: true, encoding: .utf8)
    let cinTable = CINTable()
    cinTable.load(cinPath: cinPath)
    let engine = InputEngine(cinTable: cinTable)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.setWordQuickMode(enabled: true, table: table)

    // Ordinary CIN prefixes still work: at 1 letter and at 2 letters before word length.
    engine.handleLetter("a")
    check(engine.currentCandidates.contains("好"),
          "ordinary CIN candidates at 1-letter prefix remain available")
    engine.handleLetter("b")
    checkEqual(engine.composing, "ab", "ordinary CIN code ab composes normally")
    check(engine.currentCandidates.contains("哈"), "ordinary CIN candidate at ab remains visible")

    // VRSF must not bypass ordinary CIN prefix extension.
    check(!engine.handleVRSF("v"), "v does not select candidate while abv is a CIN prefix")
    engine.handleLetter("v")
    checkEqual(engine.composing, "abv", "v extends ordinary CIN code")
    checkEqual(engine.currentCandidates.first, "黑", "extended CIN code resolves to 黑")
    engine.handleEscape()

    // At 4 letters, colliding CIN char comes first and word candidates follow.
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["字", "詞甲", "詞乙"],
               "hybrid candidates keep CIN char first then append word candidates")
    engine.handleSpace()
    checkEqual(mock.commits.last, "字", "space commits ordinary CIN char first on collision")

    // Word-only code has no CIN candidate and still uses top word on Space.
    for ch in "caoo" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["中華民國"], "word-only code returns word candidates")
    engine.handleSpace()
    checkEqual(mock.commits.last, "中華民國", "space commits word for non-CIN code")

    // Selecting a word candidate at 4 letters still works alongside CIN.
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    engine.selectCandidate(at: 1)
    checkEqual(mock.commits.last, "詞甲", "candidate selection reaches appended word")
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    check(engine.handleVRSF("v"), "v selects second hybrid candidate at word length")
    checkEqual(mock.commits.last, "詞甲", "v commits appended word")
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    engine.handleLetter("x")
    checkEqual(mock.commits.last, "字", "overlong 5th letter commits first hybrid candidate")
    checkEqual(engine.composing, "x", "overlong fifth letter starts next code")
    engine.handleEscape()

    // Backspace from 4 to 3 drops word candidates but keeps ordinary CIN behavior.
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    engine.handleBackspace()
    checkEqual(engine.composing, "abh", "backspace shortens hybrid code")
    check(engine.currentCandidates.isEmpty, "partial 3-letter code drops word candidates")
    engine.handleEscape()

    // Disabling word quick leaves ordinary CIN characters intact.
    engine.setWordQuickMode(enabled: false)
    for ch in "abhh" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["字"], "ordinary CIN exact lookup after disabling word quick")
    engine.handleSpace()
    checkEqual(mock.commits.last, "字", "ordinary CIN commits after disabling")
}

func testOptionalRealCINWordQuickHybrid() {
    guard let cinPath = ProcessInfo.processInfo.environment["YABOMISH_TEST_REAL_CIN"],
          let tablePath = ProcessInfo.processInfo.environment["YABOMISH_TEST_WORDQUICK_TSV"],
          let table = WordQuickTable(contentsOf: tablePath),
          !table.lookup("aaaa").isEmpty else { return }
    let cinTable = CINTable()
    cinTable.load(cinPath: cinPath)
    guard !cinTable.isEmpty else {
        check(false, "real CIN table failed to load for hybrid smoke test")
        return
    }
    let engine = InputEngine(cinTable: cinTable)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    engine.setWordQuickMode(enabled: true, table: table)

    // Real ordinary CIN character (code a) must still work with word quick on.
    let aExpect = cinTable.lookup("a")
    engine.handleLetter("a")
    check(!engine.currentCandidates.isEmpty, "real CIN single-letter candidate exists")
    engine.handleSpace()
    guard let aComm = mock.commits.last else {
        check(false, "real CIN single-letter space did not commit")
        return
    }
    check(aExpect.contains(aComm), "real CIN single-letter commit is a CIN candidate")

    // Real ordinary 2-letter CIN code (ab) must still work.
    let abExpect = cinTable.lookup("ab")
    engine.handleLetter("a"); engine.handleLetter("b")
    checkEqual(engine.composing, "ab", "real CIN 2-letter code composes")
    check(engine.currentCandidates.contains(where: { abExpect.contains($0) }),
          "real CIN 2-letter candidates present with word quick on")
    engine.handleSpace()
    check(abExpect.contains(mock.commits.last ?? ""), "real CIN 2-letter commit is a CIN candidate")

    // Real HHHH word quick code with no exact CIN candidate (aaaa) returns word candidates.
    for ch in "aaaa" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, table.lookup("aaaa"),
               "real word-only 4-code returns word quick list ahead of fuzzy matches")
    engine.handleSpace()
    checkEqual(mock.commits.last, table.lookup("aaaa").first, "real word quick Space commits top word")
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
    check(!table.lookup("aaaa").isEmpty, "generated table lookup returns aaaa candidates")
}
