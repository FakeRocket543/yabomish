import Foundation

// Golden collision matrix for #84 unified candidate pipeline.
// Covers: user shortcut / user snippet / builtin+plugin snippet vs CIN vs
// word-quick vs pin vs fuzzy, plus VRSF over the final merged list.

private struct MatrixPrefs: IMEPreferences {
    var fuzzyMatch = false
    var autoCommit = false
    var suggestEnabled = false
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

    init(fuzzyMatch: Bool = false, autoCommit: Bool = false) {
        self.fuzzyMatch = fuzzyMatch
        self.autoCommit = autoCommit
    }

    func domainEnabled(_ key: String) -> Bool { false }
    func domainPriority(_ key: String) -> Int { 0 }
}

private func matrixTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-matrix-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

private func matrixCINTable(chardef: String) -> CINTable {
    let path = NSTemporaryDirectory() + "yabomish-matrix-cin-\(UUID().uuidString).cin"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let keys = (97...122).compactMap { value -> String? in
        guard let scalar = UnicodeScalar(value) else { return nil }
        let ch = Character(scalar)
        return "\(ch) \(ch)"
    }.joined(separator: "\n")
    let content = """
    %gen_inp
    %cname Matrix
    %selkey 1234567890
    %keyname begin
    \(keys)
    %keyname end
    %chardef begin
    \(chardef)
    %chardef end
    """
    try? content.write(toFile: path, atomically: true, encoding: .utf8)
    let table = CINTable()
    table.load(cinPath: path)
    return table
}

private func matrixFixedSnippets(_ entries: [(code: String, text: String, source: CandidateSnippetSource)]) -> UserSnippets {
    UserSnippets(fixedSnippets: entries)
}

private func matrixCINItems(_ texts: [String]) -> [CandidateItem] {
    CandidateItem.cinItems(texts)
}

private func matrixWordItems(_ texts: [String]) -> [CandidateItem] {
    CandidateItem.wordItems(texts)
}

private func matrixSnippetItem(_ code: String, _ text: String, _ source: CandidateSnippetSource) -> CandidateItem {
    CandidateItem.snippetItem(code: code, expansion: text, display: "📝 \(text)", source: source)
}

// MARK: - Resolver golden matrix

