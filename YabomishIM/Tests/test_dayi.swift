import Foundation

private func makeDayiFixture(extraChardef: String = "") -> String {
    let base = NSTemporaryDirectory() + "yabomish-dayi-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    let cin = """
    %gen_inp
    %ename Dayi
    %cname 大易
    %selkey '[]-\\6789
    %keyname begin
    0 0
    1 1
    2 2
    3 3
    4 4
    5 5
    6 6
    7 7
    8 8
    9 9
    a a
    b b
    c c
    d d
    ; ;
    , ,
    . .
    / /
    [ [
    ] ]
    \\ \\
    ` `
    - -
    ' '
    = =
    %keyname end
    %chardef begin
    0 金
    1 言
    2 牛
    3 目
    4 四
    5 王
    6 門
    7 田
    8 米
    9 足
    a 甲
    b 乙
    ab 昌
    ab 晶
    abc 森
    abcd 詞
    ab[ 花
    [ 路
    ] 街
    \\ 鎮
    ` 巷
    = 符
    ; 木
    , 火
    . 水
    / 土
    \(extraChardef)
    %chardef end
    """
    try? cin.write(toFile: CINTableProfile.dayi.cinPath(baseDir: base),
                   atomically: true, encoding: .utf8)
    return base
}

func testDayiProfileAndRouting() {
    let base = makeDayiFixture()
    defer { try? FileManager.default.removeItem(atPath: base) }

    check(CINTableProfile.all.contains(where: { $0.id == "dayi" }), "dayi profile registered")
    checkEqual(CINTableProfile.dayi.displayName, "大易", "dayi display name")
    checkEqual(CINTableProfile.dayi.commandLeader, "~~", "dayi command leader uses unused shifted tilde")
    check(CINTableProfile.dayi.composeKeys.isSuperset(of: Set("0123456789;,./[]\\`-'=")),
          "dayi compose keys include digits and punctuation roots")
    check(!CINTableProfile.dayi.allowsVRSFSelection, "dayi disables VRSF root interception")
    checkEqual(CINTableProfile.dayi.cinPath(baseDir: base), base + "/dayi.cin", "dayi isolated cin path")

    let table = CINTable()
    table.load(profile: .dayi, baseDir: base)
    checkEqual(table.tableID, "dayi", "loaded table records dayi profile id")
    checkEqual(table.maxCodeLength, 4, "dayi max code length 4")
    checkEqual(table.selKeys, Array("'[]-\\6789"), "dayi non-digit %selkey parsed")
    for ch in "0123456789" {
        check(table.keyNameKeys.contains(Character(String(ch))), "dayi keyname digit \(ch) parsed")
    }
    for ch in [";", ",", ".", "/", "[", "]", "\\", "`", "-", "'", "="] {
        check(table.keyNameKeys.contains(Character(ch)), "dayi keyname punctuation \(ch) parsed")
    }
    checkEqual(table.lookup("6"), ["門"], "digit 6 is a root with a candidate")
    checkEqual(table.lookup("0"), ["金"], "digit 0 root lookup")
    checkEqual(table.lookup("ab"), ["昌", "晶"], "2-code multi-candidate lookup")
    checkEqual(table.lookup("abc"), ["森"], "3-code lookup")
    checkEqual(table.lookup("abcd"), ["詞"], "4-code word lookup")
    checkEqual(table.lookup("["), ["路"], "[ root lookup")
    checkEqual(table.lookup("]"), ["街"], "] root lookup")
    checkEqual(table.lookup("\\"), ["鎮"], "backslash root lookup")
    checkEqual(table.lookup("`"), ["巷"], "backtick root lookup")

    let engine = InputEngine(cinTable: table)
    let mock = MockEngineDelegate()
    engine.delegate = mock
    checkEqual(engine.activeProfile.id, "dayi", "engine sees dayi profile")
    checkEqual(engine.commandLeader, "~~", "engine uses dayi command leader ~~")
    check(engine.isCommandLeaderFirstChar("~"), "tilde is first char of ~~ leader")
    check(!engine.isCommandLeaderFirstChar("|"), "pipe is not the dayi leader")

    // Digits are root keys; they compose even before any selection context.
    engine.handleLetter("6")
    checkEqual(engine.composing, "6", "digit 6 composes as Dayi root")
    checkEqual(engine.currentCandidates, ["門"], "digit 6 candidate")
    engine.handleSpace()
    checkEqual(mock.commits.last, "門", "digit root commits via space")

    // 2-code collision: non-digit selection keys (and 6-9 selkeys) are usable;
    // 0-5 remain roots; '[' stays a compose continuation if the table has ab[.
    for ch in "ab" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["昌", "晶"], "2-code candidates for selection test")
    check(engine.shouldSelectCandidateKey("'"), "apostrophe non-digit selkey selects")
    check(engine.shouldSelectCandidateKey("6"), "digit 6 selkey selects when in selection context")
    check(!engine.shouldComposeDigitKey("6"), "digit 6 yields to selection when candidates show and no continuation")
    check(engine.shouldComposeDigitKey("1"), "digit 1 remains a root (not a selkey)")
    check(!engine.shouldSelectCandidateKey("1"), "digit 1 is not a selkey")
    check(!engine.shouldSelectCandidateKey("["), "compose continuation ab[ beats selection for [")
    engine.handleLetter("[")
    checkEqual(engine.composing, "ab[", "ab[ composes continuation using [ root")
    checkEqual(engine.currentCandidates, ["花"], "ab[ candidate")
    engine.handleSpace()
    checkEqual(mock.commits.last, "花", "ab[ continuation commits")
    engine.handleEscape()

    // 1–3/4-code words.
    for ch in "abc" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "abc", "3-code composes")
    checkEqual(engine.currentCandidates, ["森"], "3-code candidate")
    engine.handleSpace()
    checkEqual(mock.commits.last, "森", "3-code commits")
    for ch in "abcd" { engine.handleLetter(String(ch)) }
    checkEqual(engine.composing, "abcd", "4-code word composes")
    checkEqual(engine.currentCandidates, ["詞"], "4-code word candidate")
    engine.handleSpace()
    checkEqual(mock.commits.last, "詞", "4-code word commits")
    engine.handleEscape()

    // VRSF selection disabled for Dayi root letters.
    for ch in "ab" { engine.handleLetter(String(ch)) }
    check(!engine.handleVRSF("v"), "Dayi disables VRSF selection for root letters")
    engine.handleEscape()

    // Pending ~~ leader, escape, and literal fallback.
    engine.handleLetter("~")
    checkEqual(engine.composing, "~", "first tilde is pending leader")
    engine.handleLetter("~")
    check(engine._isInCommaCommand, "second tilde enters command mode")
    checkEqual(engine.composing, "~~", "dayi command leader shown as ~~")
    engine.handleEscape()
    check(!engine._isInCommaCommand, "escape exits ~~ command mode")

    engine.handleLetter("~")
    engine.handleLetter("a")
    checkEqual(mock.commits.last, "~", "pending tilde emits literal when next key is not leader")
    checkEqual(engine.composing, "a", "next key still composes after literal fallback")
    checkEqual(engine.currentCandidates, ["甲"], "literal fallback keeps next Dayi root")
    engine.handleEscape()
}

