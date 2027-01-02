import Foundation

private func cangjieTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-cangjie-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

private func writeCangjieFixture(_ dir: String, name: String) -> String {
    // Synthetic 1–5 code table matching the CIN header shape used by Cangjie
    // tables (keyname + chardef, no digits/punctuation in codes).
    let content = """
    %gen_inp
    %ename CangjieTest:en;
    %cname 正體倉頡
    %selkey 1234567890
    %keyname begin
    a 日
    b 月
    c 金
    d 木
    e 水
    %keyname end
    %chardef begin
    a\t日
    a\t曰
    ab\t昌
    abc\t晶
    abcd\t明
    abcde\t曦
    b\t月
    bb\t朋
    ccc\t鑫
    %chardef end
    """
    let path = dir + "/" + name
    try? content.write(toFile: path, atomically: true, encoding: .utf8)
    return path
}

func testCINTableProfileSelectionAndPaths() {
    let dir = cangjieTempDir("profile")
    defer { try? FileManager.default.removeItem(atPath: dir) }

    checkEqual(CINTableProfile.activeID(baseDir: dir), CINTableProfile.boshiamyID,
               "missing active table file defaults to Boshiamy")
    checkEqual(CINTableProfile.activeProfile(baseDir: dir).id, CINTableProfile.boshiamyID,
               "default profile is Boshiamy")
    checkEqual(CINTableProfile.boshiamy.cinPath(baseDir: dir), dir + "/liu.cin",
               "Boshiamy keeps legacy liu.cin path")
    checkEqual(CINTableProfile.cangjie3.cinPath(baseDir: dir), dir + "/cangjie3.cin",
               "Cangjie3 uses isolated path")
    checkEqual(CINTableProfile.cangjie5.binPath(baseDir: dir), dir + "/cangjie5.bin",
               "Cangjie5 uses isolated bin path")
    checkEqual(CINTableProfile.cangjieQuick.cinPath(baseDir: dir), dir + "/cangjie-quick.cin",
               "Cangjie Quick uses isolated path")
    checkEqual(CINTableProfile.array30.cinPath(baseDir: dir), dir + "/array30.cin",
               "Array30 uses isolated path")
    checkEqual(CINTableProfile.dayi.cinPath(baseDir: dir), dir + "/dayi.cin",
               "Dayi uses isolated path")
    checkEqual(CINTableProfile.all.count, 6, "profiles: Boshiamy, CJ3, CJ5, CJ Quick, Array30, Dayi")

    check(CINTableProfile.setActiveID("cangjie5", baseDir: dir), "setActiveID accepts known profile")
    checkEqual(CINTableProfile.activeID(baseDir: dir), "cangjie5", "active profile persists")
    let activeFile = dir + "/" + CINTableProfile.activeFileName
    let perms = (try? FileManager.default.attributesOfItem(atPath: activeFile)[.posixPermissions] as? NSNumber)?.intValue ?? 0
    checkEqual(perms & 0o777, 0o600, "active table file is 0600")
    check(!CINTableProfile.setActiveID("unknown", baseDir: dir), "unknown profile is rejected")
    checkEqual(CINTableProfile.activeID(baseDir: dir), "cangjie5", "rejected switch leaves active untouched")

    try? "unknown\n".write(toFile: activeFile, atomically: true, encoding: .utf8)
    checkEqual(CINTableProfile.activeID(baseDir: dir), CINTableProfile.boshiamyID,
               "invalid active file falls back to Boshiamy")

    // Import into Cangjie3 must not touch Boshiamy liu.cin or Cangjie5.
    let legacy = dir + "/liu.cin"
    try? "legacy".write(toFile: legacy, atomically: true, encoding: .utf8)
    let src = writeCangjieFixture(dir, name: "source.cin")
    let cj = CINTableProfile.cangjie3
    do {
        try CINTableStorage.importCIN(from: URL(fileURLWithPath: src), profile: cj, baseDir: dir)
    } catch {
        check(false, "CINTableStorage.importCIN failed: \(error)")
    }
    check(FileManager.default.fileExists(atPath: cj.cinPath(baseDir: dir)), "Cangjie3 cin copied to its own path")
    check(!FileManager.default.fileExists(atPath: CINTableProfile.cangjie5.cinPath(baseDir: dir)),
          "Cangjie5 path untouched")
    check((try? String(contentsOfFile: legacy, encoding: .utf8)) == "legacy",
          "Boshiamy liu.cin untouched by Cangjie import")
    let cinPerms = (try? FileManager.default.attributesOfItem(atPath: cj.cinPath(baseDir: dir))[.posixPermissions] as? NSNumber)?.intValue ?? 0
    checkEqual(cinPerms & 0o777, 0o600, "imported Cangjie cin is 0600")
}