func testCandidateCollisionMatrixResolver() {
    let cin = matrixCINItems(["甲", "乙"])
    let words = matrixWordItems(["詞甲", "詞乙"])
    let fuzzy = CandidateItem.cinItems(["鬼", "神"], tier: .fuzzyCIN)

    let userShortcut = matrixSnippetItem("abcd", "USER-SHORT", .userShortcut)
    let userSnippet = matrixSnippetItem("abcd", "USER-SNIP", .userSnippet)
    let builtin = matrixSnippetItem("abcd", "BUILTIN", .builtin)
    let plugin = matrixSnippetItem("abcd", "PLUGIN", .plugin)
    let command = matrixSnippetItem("abcd", "COMMAND", .command)

    // Tier classification: user shortcut/user snippet/commands are Tier 1,
    // built-in/plugin snippets are Tier 2.
    checkEqual(userShortcut.tier, .userShortcut, "user shortcut is Tier 1")
    checkEqual(userSnippet.tier, .userShortcut, "user snippet is Tier 1")
    checkEqual(command.tier, .userShortcut, "commands text snippet is Tier 1 (user-authored)")
    checkEqual(builtin.tier, .builtinSnippet, "builtin snippet is Tier 2")
    checkEqual(plugin.tier, .builtinSnippet, "plugin snippet is Tier 2")
    checkEqual(userShortcut.kind, .snippet, "user shortcut kind is snippet")
    checkEqual(userShortcut.key, "snippet:abcd", "snippet key includes kind+code")
    checkEqual(userShortcut.payload, "USER-SHORT", "snippet payload is expansion, not display")
    checkEqual(userShortcut.display, "📝 USER-SHORT", "snippet display is panel text")
    checkEqual(cin[0].key, "char:甲", "CIN char key is kind+text")
    checkEqual(words[0].key, "word:詞甲", "word-quick key is kind+text")

    // Matrix 1: snippets (Tier 1 then Tier 2) > exact CIN (Tier 4) > word-quick (Tier 5);
    // fuzzy is suppressed whenever exact CIN or word-quick exists.
    let snippets = [userShortcut, userSnippet, builtin, plugin]
    var resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: snippets, pinnedKeys: [], cinExact: cin, wordQuick: words, cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display),
               ["📝 USER-SHORT", "📝 USER-SNIP", "📝 BUILTIN", "📝 PLUGIN", "甲", "乙", "詞甲", "詞乙"],
               "no pin: shortcuts > snippets > CIN > word; fuzzy dropped")
    checkEqual(resolved.map(\.key),
               ["snippet:abcd", "snippet:abcd", "snippet:abcd", "snippet:abcd",
                "char:甲", "char:乙", "word:詞甲", "word:詞乙"],
               "resolved keys keep kind+text")
    checkEqual(resolved[4].tier, .cinExact, "unpinned CIN tier 4")
    checkEqual(resolved[6].tier, .wordQuick, "unpinned word tier 5")

    // Matrix 2: pins are Tier 3; explicit pin order crosses provider boundaries,
    // and pins never override Tier 1/2 snippets.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: snippets, pinnedKeys: ["word:詞乙", "char:甲"], cinExact: cin,
        wordQuick: words, cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display),
               ["📝 USER-SHORT", "📝 USER-SNIP", "📝 BUILTIN", "📝 PLUGIN",
                "詞乙", "甲", "乙", "詞甲"],
               "pin order: pinned word then pinned CIN; snippets stay ahead")
    checkEqual(resolved[4].tier, .pinned, "pinned word is Tier 3")
    checkEqual(resolved[4].key, "word:詞乙", "pinned word key preserved")
    checkEqual(resolved[5].tier, .pinned, "pinned CIN is Tier 3")
    checkEqual(resolved[6].tier, .cinExact, "unpinned CIN remains Tier 4 after pinned layer")

    // Matrix 3: legacy plain-string pin migrates to .char key and only pins CIN.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [userShortcut], pinnedKeys: ["乙"], cinExact: cin,
        wordQuick: words, cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display), ["📝 USER-SHORT", "乙", "甲", "詞甲", "詞乙"],
               "legacy plain pin migrates as char:乙; shortcut unaffected")
    checkEqual(resolved[1].key, "char:乙", "legacy pin key normalized to char:")

    // Matrix 4: a pinned CIN/word cannot jump ahead of Tier 1/2, even if the pin
    // list targets a snippet key or puts a word first while a shortcut exists.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [userShortcut, builtin], pinnedKeys: ["snippet:abcd", "word:詞乙"],
        cinExact: cin, wordQuick: words, cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display),
               ["📝 USER-SHORT", "📝 BUILTIN", "詞乙", "甲", "乙", "詞甲"],
               "pin cannot beat shortcuts; snippet pin key ignored")
    checkEqual(resolved[2].key, "word:詞乙", "word pin placed after snippets")

    // Matrix 5: word-quick only + fuzzy provider => fuzzy is NOT emitted.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [userShortcut], pinnedKeys: ["word:詞甲"], cinExact: [],
        wordQuick: words, cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display), ["📝 USER-SHORT", "詞甲", "詞乙"],
               "word-only exact suppresses fuzzy; pinned word first among words")

    // Matrix 6: no exact CIN and no word-quick => fuzzy allowed at Tier 6.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [userShortcut], pinnedKeys: [], cinExact: [],
        wordQuick: [], cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display), ["📝 USER-SHORT", "鬼", "神"],
               "fuzzy only when no exact CIN and no word quick; stays after snippets")
    checkEqual(resolved[1].tier, .fuzzyCIN, "fuzzy is Tier 6")
    checkEqual(resolved[1].key, "char:鬼", "fuzzy char uses .char key for pin compatibility")

    // Matrix 7: exact CIN present, no word => fuzzy suppressed.
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [], pinnedKeys: [], cinExact: cin, wordQuick: [], cinFuzzy: fuzzy))
    checkEqual(resolved.map(\.display), ["甲", "乙"], "exact CIN suppresses fuzzy")

    // Matrix 8: identical text from CIN + word de-duplicates with CIN first;
    // pinning the word key promotes that word item ahead of the CIN duplicate.
    let overlappingWords = matrixWordItems(["甲", "詞乙"])
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [], pinnedKeys: [], cinExact: matrixCINItems(["甲"]),
        wordQuick: overlappingWords, cinFuzzy: []))
    checkEqual(resolved.map(\.display), ["甲", "詞乙"], "unpinned duplicate keeps CIN first")
    checkEqual(resolved[0].key, "char:甲", "unpinned duplicate identity is char")
    resolved = CandidateResolver.resolve(code: "abcd", providers: CandidateProviders(
        snippets: [], pinnedKeys: ["word:甲"], cinExact: matrixCINItems(["甲"]),
        wordQuick: overlappingWords, cinFuzzy: []))
    checkEqual(resolved.map(\.display), ["甲", "詞乙"], "pinned word duplicate does not duplicate display")
    checkEqual(resolved[0].key, "word:甲", "pinned word identity wins duplicate")
    checkEqual(resolved[0].tier, .pinned, "pinned duplicate word is Tier 3")
}

