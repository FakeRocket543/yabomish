import Foundation

private func wqGeneralTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-wqgeneral-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

/// Build a minimal WBMM binary (header + strings + key index + value index).
private func wqWriteWBMM(path: String, keys: [(key: String, suffixes: [String])]) throws {
    func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    func u32(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)] }
    var strings = Data()
    var keyStrings: [(off: Int, len: Int, valStart: Int, count: Int)] = []
    var valStrings: [(off: Int, len: Int)] = []
    let base = 16
    func appendString(_ s: String) -> (Int, Int) {
        let bytes = Array(s.utf8)
        let off = base + strings.count
        strings.append(contentsOf: bytes)
        return (off, bytes.count)
    }
    for (key, suffixes) in keys {
        let k = appendString(key)
        let valStart = valStrings.count
        for suffix in suffixes {
            let v = appendString(suffix)
            valStrings.append(v)
        }
        keyStrings.append((k.0, k.1, valStart, suffixes.count))
    }
    let keyIndexOff = base + strings.count
    var keyIndex = Data()
    for ks in keyStrings {
        keyIndex.append(contentsOf: u32(ks.off))
        keyIndex.append(contentsOf: u16(ks.len))
        keyIndex.append(contentsOf: u32(ks.valStart))
        keyIndex.append(contentsOf: u16(ks.count))
    }
    let valIndexOff = keyIndexOff + keyIndex.count
    var valIndex = Data()
    for v in valStrings {
        valIndex.append(contentsOf: u32(v.off))
        valIndex.append(contentsOf: u16(v.len))
    }
    var out = Data("WBMM".utf8)
    out.append(contentsOf: u32(keyStrings.count))
    out.append(contentsOf: u32(keyIndexOff))
    out.append(contentsOf: u32(valIndexOff))
    out.append(strings)
    out.append(keyIndex)
    out.append(valIndex)
    try out.write(to: URL(fileURLWithPath: path))
}

func testWordQuickGeneralDictionarySource() {
    let dir = wqGeneralTempDir("source")
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let cinPath = dir + "/liu.cin"
    let moePath = dir + "/moedict.json"
    let wbmmPath = dir + "/general.bin"
    let outPath = dir + "/general.tsv"
    let advOutPath = dir + "/general-adv.tsv"
    try? """
    %gen_inp
    %chardef begin
    ab 甲
    cd 乙
    ef 丙
    gh 丁
    ij 戊
    kl 己
    %chardef end
    """.write(toFile: cinPath, atomically: true, encoding: .utf8)
    try? JSONSerialization.data(withJSONObject: [["title": "甲乙丙丁"]]).write(to: URL(fileURLWithPath: moePath))
    do {
        try wqWriteWBMM(path: wbmmPath, keys: [
            ("甲", ["乙丙戊"]),
            ("己", ["甲乙"]),
        ])
    } catch {
        check(false, "failed to build WBMM fixture: \(error.localizedDescription)")
        return
    }

    do {
        let config = WordQuickBuildConfig(cinPath: cinPath, moedictPath: moePath,
                                          generalPaths: [wbmmPath])
        let r = try WordQuickGenerator.generate(config: config, outputPath: outPath)
        checkEqual(r.generalTerms, 2, "general WBMM extracts 2 terms (4-char + 3-char)")
        check(r.header.contains(" general=1 general_terms=2"), "header marks general source/count")
        check(!r.header.contains(" adv=1"), "general-only header has no adv flag")
        checkEqual(r.words4, 2, "general 4-char term joins base moe word")
        checkEqual(r.words3, 1, "general 3-char term included")
        let text = (try? String(contentsOfFile: outPath, encoding: .utf8)) ?? ""
        check(text.contains("acei\t甲乙丙戊\t0.500000000"), "general term gets +0.5 boost")
        check(text.contains("kac\t己甲乙\t0.500000000"), "general 3-char term gets boost")
    } catch {
        check(false, "general generator failed: \(error.localizedDescription)")
    }

    do {
        let config = WordQuickBuildConfig(cinPath: cinPath, moedictPath: moePath,
                                          generalPaths: [wbmmPath], advPaths: [wbmmPath])
        let r = try WordQuickGenerator.generate(config: config, outputPath: advOutPath)
        checkEqual(r.generalTerms, 2, "general count with adv overlap")
        checkEqual(r.advTerms, 2, "adv count with general overlap")
        check(r.header.contains(" general=1 general_terms=2"), "header has general when both")
        check(r.header.contains(" adv=1 adv_terms=2"), "header has adv when both")
        let text = (try? String(contentsOfFile: advOutPath, encoding: .utf8)) ?? ""
        check(text.contains("acei\t甲乙丙戊\t0.500000000"), "overlapping general+adv term is not double-boosted")
        check(!text.contains("acei\t甲乙丙戊\t1.000000000"), "no double boost row")
    } catch {
        check(false, "general+adv generator failed: \(error.localizedDescription)")
    }

    // general-only source is allowed without moedict/news/wiki
    do {
        let config = WordQuickBuildConfig(cinPath: cinPath, generalPaths: [wbmmPath])
        let r = try WordQuickGenerator.generate(config: config, outputPath: dir + "/general-only.tsv")
        checkEqual(r.wordCount, 2, "general-only generation produces terms")
    } catch {
        check(false, "general-only generation failed: \(error.localizedDescription)")
    }
}
