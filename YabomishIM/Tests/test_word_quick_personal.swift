import Foundation

private func personalTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-personal-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

func testWordQuickPersonalTable() {
    guard let table = WordQuickPersonalTable(entries: [
        "THHT": ["甲詞": 1.0, "乙詞": 4.0],
    ]) else {
        check(false, "personal table valid entries should load")
        return
    }
    check(!table.isEmpty, "personal table non-empty")
    checkEqual(table.codeCount, 1, "lowercased code merged")
    checkEqual(table.entryCount, 2, "two entries")
    checkEqual(table.boost(forCode: "thht", word: "乙詞"), 1.0, "per-code normalized max boost")
    checkEqual(table.boost(forCode: "THHT", word: "甲詞"), 0.25, "case-insensitive boost lookup normalized")

    let base = ["甲詞", "乙詞", "丙詞"]
    checkEqual(table.rerank(candidates: base, forCode: "thht", lambda: 0.0), base,
               "lambda 0 preserves base order")
    let reranked = table.rerank(candidates: base, forCode: "thht", lambda: 1.0)
    checkEqual(reranked.sorted(), base.sorted(), "rerank never adds or removes candidates")
    checkEqual(Set(reranked), Set(base), "rerank only reorders existing candidates")
    checkEqual(table.rerank(candidates: base, forCode: "hhh"), base,
               "no personal entries for code preserves order")

    // Stable tie behavior: equal score preserves original order.
    guard let tie = WordQuickPersonalTable(entries: [
        "thht": ["乙": 1, "甲": 1],
    ]), let none = WordQuickPersonalTable(entries: ["thht": ["未知": 10]]) else {
        check(false, "tie fixture load failed")
        return
    }
    let tieOut = tie.rerank(candidates: ["甲", "乙", "丙"], forCode: "thht", lambda: 1.0)
    checkEqual(tieOut, ["甲", "乙", "丙"], "normalized tie preserves original order")
    checkEqual(none.rerank(candidates: ["甲", "乙"], forCode: "thht", lambda: 1.0), ["甲", "乙"],
               "boost for word not in candidates cannot affect order")
    let scored = reranked.filter { ["甲詞", "乙詞", "丙詞"].contains($0) }
    checkEqual(scored.count, 3, "rerank returns exactly 3 candidates")
    // 乙詞 has normalized personal 1.0, but 甲詞 base 1.0 + personal 0.25 = 1.25 vs
    // 乙詞 base 2/3 + 1.0 = 1.666..., so 乙詞 moves to front.
    checkEqual(reranked.first, "乙詞", "personal boost moves existing word to front")

    let dir = personalTempDir("load")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let path = dir + "/personal.tsv"
    try? """
    # comment
    THHT\t甲詞\t3.5
    thht\t乙詞\t7
    thht\tbad\t-1
    thht\tnan\tNaN
    xx\t太短\t9
    thht\t無效行
    """.write(toFile: path, atomically: true, encoding: .utf8)
    guard let loaded = WordQuickPersonalTable(contentsOf: path) else {
        check(false, "personal TSV should load")
        return
    }
    checkEqual(loaded.entryCount, 2, "invalid TSV rows ignored")
    checkEqual(loaded.boost(forCode: "thht", word: "乙詞"), 1.0, "max normalized")
    checkEqual(loaded.boost(forCode: "thht", word: "甲詞"), 0.5, "second normalized")
    check(WordQuickPersonalTable(contentsOf: path, maxBytes: 4) == nil, "byte cap enforced")
    check(WordQuickPersonalTable(contentsOf: dir + "/missing.tsv") == nil, "missing file nil")
    try? "thht\t甲\tbad\n".write(toFile: dir + "/bad.tsv", atomically: true, encoding: .utf8)
    check(WordQuickPersonalTable(contentsOf: dir + "/bad.tsv") == nil, "all-invalid rows nil")
}

func testWordQuickPersonalEngineIntegration() {
    let dir = personalTempDir("engine")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let tablePath = dir + "/word_quick.tsv"
    let personalPath = dir + "/word_quick_personal.tsv"
    try? "thht\t甲詞\t0.9\nthht\t乙詞\t0.8\n".write(toFile: tablePath, atomically: true, encoding: .utf8)
    try? "thht\t乙詞\t10\n".write(toFile: personalPath, atomically: true, encoding: .utf8)

    let engine = InputEngine(cinTable: CINTable())
    check(engine.reloadWordQuick(enabled: true, tablePath: tablePath, personalPath: personalPath),
          "reload with personal table succeeds")
    for ch in "thht" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["乙詞", "甲詞"], "personal table reranks same-code candidates")
    engine.handleEscape()

    check(engine.reloadWordQuick(enabled: true, tablePath: tablePath, personalPath: nil),
          "reload without personal table succeeds")
    for ch in "thht" { engine.handleLetter(String(ch)) }
    checkEqual(engine.currentCandidates, ["甲詞", "乙詞"], "missing personal preserves base order")
    engine.handleEscape()

    let missing = WordQuickPersonalTable(contentsOf: dir + "/missing.tsv")
    check(missing == nil, "missing personal table nil")
    check(engine.reloadWordQuick(enabled: false, tablePath: tablePath, personalPath: personalPath) == false,
          "disable works")
    check(!engine.isWordQuickMode, "disabled word quick mode")
}