// MARK: - UserSnippets provenance

func testCandidateCollisionMatrixSnippetSourceTiers() {
    let snippets = UserSnippets(fixedSnippets: [
        (code: "aaaa", text: "BUILTIN", source: .builtin),
        (code: "bbbb", text: "PLUGIN", source: .plugin),
        (code: "cccc", text: "COMMAND", source: .command),
        (code: "dddd", text: "USER", source: .userSnippet),
        (code: "eeee", text: "SHORT", source: .userShortcut),
        // Later user source overrides earlier built-in source.
        (code: "aaaa", text: "USER-OVERRIDE", source: .userSnippet),
    ])
    let provider: CandidateSnippetProviding = snippets

    checkEqual(snippets.expansion(for: "bbbb"), "PLUGIN", "plugin expansion still accessible")
    checkEqual(snippets.source(for: "bbbb"), .plugin, "plugin provenance recorded")
    checkEqual(snippets.source(for: "cccc"), .command, "commands provenance recorded")
    checkEqual(snippets.source(for: "dddd"), .userSnippet, "user snippet provenance recorded")
    checkEqual(snippets.source(for: "eeee"), .userShortcut, "user shortcut provenance recorded")
    checkEqual(snippets.source(for: "aaaa"), .userSnippet, "later user source overrides provenance")
    checkEqual(snippets.expansion(for: "aaaa"), "USER-OVERRIDE", "later user source overrides expansion")
    checkEqual(snippets.display(for: "aaaa"), "📝 USER-OVERRIDE", "display API preserved")
    check(snippets.hasPrefix("bb"), "snippet prefix API preserved")
    checkEqual(provider.source(for: "bbbb")?.tier, .builtinSnippet, "builtin/plugin map to Tier 2")
    checkEqual(provider.source(for: "dddd")?.tier, .userShortcut, "user snippet maps to Tier 1")
    checkEqual(provider.source(for: "eeee")?.tier, .userShortcut, "user shortcut maps to Tier 1")
}

// MARK: - Engine integration: Space/VRSF/numeric/pin/word/CIN/fuzzy

private func matrixEngineFixture(snippets: UserSnippets,
                                 words: [String: [String]],
                                 fuzzyMatch: Bool = false) -> (InputEngine, FreqTracker, String) {
    let cin = matrixCINTable(chardef: """
    abcd 字
    wxyz 另
    saaa 鬼
    """)
    let trackerDir = matrixTempDir("engine")
    let tracker = FreqTracker(dir: trackerDir)
    let table = WordQuickTable(entries: words, codeLength: 4)
    let engine = InputEngine(cinTable: cin, freqTracker: tracker,
                             prefs: MatrixPrefs(fuzzyMatch: fuzzyMatch), snippets: snippets)
    engine.setWordQuickMode(enabled: true, table: table)
    return (engine, tracker, trackerDir)
}

private func matrixType(_ engine: InputEngine, _ code: String) {
    for ch in code { engine.handleLetter(String(ch)) }
}