func testCangjieCompileMaxCodeLengthAndLookup() {
    let dir = cangjieTempDir("compile")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let file = writeCangjieFixture(dir, name: "cangjie3.cin")
    let table = CINTable()
    table.load(cinPath: file)

    checkEqual(table.maxCodeLength, 5, "Cangjie table derives max code length 5 from actual entries")
    check(table.lookup("a").contains("日"), "lookup a includes 日")
    check(table.lookup("a").contains("曰"), "lookup a includes duplicate-code 曰")
    check(table.lookup("abcde").contains("曦"), "lookup 5-code entry")
    check(table.hasPrefix("abc"), "hasPrefix('abc') true for 5-code table")
    check(table.validNextKeys(after: "abcd").contains("e"), "validNextKeys at 4-code prefix includes e")
    check(table.reverseLookup("日").contains("a"), "reverse lookup 日 -> a")
    check(table.shortestCodesTable["日"]?.contains("a") == true, "shortest code for 日 is a")
    check(table.wildcardLookup("ab*").contains("曦") || table.wildcardLookup("ab*").contains("昌"),
          "wildcard works on Cangjie codes")

    // A short table must report its real max code length instead of the old
    // hard-coded 4-code lower bound (needed by Quick/Cangjie short tables).
    let short = """
    %cname 短表
    %selkey 1234567890
    %chardef begin
    a 日
    ab 昌
    %chardef end
    """
    let shortPath = dir + "/short.cin"
    try? short.write(toFile: shortPath, atomically: true, encoding: .utf8)
    let shortTable = CINTable()
    shortTable.load(cinPath: shortPath)
    checkEqual(shortTable.maxCodeLength, 2, "short table max code length is 2, not 4")
    checkEqual(shortTable.lookup("ab"), ["昌"], "short table lookup")
}

func testCangjieProfileLoadIsolated() {
    let dir = cangjieTempDir("profiles-load")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let cj3 = writeCangjieFixture(dir, name: "cangjie3.cin")
    // Boshiamy-like distinct table in liu.cin
    let boshiamy = """
    %cname BoshiamyTest
    %selkey 1234567890
    %chardef begin
    q 好
    %chardef end
    """
    try? boshiamy.write(toFile: dir + "/liu.cin", atomically: true, encoding: .utf8)

    let tableB = CINTable()
    tableB.load(profile: .boshiamy, baseDir: dir, includeExtras: false)
    checkEqual(tableB.tableID, CINTableProfile.boshiamyID, "Boshiamy profile tableID")
    checkEqual(tableB.lookup("q"), ["好"], "Boshiamy profile loads liu.cin")

    let tableC = CINTable()
    tableC.load(profile: .cangjie3, baseDir: dir, includeExtras: false)
    checkEqual(tableC.tableID, CINTableProfile.cangjie3.id, "Cangjie3 profile tableID")
    checkEqual(tableC.maxCodeLength, 5, "Cangjie3 profile max length")
    check(tableC.lookup("abcde").contains("曦"), "Cangjie3 profile loads cangjie3.cin")
    check(tableC.lookup("q").isEmpty, "Cangjie table does not see Boshiamy codes")

    let empty = CINTable()
    empty.load(profile: .cangjie5, baseDir: dir, includeExtras: false)
    checkEqual(empty.tableID, CINTableProfile.cangjie5.id, "Cangjie5 profile tableID")
    check(empty.isEmpty, "missing Cangjie5 table is empty without falling back to Boshiamy")
}

func testCangjieEngineTypingAndCommaCommands() {
    let dir = cangjieTempDir("engine")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let file = writeCangjieFixture(dir, name: "cangjie3.cin")
    let table = CINTable()
    table.load(cinPath: file)
    let engine = InputEngine(cinTable: table)
    let mock = MockEngineDelegate()
    engine.delegate = mock

    // 1-5 碼候選與空白選字
    engine.handleLetter("a")
    checkEqual(engine.composing, "a", "Cangjie 1-code composing")
    check(engine.currentCandidates.contains("日"), "Cangjie candidate lookup")
    engine.handleSpace()
    check(mock.commits.contains("日"), "space commits Cangjie first candidate")

    engine.handleLetter("a")
    engine.handleLetter("b")
    engine.handleLetter("c")
    engine.handleLetter("d")
    engine.handleLetter("e")
    checkEqual(engine.composing, "abcde", "Cangjie 5-code composing kept")
    check(engine.currentCandidates.contains("曦"), "Cangjie 5-code candidate")
    engine.handleSpace()
    check(mock.commits.contains("曦"), "5-code Cangjie candidate commits")

    // Cangjie does not use comma; existing ,, command system remains available.
    engine.handleLetter(",")
    engine.handleLetter(",")
    checkEqual(engine.composing, ",,", "Cangjie keeps ,, command prefix available")
    engine.handleEscape()
    check(engine.composing.isEmpty, "comma command can be escaped")
}

func testOptionalRealCangjieTables() {
    let env = ProcessInfo.processInfo.environment
    let paths = [
        ("Cangjie3", env["YABOMISH_TEST_CANGJIE3_CIN"]),
        ("Cangjie5", env["YABOMISH_TEST_CANGJIE5_CIN"]),
    ]
    for (label, pathOpt) in paths {
        guard let path = pathOpt, FileManager.default.fileExists(atPath: path) else { continue }
        let table = CINTable()
        table.load(cinPath: path)
        check(!table.isEmpty, "\(label) real table loads")
        checkEqual(table.maxCodeLength, 5, "\(label) max code length is 5")
        check(!table.shortestCodesTable.isEmpty, "\(label) reverse lookup built")
        check(table.reverseLookup("日").isEmpty == false, "\(label) reverse lookup finds 日")
    }
}
