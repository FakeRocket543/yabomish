import Foundation

private func makeArray30Fixture() -> String {
    let base = NSTemporaryDirectory() + "yabomish-array30-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    let cin = """
    %gen_inp
    %ename Array30
    %cname 行列30
    %selkey 1234567890
    %endkey 1234567890
    %space_style 2
    %keyname begin
    , ,
    . .
    ; ;
    / /
    a a
    w w
    1 1
    2 2
    %keyname end
    %phase_auto_skip_endkey
    %flag_disp_full_match
    %flag_disp_partial_match
    %chardef begin
    a 日
    ab 昌
    abc 晶
    abcd 明
    abcde 盟
    abcde 蒙
    abcfg 霸
    , 火
    . 水
    ; 木
    / 土
    w 王
    w1 壹
    w2 貳
    %chardef end
    """
    try? cin.write(toFile: CINTableProfile.array30.cinPath(baseDir: base),
                   atomically: true, encoding: .utf8)
    return base
}

func testArray30ProfileAndRouting() {
    let base = makeArray30Fixture()
    defer { try? FileManager.default.removeItem(atPath: base) }

    check(CINTableProfile.all.contains(where: { $0.id == "array30" }), "array30 profile registered")
    checkEqual(CINTableProfile.array30.displayName, "行列30", "array30 display name")
    check(CINTableProfile.array30.composeKeys.isSuperset(of: [",", ".", ";", "/"]),
          "array30 compose keys include , . ; /")
    checkEqual(CINTableProfile.array30.commandLeader, "[[", "array30 command leader avoids comma roots")
    check(CINTableProfile.array30.allowsDigitCompose, "array30 allows w+digit extensions")

    let table = CINTable()
    table.load(profile: .array30, baseDir: base)
    checkEqual(table.tableID, "array30", "loaded table records array30 profile id")
    checkEqual(table.maxCodeLength, 5, "array30 max code length is 5")
    checkEqual(table.selKeys, Array("1234567890"), "array30 %selkey parsed")
    checkEqual(table.endKeys, Array("1234567890"), "array30 %endkey parsed")
    checkEqual(table.spaceStyle, 2, "array30 %space_style parsed as 2")
    check(table.phaseAutoSkipEndkey, "array30 %phase_auto_skip_endkey parsed")
    check(table.flagDispFullMatch && table.flagDispPartialMatch, "array30 display flags parsed")
    for ch in [",", ".", ";", "/", "a", "w", "1", "2"] {
        check(table.keyNameKeys.contains(Character(String(ch))), "array30 %keyname key \(ch) parsed")
    }
    for code in ["a", "ab", "abc", "abcd", "abcde", ",", ".", ";", "/", "w1"] {
        check(!table.lookup(code).isEmpty, "array30 code \(code) lookup non-empty")
    }
    check(table.lookup("abcde").contains("盟") && table.lookup("abcde").contains("蒙"), "5-code collision lookup")
    checkEqual(table.lookup(","), ["火"], "comma root lookup without command interception")
    checkEqual(table.lookup(";"), ["木"], "semicolon root lookup")

    let engine = InputEngine(cinTable: table)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    checkEqual(engine.activeProfile.id, "array30", "engine sees array30 profile")
    check(engine.composeKeys.isSuperset(of: [",", ".", ";", "/"]), "engine compose keys for array30")
    checkEqual(engine.commandLeader, "[[", "engine uses table-specific command leader")

    // , . ; / are compose keys for Array30 and must not trigger `,,`.
    for ch in [",", ".", ";", "/", "w"] {
        engine.handleLetter(ch)
        checkEqual(engine.composing, ch, "array30 \(ch) composes")
        checkEqual(engine.currentCandidates, table.lookup(ch), "array30 \(ch) candidates")
        check(!engine._isInCommaCommand, "array30 \(ch) does not enter comma command mode")
        engine.handleEscape()
    }
    engine.handleLetter(",")
    engine.handleSpace()
    checkEqual(mock.commits.last, "火", "space commits comma-root candidate in Array30")

    // w+digit extension must compose when the table actually has a continuing code.
    engine.handleLetter("w")
    check(engine.shouldComposeDigit("1"), "w+1 is a valid Array30 digit extension")
    check(engine.shouldComposeDigit("2"), "w+2 is a valid Array30 digit extension")
    engine.handleLetter("1")
    checkEqual(engine.composing, "w1", "w+1 composes digit extension")
    checkEqual(engine.currentCandidates, ["壹"], "w1 candidate reached")
    engine.handleSpace()
    checkEqual(mock.commits.last, "壹", "space commits w1 symbol")
    engine.handleLetter("a")
    check(!engine.shouldComposeDigit("1"), "plain 'a' does not swallow digit 1 as extension")
    engine.handleEscape()

    // Short and 5-code words: %space_style 2 sends unique full-length matches immediately,
    // while collisions wait and Space selects the first candidate.
    for ch in "abcde" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "abcde", "5-code collision keeps composing")
    check(engine.currentCandidates.contains("盟") && engine.currentCandidates.contains("蒙"),
          "5-code collision candidates")
    engine.handleSpace()
    checkEqual(mock.commits.last, "盟", "space_style 2 collision uses Space for first candidate")
    for ch in "abcfg" { engine.handleLetter(String(ch)) }
    check(mock.commits.contains("霸"), "space_style 2 auto-sends unique 5-code word")
    check(engine.composing.isEmpty, "space_style 2 clears composing after auto-send")

    // Table-specific command leader `[[` and pending prefix literal fallback.
    engine.handleLetter("[")
    checkEqual(engine.composing, "[", "first [ is pending leader")
    check(!engine._isInCommaCommand, "single [ has not entered command mode")
    engine.handleLetter("[")
    check(engine._isInCommaCommand, "double [[ enters command collecting for Array30")
    checkEqual(engine.composing, "[[", "command leader shown as [[")
    engine.handleEscape()
    check(!engine._isInCommaCommand, "escape exits command collecting")

    engine.handleLetter("[")
    engine.handleLetter("a")
    checkEqual(mock.commits.last, "[", "pending leader emits literal [ when next key is not leader")
    checkEqual(engine.composing, "a", "non-leader key still composes after literal fallback")
    checkEqual(engine.currentCandidates, ["日"], "literal fallback does not drop next key")
    engine.handleEscape()

    // Digit selection still works when no digit extension exists.
    engine.handleLetter("a")
    engine.handleLetter("b")
    checkEqual(engine.currentCandidates, ["昌"], "ab candidate available")
    check(!engine.shouldComposeDigit("1"), "ab has no 1 extension; digit remains selection/idle")
    engine.handleEscape()

    // Array30 roots include v/r/s/f: VRSF selection is disabled so they stay roots.
    check(!engine.handleVRSF("v"), "Array30 disables VRSF quick-select for root letters")

    // #117: PIN mode is table-aware and accepts a 5-code table code (no 4-code assumption).
    engine._isPinMode = true
    engine._pinCode = ""
    engine._pinPicked = []
    for ch in "abcde" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "PIN:abcde", "PIN mode accepts 5-code Array30 code")
    check(engine.currentCandidates.contains("盟"), "PIN mode lookup works at 5 codes")
    engine.handleEscape()
    engine._isPinMode = false
}