func testDayiCommandLeaderConflictValidation() {
    let base = makeDayiFixture(extraChardef: "~a 衝")
    defer { try? FileManager.default.removeItem(atPath: base) }
    let src = URL(fileURLWithPath: CINTableProfile.dayi.cinPath(baseDir: base))
    var threw = false
    do {
        try CINTableStorage.importCIN(from: src, profile: .dayi, baseDir: base + "/import")
    } catch {
        threw = true
        check(error.localizedDescription.contains("~~") || error.localizedDescription.contains("~"),
              "leader conflict error mentions conflicting leader")
        check(error.localizedDescription.contains("~a"), "leader conflict error mentions offending code")
    }
    check(threw, "Dayi import rejects table using ~~ leader character in chardef")
    check(!FileManager.default.fileExists(atPath: base + "/import/dayi.cin"),
          "rejected conflicting table is not copied")
}

func testCommandLeaderOverride() {
    let base = makeDayiFixture()
    defer { try? FileManager.default.removeItem(atPath: base) }
    check(CINTableProfile.availableCommandLeaders(for: .dayi).contains("||"), "Dayi offers alternative leader ||")
    check(CINTableProfile.availableCommandLeaders(for: .array30).contains("]]"), "Array30 offers alternative leader ]]")
    do {
        try CINTableProfile.setCommandLeaderOverride("||", profileID: "dayi", baseDir: base)
        checkEqual(CINTableProfile.commandLeaderOverride(profileID: "dayi", baseDir: base), "||",
                   "leader override persists")
        let path = base + "/" + CINTableProfile.commandLeaderFileName
        let perms = (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
        checkEqual(perms & 0o777, 0o600, "command leader overrides file is 0600")
        let table = CINTable()
        table.load(profile: .dayi, baseDir: base)
        let engine = InputEngine(cinTable: table)
        checkEqual(engine.commandLeader, "||", "engine uses overridden leader for Dayi")
        check(engine.isCommandLeaderFirstChar("|"), "overridden leader first char recognized")
        engine.handleLetter("|")
        checkEqual(engine.composing, "|", "single pipe pending for overridden leader")
        engine.handleLetter("|")
        check(engine._isInCommaCommand, "double || enters command mode")
        engine.handleEscape()
    } catch {
        check(false, "setting valid leader override failed: \(error.localizedDescription)")
    }

    do {
        try CINTableProfile.setCommandLeaderOverride("~~", profileID: "cangjie5", baseDir: base)
        check(false, "legacy ,, profiles reject leader override")
    } catch {
        check(error.localizedDescription.contains("不支援"), "legacy leader override error explains rejection")
    }

    // Conflict scan lists all offending codes and override setting rejects without changing file.
    let conflictBase = makeDayiFixture(extraChardef: "#a 符\n#b 號\n#c 印")
    defer { try? FileManager.default.removeItem(atPath: conflictBase) }
    let cinURL = URL(fileURLWithPath: CINTableProfile.dayi.cinPath(baseDir: conflictBase))
    do {
        let codes = try CINTableStorage.commandLeaderConflictCodes(srcURL: cinURL, leader: "##")
        checkEqual(codes, ["#a", "#b", "#c"], "conflict scan collects all offending codes in order")
    } catch {
        check(false, "conflict scan threw unexpectedly: \(error.localizedDescription)")
    }
    do {
        try CINTableProfile.setCommandLeaderOverride("##", profileID: "dayi", baseDir: conflictBase)
        check(false, "conflicting leader override should be rejected")
    } catch {
        check(error.localizedDescription.contains("3 個字碼"), "conflict error reports count")
        check(error.localizedDescription.contains("#a"), "conflict error reports example code")
    }
    check(CINTableProfile.commandLeaderOverride(profileID: "dayi", baseDir: conflictBase) == nil,
          "rejected override is not persisted")

    do {
        try CINTableProfile.setCommandLeaderOverride(nil, profileID: "dayi", baseDir: base)
        check(CINTableProfile.commandLeaderOverride(profileID: "dayi", baseDir: base) == nil,
              "clearing leader override falls back to profile default ~~")
    } catch {
        check(false, "clearing leader override failed: \(error.localizedDescription)")
    }
}