func testCandidateCollisionMatrixEngineVRSFAndPayloads() {
    let snippets = matrixFixedSnippets([
        (code: "abcd", text: "USER-EXPAND", source: .userShortcut),
        (code: "wxyz", text: "BUILTIN-EXPAND", source: .builtin),
    ])
    let (engine, tracker, trackerDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["abcd": ["詞甲", "詞乙"]])
    defer { try? FileManager.default.removeItem(atPath: trackerDir) }
    let mock = MockEngineDelegate()
    engine.delegate = mock

    // Shortcut vs CIN vs word-quick collision: Tier1 shortcut > CIN > word.
    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["📝 USER-EXPAND", "字", "詞甲", "詞乙"],
               "shortcut beats CIN and word-quick at same code")
    engine.handleSpace()
    checkEqual(mock.commits.last, "USER-EXPAND", "Space commits shortcut expansion payload")
    check(engine.composing.isEmpty, "Space clears composing after shortcut")

    // Numeric/mouse/selectCandidate uses the same merged indexes: index 1 = CIN, index 2 = word.
    matrixType(engine, "abcd")
    engine.selectCandidate(at: 1)
    checkEqual(mock.commits.last, "字", "numeric/mouse index 1 commits CIN char")
    matrixType(engine, "abcd")
    engine.selectCandidate(at: 2)
    checkEqual(mock.commits.last, "詞甲", "numeric/mouse index 2 commits first word")

    // VRSF selects final merged list indexes 2..5: v=1 (字), r=2 (詞甲), s=3 (詞乙).
    matrixType(engine, "abcd")
    check(engine.handleVRSF("v"), "VRSF v intercepts at shortcut+CIN+word code")
    checkEqual(mock.commits.last, "字", "VRSF v selects final index 1 (CIN char)")
    matrixType(engine, "abcd")
    check(engine.handleVRSF("r"), "VRSF r selects final index 2")
    checkEqual(mock.commits.last, "詞甲", "VRSF r selects final index 2 (first word)")
    matrixType(engine, "abcd")
    check(engine.handleVRSF("s"), "VRSF s selects final index 3")
    checkEqual(mock.commits.last, "詞乙", "VRSF s selects final index 3 (second word)")
    matrixType(engine, "abcd")
    check(!engine.handleVRSF("f"), "VRSF f declines when final list has no index 4")
    engine.handleEscape()

    // Built-in snippet is Tier 2 above CIN; pin cannot override Tier 2.
    tracker.pin(code: "wxyz", chars: ["另"])
    matrixType(engine, "wxyz")
    checkEqual(engine.currentCandidates, ["📝 BUILTIN-EXPAND", "另"],
               "builtin snippet stays ahead of pinned CIN")
    engine.handleSpace()
    checkEqual(mock.commits.last, "BUILTIN-EXPAND", "Space commits builtin snippet expansion")
    checkEqual(tracker.pinnedKeys(forCode: "wxyz"), ["char:另"],
               "legacy chars pin stored as .char key")
    checkEqual(tracker.pinnedChars(forCode: "wxyz"), ["另"], "legacy pinnedChars API preserved")
}

func testCandidateCollisionMatrixEnginePinCrossProvider() {
    let snippets = matrixFixedSnippets([
        (code: "abcd", text: "USER-EXPAND", source: .userShortcut),
    ])
    let (engine, tracker, trackerDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["abcd": ["詞甲", "詞乙"]])
    defer { try? FileManager.default.removeItem(atPath: trackerDir) }
    let mock = MockEngineDelegate()
    engine.delegate = mock

    // Pin a word-quick candidate: Tier3 word moves ahead of Tier4 CIN but never
    // ahead of the Tier1 shortcut.
    tracker.pin(code: "abcd", keys: ["word:詞乙"])
    checkEqual(tracker.pinnedKeys(forCode: "abcd"), ["word:詞乙"], "word pin key persisted")
    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["📝 USER-EXPAND", "詞乙", "字", "詞甲"],
               "pinned word elevates over CIN; shortcut remains first")
    check(engine.handleVRSF("v"), "VRSF v at pinned code")
    checkEqual(mock.commits.last, "詞乙", "VRSF v selects final merged index 1 (pinned word)")

    // Same final merged list via selectCandidate at index 1.
    matrixType(engine, "abcd")
    engine.selectCandidate(at: 1)
    checkEqual(mock.commits.last, "詞乙", "numeric/mouse index 1 selects pinned word")

    // Pin order across providers: pinned CIN then pinned word follows explicit pin order,
    // then unpinned CIN, then unpinned word.
    tracker.pin(code: "abcd", keys: ["char:字", "word:詞乙"])
    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["📝 USER-EXPAND", "字", "詞乙", "詞甲"],
               "two-provider pin order preserved after shortcut")
    check(engine.handleVRSF("v"), "VRSF v with char+word pins")
    checkEqual(mock.commits.last, "字", "VRSF v selects final index 1 (pinned CIN)")
    matrixType(engine, "abcd")
    check(engine.handleVRSF("r"), "VRSF r with char+word pins")
    checkEqual(mock.commits.last, "詞乙", "VRSF r selects final index 2 (pinned word)")

    // Legacy pin(chars:) only pins CIN chars and stores migrated .char keys.
    tracker.unpin(code: "abcd")
    tracker.pin(code: "abcd", chars: ["字"])
    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["📝 USER-EXPAND", "字", "詞甲", "詞乙"],
               "legacy char pin keeps CIN before unpinned words")
    check(engine.handleVRSF("v"), "VRSF v with legacy char pin")
    checkEqual(mock.commits.last, "字", "VRSF v selects pinned CIN index 1")
    engine.handleEscape()
}

