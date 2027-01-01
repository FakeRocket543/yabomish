import Foundation

private func wqGenTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-wqgen-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

func testWordQuickSwiftGeneratorSmall() {
    let dir = wqGenTempDir("small")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let cinPath = dir + "/liu.cin"
    let moePath = dir + "/moedict.json"
    let newsPath = dir + "/news.tsv"
    let wikiPath = dir + "/wiki.tsv"
    let outPath = dir + "/word_quick.tsv"

    let cin = """
    %gen_inp
    %cname Test
    %chardef begin
    ab 甲
    abx 甲
    cd 乙
    ef 丙
    gh 丁
    ij 戊
    kl 己
    ax 庚
    ay 辛
    %chardef end
    """
    try? cin.write(toFile: cinPath, atomically: true, encoding: .utf8)
    let moe: [[String: Any]] = [
        ["title": "甲乙"], ["title": "丙丁"],
        ["title": "甲乙丙"], ["title": "甲乙丁"], ["title": "庚乙丙"],
        ["title": "丙丁戊"], ["title": "甲乙丙丁"], ["title": "甲乙丙戊"],
        ["title": "一二"], // 一二 not in CIN -> filtered like Python
    ]
    try? JSONSerialization.data(withJSONObject: moe).write(to: URL(fileURLWithPath: moePath))
    let news = """
    甲乙\t40
    甲乙丙\t10
    甲乙丁\t100
    甲乙丙丁\t5
    """
    try? news.write(toFile: newsPath, atomically: true, encoding: .utf8)
    let wiki = """
    甲乙\t100
    甲乙\t50
    丙丁\t100
    甲乙丙\t20
    甲乙丙丁\t100
    丙丁戊\t100
    庚乙丙\t100
    戊己\t99
    """
    try? wiki.write(toFile: wikiPath, atomically: true, encoding: .utf8)

    let config = WordQuickBuildConfig(
        cinPath: cinPath, moedictPath: moePath, newsPath: newsPath, wikiPath: wikiPath,
        lengths: [2, 3, 4], pattern4: "HHHH", pattern3: "HHH", pattern2: "HTHT", threshold: 100)
    let result: WordQuickBuildResult
    do {
        result = try WordQuickGenerator.generate(config: config, outputPath: outPath)
    } catch {
        check(false, "Swift generator failed: \(error.localizedDescription)")
        return
    }
    checkEqual(result.wordCount, 8, "small generator words 2/3/4")
    checkEqual(result.codeCount, 7, "small generator codes 3/4")
    checkEqual(result.words2, 2, "small generator 2-char words")
    checkEqual(result.words3, 4, "small generator 3-char words")
    checkEqual(result.words4, 2, "small generator 4-char words")
    checkEqual(result.codes3, 3, "small generator 3-code count")
    checkEqual(result.codes4, 4, "small generator 4-code count")
    checkEqual(result.max3, 2, "small generator 3-code max collision")
    checkEqual(result.max4, 1, "small generator 4-code max collision")
    checkEqual(result.maxPerCode, 2, "small generator overall max")
    check(result.fileBytes > 0, "small generator writes bytes")
    let expectedHeader = "# word-quick pattern=HHHH pattern3=HHH pattern2=HTHT lengths=2,3,4 wiki_threshold=100 sources=moedict,news,wiki source_words=8 words=8 codes=7 max_per_code=2 missing=0 words2=2 words3=4 words4=2 codes3=3 codes4=4 max3=2 max4=1\n"
    checkEqual(result.header, expectedHeader, "Swift generator header matches Python format")
    let attrs = try? FileManager.default.attributesOfItem(atPath: outPath)
    let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
    checkEqual(perms & 0o777, 0o600, "generated table is 0600")

    guard let table = WordQuickTable(contentsOf: outPath) else {
        check(false, "Swift-generated table failed to load in WordQuickTable")
        return
    }
    check(table.acceptsCodeLength(3) && table.acceptsCodeLength(4), "generated table accepts 3/4 codes")
    checkEqual(table.lookup("ace"), ["庚乙丙", "甲乙丙"],
               "3-code collision orders by per-length normalized news/wiki score")
    checkEqual(table.lookup("abcd"), ["甲乙"], "2-char HTHT code abcd")
    checkEqual(table.lookup("efgh"), ["丙丁"], "2-char HTHT code efgh")
    checkEqual(table.lookup("aceg"), ["甲乙丙丁"], "4-char HHHH code aceg")
    checkEqual(table.lookup("acg"), ["甲乙丁"], "3-char HHH code acg")
    checkEqual(table.lookup("egi"), ["丙丁戊"], "3-char HHH code egi")
    check(table.lookup("ijkl").isEmpty, "2-char word below wiki threshold excluded")
    check(table.lookup("aab...").isEmpty, "unknown code empty")

    // Invalid configurations throw rather than writing partial tables.
    do {
        var bad = config
        bad.pattern4 = "HHH"
        _ = try WordQuickGenerator.generate(config: bad, outputPath: dir + "/bad1.tsv")
        check(false, "invalid 4-char pattern should throw")
    } catch let e as WordQuickBuildError {
        check(e == .invalidPattern("4字排列需為 4 個 H／T（例：HHHH）"), "invalid pattern error text")
    } catch { check(false, "unexpected invalid pattern error") }
    do {
        var bad = config
        bad.cinPath = dir + "/missing.cin"
        _ = try WordQuickGenerator.generate(config: bad, outputPath: dir + "/bad2.tsv")
        check(false, "missing cin should throw")
    } catch let e as WordQuickBuildError {
        checkEqual(e, .missingInput(dir + "/missing.cin"), "missing cin error")
    } catch { check(false, "unexpected missing cin error") }
    do {
        var bad = config
        bad.moedictPath = dir + "/dict.json.xz"
        _ = try WordQuickGenerator.generate(config: bad, outputPath: dir + "/bad3.tsv")
        check(false, "xz moedict should report decompression requirement")
    } catch let e as WordQuickBuildError {
        if case .unsupported(let message) = e {
            check(message.contains("解壓縮"), "xz source error asks for decompression")
        } else { check(false, "xz source error type") }
    } catch { check(false, "unexpected xz error") }
    do {
        var bad = config
        bad.moedictPath = nil; bad.newsPath = nil; bad.wikiPath = nil
        _ = try WordQuickGenerator.generate(config: bad, outputPath: dir + "/bad4.tsv")
        check(false, "no source should throw")
    } catch let e as WordQuickBuildError {
        if case .missingInput = e { check(true, "no source error") }
        else { check(false, "no source error type") }
    } catch { check(false, "unexpected no-source error") }
}

