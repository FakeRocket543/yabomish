import Foundation

private func writeAdvancedFixture(_ content: String) -> String {
    let base = NSTemporaryDirectory() + "yabomish-cin-adv-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    let path = base + "/test.cin"
    try? content.write(toFile: path, atomically: true, encoding: .utf8)
    return path
}

private func advancedCIN(spaceStyle: Int, quickDirective: String = "%quick") -> String {
    return """
    %gen_inp
    %cname 測試表
    %selkey 1234567890
    %endkey -
    %space_style \(spaceStyle)
    %keyname begin
    a a
    b b
    c c
    , ,
    - -
    q q
    %keyname end
    \(quickDirective) begin
    ab 昌晶
    , 火米
    q 甲乙
    \(quickDirective) end
    %chardef begin
    a 甲
    ab 昌
    ab 晶
    abc 森
    , 火
    - 符
    %chardef end
    """
}

func testCINAdvancedMetadata() {
    let path = writeAdvancedFixture(advancedCIN(spaceStyle: 4))
    defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: path).deletingLastPathComponent().path) }
    let table = CINTable()
    table.load(cinPath: path)
    checkEqual(table.maxCodeLength, 3, "advanced fixture maxCodeLength 3")
    checkEqual(table.selKeys, Array("1234567890"), "%selkey parsed")
    checkEqual(table.endKeys, ["-"], "non-digit %endkey parsed")
    checkEqual(table.spaceStyle, 4, "%space_style 4 parsed")
    check(table.keyNameKeys.contains("-") && table.keyNameKeys.contains(","), "%keyname parsed")
    check(table.hasQuickLists, "%quick parsed and marked present")
    checkEqual(table.quickCandidates(for: "ab"), ["昌", "晶"], "%quick list for ab")
    checkEqual(table.quickCandidates(for: ","), ["火", "米"], "%quick list for punctuation code")
    checkEqual(table.quickCandidates(for: "q"), ["甲", "乙"], "%quick list for quick-only code")
    checkEqual(table.quickCandidates(for: "missing"), [], "missing quick code empty")

    let quickKeyPath = writeAdvancedFixture(advancedCIN(spaceStyle: 4, quickDirective: "%quickkey"))
    defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: quickKeyPath).deletingLastPathComponent().path) }
    let quickKeyTable = CINTable()
    quickKeyTable.load(cinPath: quickKeyPath)
    checkEqual(quickKeyTable.quickCandidates(for: "ab"), ["昌", "晶"], "%quickkey alias parsed")

    // Style 4 ("nofull"): unique full-length code must not auto-commit.
    let engine = InputEngine(cinTable: table)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    for ch in "abc" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "abc", "space_style 4 keeps unique full code composing")
    checkEqual(engine.currentCandidates, ["森"], "space_style 4 shows unique candidate")
    engine.handleSpace()
    checkEqual(mock.commits.last, "森", "space commits in style 4")
    engine.handleEscape()

    // %quick items stay separate from selectable candidates (gcin quick preview semantics).
    engine.handleLetter("q")
    checkEqual(engine.composing, "q", "quick-only code composes")
    check(engine.currentCandidates.isEmpty, "%quick preview not mixed into selectable candidates")
    checkEqual(table.lookup("q"), [], "quick-only code has no normal chardef candidate")
    engine.handleEscape()

    // Non-digit %endkey selects candidates when showing.
    for ch in "ab" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["昌", "晶"], "ab candidates for endkey selection")
    check(engine.shouldSelectCandidateKey("-"), "non-digit endkey selects while candidates show")
    check(engine.shouldSelectCandidateKey("9"), "digit 9 is selkey too")
    engine.handleEscape()

    // Style 2 ("full"): unique full-length code auto-sends (existing Array30 behavior).
    let style2Path = writeAdvancedFixture(advancedCIN(spaceStyle: 2))
    defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: style2Path).deletingLastPathComponent().path) }
    let style2Table = CINTable()
    style2Table.load(cinPath: style2Path)
    let engine2 = InputEngine(cinTable: style2Table)
    let mock2 = MockEngineDelegate()
    engine2.delegate = mock2
    for ch in "abc" { engine2.handleLetter(String(ch)) }
    check(mock2.commits.contains("森"), "space_style 2 auto-sends unique full-length code")
    check(engine2.composing.isEmpty, "space_style 2 clears composing after auto-send")

    // Header parser cap: a huge comment line / quick cap must not crash or hang.
    let big = String(repeating: "x", count: 200_000)
    let bigPath = writeAdvancedFixture("%gen_inp\n# \(big)\n%chardef begin\na 甲\n%chardef end\n")
    defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: bigPath).deletingLastPathComponent().path) }
    let bigTable = CINTable()
    bigTable.load(cinPath: bigPath)
    checkEqual(bigTable.lookup("a"), ["甲"], "large header line still loads chardef")

    // #117: shortcut validation follows active table max code length.
    checkEqual(AIConfigValidation.shortcutCodeLength(for: ["abcd"]), 4...4, "4-code table shortcut range")
    checkEqual(AIConfigValidation.shortcutCodeLength(for: ["abcde"]), 4...5, "5-code table shortcut range")
    check(AIConfigValidation.shortcutCodeStatus("abcde", cinCodes: ["zzzzz"], commandKeys: [],
                                                existingShortcut: false) == .usable,
          "5-code shortcut accepted on 5-code table")
    check(AIConfigValidation.shortcutCodeStatus("abcde", cinCodes: ["abcd", "abc"], commandKeys: [],
                                                existingShortcut: false) == .tooLong,
          "5-code shortcut rejected on 4-code table")
}