func testCandidateCollisionMatrixPinModeCrossProvider() {
    // User-facing PIN mode picks a word-quick candidate and stores a `.word`
    // key; the pinned word then leads the Tier 3 layer ahead of CIN.
    let (engine, tracker, trackerDir) = matrixEngineFixture(
        snippets: matrixFixedSnippets([]),
        words: ["abcd": ["詞甲", "詞乙"]])
    defer { try? FileManager.default.removeItem(atPath: trackerDir) }
    let mock = MockEngineDelegate()
    engine.delegate = mock

    engine._isPinMode = true
    engine._pinCode = ""
    engine._pinPicked = []
    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["字", "詞甲", "詞乙"],
               "PIN mode lists CIN + word-quick provider candidates")
    engine.selectCandidate(at: 1) // 詞甲
    checkEqual(engine._pinPicked, ["詞甲"], "PIN mode picked word display text")
    engine.handleSpace() // confirm pin
    checkEqual(tracker.pinnedKeys(forCode: "abcd"), ["word:詞甲"],
               "PIN mode confirmation stores typed word key")
    check(!engine._isPinMode, "PIN mode exited after confirmation")

    matrixType(engine, "abcd")
    checkEqual(engine.currentCandidates, ["詞甲", "字", "詞乙"],
               "pinned word leads merged list ahead of CIN")
    check(engine.handleVRSF("v"), "VRSF v after PIN mode word pin")
    checkEqual(mock.commits.last, "字", "VRSF v selects final index 1 (CIN behind pinned word)")
    engine.handleEscape()
}

func testCandidateCollisionMatrixEngineFuzzy() {
    // Word quick table contains aaaa => exact word wins and fuzzy CIN is suppressed.
    let snippets = matrixFixedSnippets([])
    let (wordEngine, wordTracker, wordDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["aaaa": ["詞甲"]],
        fuzzyMatch: true)
    let wordMock = MockEngineDelegate()
    wordEngine.delegate = wordMock
    matrixType(wordEngine, "aaaa")
    checkEqual(wordEngine.currentCandidates, ["詞甲"],
               "word-quick exact suppresses fuzzy CIN even with fuzzy enabled")
    check(!wordEngine.currentCandidates.contains("鬼"), "fuzzy 鬼 absent when word quick matches")
    wordEngine.selectCandidate(at: 0)
    checkEqual(wordMock.commits.last, "詞甲", "word quick commits over fuzzy path")
    wordEngine.handleEscape()
    _ = wordTracker
    try? FileManager.default.removeItem(atPath: wordDir)

    // Word quick active but no exact word for aaaa => fuzzy CIN fallback appears (Tier 6).
    let (fuzzyEngine, _, fuzzyDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["yyyy": ["詞"]],
        fuzzyMatch: true)
    let fuzzyMock = MockEngineDelegate()
    fuzzyEngine.delegate = fuzzyMock
    matrixType(fuzzyEngine, "aaaa")
    checkEqual(fuzzyEngine.currentCandidates, ["鬼"],
               "no exact CIN + no word quick => fuzzy CIN candidate")
    fuzzyEngine.selectCandidate(at: 0)
    checkEqual(fuzzyMock.commits.last, "鬼", "fuzzy CIN commit payload works")
    fuzzyEngine.handleEscape()

    // Fuzzy disabled: no candidate fallback.
    let (noFuzzyEngine, _, noFuzzyDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["yyyy": ["詞"]],
        fuzzyMatch: false)
    matrixType(noFuzzyEngine, "aaaa")
    check(noFuzzyEngine.currentCandidates.isEmpty, "fuzzy disabled leaves no candidates")
    try? FileManager.default.removeItem(atPath: fuzzyDir)
    try? FileManager.default.removeItem(atPath: noFuzzyDir)
}

