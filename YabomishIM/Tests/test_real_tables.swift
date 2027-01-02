import Foundation

/// #115: optional env-gated real licensed table smoke tests.
/// Never commits/bundles tables; skips cleanly when env var is absent.
func testOptionalRealArray30Table() {
    let env = ProcessInfo.processInfo.environment
    guard let path = env["YABOMISH_TEST_ARRAY30_CIN"],
          FileManager.default.fileExists(atPath: path) else { return }
    let base = NSTemporaryDirectory() + "yabomish-real-array30-\(UUID().uuidString)"
    defer { try? FileManager.default.removeItem(atPath: base) }
    do {
        try CINTableStorage.importCIN(from: URL(fileURLWithPath: path), profile: .array30, baseDir: base)
        let table = CINTable()
        table.load(profile: .array30, baseDir: base)
        check(!table.isEmpty, "real Array30 table loads")
        checkEqual(table.maxCodeLength, 5, "real Array30 max code length 5")
        check(table.keyNameKeys.isSuperset(of: Set("abcdefghijklmnopqrstuvwxyz,.;/")),
              "real Array30 keyname has 30 root keys")
        check(table.keyNameKeys.contains("0") && table.keyNameKeys.contains("9"),
              "real Array30 keyname has digit keys")
        checkEqual(table.selKeys, Array("1234567890"), "real Array30 %selkey")
        checkEqual(table.endKeys, Array("1234567890"), "real Array30 %endkey")
        checkEqual(table.spaceStyle, 2, "real Array30 %space_style 2")
        check(table.phaseAutoSkipEndkey, "real Array30 %phase_auto_skip_endkey")
        check(table.hasQuickLists && !table.quickCandidates(for: "a").isEmpty,
              "real Array30 %quick parsed with candidates")
        check(!table.quickCandidates(for: ",").isEmpty, "real Array30 quick punctuation list")
        let engine = InputEngine(cinTable: table)
        checkEqual(engine.commandLeader, "[[", "real Array30 engine uses [[ leader")
        check(engine.composeKeys.isSuperset(of: [",", ".", ";", "/"]), "real Array30 compose punctuation")
    } catch {
        check(false, "real Array30 import/load failed: \(error.localizedDescription)")
    }
}

func testOptionalRealDayiTable() {
    let env = ProcessInfo.processInfo.environment
    guard let path = env["YABOMISH_TEST_DAYI_CIN"],
          FileManager.default.fileExists(atPath: path) else { return }
    let base = NSTemporaryDirectory() + "yabomish-real-dayi-\(UUID().uuidString)"
    defer { try? FileManager.default.removeItem(atPath: base) }
    do {
        try CINTableStorage.importCIN(from: URL(fileURLWithPath: path), profile: .dayi, baseDir: base)
        let table = CINTable()
        table.load(profile: .dayi, baseDir: base)
        check(!table.isEmpty, "real Dayi table loads")
        check(table.maxCodeLength >= 1 && table.maxCodeLength <= 4, "real Dayi max code length 1–4")
        check(table.keyNameKeys.isSuperset(of: Set("0123456789")), "real Dayi keyname has all digits")
        check(table.keyNameKeys.isSuperset(of: Set(";,./[]\\`-'=")),
              "real Dayi keyname has punctuation roots")
        checkEqual(table.selKeys, Array("'[]-\\6789"), "real Dayi non-digit %selkey")
        let engine = InputEngine(cinTable: table)
        checkEqual(engine.commandLeader, "~~", "real Dayi engine uses ~~ leader")
        check(!table.lookup("0").isEmpty || !table.lookup("1").isEmpty, "real Dayi digit root lookup")
    } catch {
        check(false, "real Dayi import/load failed: \(error.localizedDescription)")
    }
}