/// Optional real-data parity: Swift generator must match the Python reference table.
/// Env: YABOMISH_TEST_REAL_CIN, YABOMISH_TEST_REAL_MOEDICT (plain .json),
///      YABOMISH_TEST_REAL_NEWS, YABOMISH_TEST_REAL_WIKI, YABOMISH_TEST_WORDQUICK_TSV (reference).
func testOptionalSwiftGeneratorRealParity() {
    let env = ProcessInfo.processInfo.environment
    guard let cin = env["YABOMISH_TEST_REAL_CIN"],
          let moe = env["YABOMISH_TEST_REAL_MOEDICT"],
          let news = env["YABOMISH_TEST_REAL_NEWS"],
          let wiki = env["YABOMISH_TEST_REAL_WIKI"],
          let reference = env["YABOMISH_TEST_WORDQUICK_TSV"],
          FileManager.default.fileExists(atPath: cin) else { return }
    let dir = wqGenTempDir("parity")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let out = dir + "/word_quick.tsv"
    let config = WordQuickBuildConfig(
        cinPath: cin, moedictPath: moe, newsPath: news, wikiPath: wiki,
        lengths: [2, 3, 4], pattern4: "HHHH", pattern3: "HHH", pattern2: "HTHT", threshold: 100)
    do {
        let result = try WordQuickGenerator.generate(config: config, outputPath: out)
        checkEqual(result.wordCount, 559152, "real Swift generator word count")
        checkEqual(result.codeCount, 199808, "real Swift generator code count")
        checkEqual(result.words2, 230017, "real Swift generator 2-char count")
        checkEqual(result.words3, 248363, "real Swift generator 3-char count")
        checkEqual(result.words4, 80772, "real Swift generator 4-char count")
        checkEqual(result.maxPerCode, 227, "real Swift generator max collision")
        let swiftData = try Data(contentsOf: URL(fileURLWithPath: out))
        let pythonData = try Data(contentsOf: URL(fileURLWithPath: reference))
        check(swiftData == pythonData, "Swift generator byte-identical to Python reference table")
        if swiftData != pythonData {
            // Locate first differing line for actionable diagnostics without dumping 14MB.
            let a = String(decoding: swiftData, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            let b = String(decoding: pythonData, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            checkEqual(a.count, b.count, "parity line counts")
            for i in 0..<min(a.count, b.count) where a[i] != b[i] {
                check(false, "first parity diff line \(i + 1): swift=\(a[i]) python=\(b[i])")
                break
            }
        }
    } catch {
        check(false, "real Swift generator failed: \(error.localizedDescription)")
    }
}

// end

/// Optional adv verification with real professional dictionary (terms_biz.bin) + dev liu.cin.
func testOptionalSwiftGeneratorAdv() {
    let env = ProcessInfo.processInfo.environment
    let biz = "Resources/terms_biz.bin"
    guard let cin = env["YABOMISH_TEST_REAL_CIN"], FileManager.default.fileExists(atPath: cin),
          FileManager.default.fileExists(atPath: biz) else { return }
    let dir = wqGenTempDir("adv")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let out = dir + "/adv.tsv"
    do {
        let r = try WordQuickGenerator.generate(
            config: WordQuickBuildConfig(cinPath: cin, advPaths: [biz]), outputPath: out)
        check(r.advTerms > 500, "adv professional terms extracted from WBMM")
        check(r.wordCount > 0, "adv-only generation produces words")
        check(r.header.contains("adv=1"), "adv generator marks header adv=1")
        let table = WordQuickTable(contentsOf: out)
        check(table != nil, "adv table loads in WordQuickTable")
        let rows = (try? String(contentsOfFile: out, encoding: .utf8))?
            .split(separator: "\n").filter { !$0.hasPrefix("#") } ?? []
        check(rows.contains(where: { $0.contains("\t0.500000000") }),
              "adv terms receive +0.5 boost when run alone")
    } catch {
        check(false, "adv generator failed: \(error.localizedDescription)")
    }
}