func testCandidateCollisionMatrixPersistenceConversionAndWarnings() {
    // P0 regression: typed pin keys must survive a SQLite reload, not decompose into chars.
    let persistDir = matrixTempDir("pin-persist")
    defer { try? FileManager.default.removeItem(atPath: persistDir) }
    let tracker1 = FreqTracker(dir: persistDir)
    tracker1.pin(code: "abcd", keys: ["word:詞乙", "char:字"])
    let tracker2 = FreqTracker(dir: persistDir)
    checkEqual(tracker2.pinnedKeys(forCode: "abcd"), ["word:詞乙", "char:字"],
               "typed pin keys/order survive SQLite reload")
    checkEqual(tracker2.pinnedChars(forCode: "abcd"), ["詞乙", "字"],
               "legacy pinnedChars projection after reload")
    tracker2.pin(code: "abcd", keys: ["char:體"])
    let tracker3 = FreqTracker(dir: persistDir)
    checkEqual(tracker3.pinnedKeys(forCode: "abcd"), ["char:體"],
               "single typed char pin survives second reload")
    // Legacy bare-character row still decodes as char key.
    checkEqual(FreqStore.decodePinnedKeys("甲乙"), ["甲", "乙"], "legacy bare row decode")
    checkEqual(FreqStore.decodePinnedKeys(FreqStore.encodePinnedKeys(["word:詞乙", "char:甲"])),
               ["word:詞乙", "char:甲"], "encoded typed keys round-trip")

    // P2 regression: pin created on raw 體 must match converted 体 in .ts mode.
    let cin = matrixCINTable(chardef: "abcd 甲\nabcd 體")
    cin.setCharMapsForTesting(t2s: ["體": "体"], s2t: [:])
    let snippets = matrixFixedSnippets([])
    let convDir = matrixTempDir("pin-convert")
    defer { try? FileManager.default.removeItem(atPath: convDir) }
    let convTracker = FreqTracker(dir: convDir)
    let convEngine = InputEngine(cinTable: cin, freqTracker: convTracker, prefs: MatrixPrefs())
    convTracker.pin(code: "abcd", keys: ["char:體"])
    convEngine._inputMode = .ts
    for ch in "abcd" { convEngine.handleLetter(String(ch)) }
    checkEqual(convEngine.currentCandidates, ["体", "甲"],
               "raw 體 pin matches transformed 体 and moves it ahead of 甲")
    convEngine.handleEscape()

    // P2 regression: PIN mode pick keeps its kind even if further typing changes candidates.
    let (engine, tracker, trackerDir) = matrixEngineFixture(
        snippets: snippets,
        words: ["abcd": ["詞甲", "詞乙"]])
    defer { try? FileManager.default.removeItem(atPath: trackerDir) }
    engine._isPinMode = true
    engine._pinCode = ""
    engine._pinPicked = []
    engine._pinPickedKeys = []
    matrixType(engine, "abcd")
    engine.selectCandidate(at: 1) // 詞甲 (word)
    engine.handleLetter("x")
    engine.handleSpace()
    checkEqual(tracker.pinnedKeys(forCode: "abcdx"), ["word:詞甲"],
               "PIN mode preserves picked word kind after candidate list changes")
    check(!engine._isPinMode, "PIN mode exits after mutated-list confirmation")
    engine.handleEscape()

    // P2 conflict warning helper: shortcut wins, conflict is reported, nothing blocks.
    let wqPath = matrixTempDir("conflicts") + "/word_quick.tsv"
    defer { try? FileManager.default.removeItem(atPath: (wqPath as NSString).deletingLastPathComponent) }
    try? "# header\nabcd\t詞甲\t0.9\nxyz\t詞乙\t0.5\n".write(toFile: wqPath, atomically: true, encoding: .utf8)
    checkEqual(ShortcutWordQuickConflicts.conflicts(shortcutCodes: ["ABCD", "zzzz"], wordQuickPath: wqPath),
               ["ABCD"], "shortcut vs word-quick conflict reported case-insensitively")
    check(ShortcutWordQuickConflicts.conflicts(shortcutCodes: ["zzzz"], wordQuickPath: wqPath).isEmpty,
          "non-conflicting shortcut no warning")
}
