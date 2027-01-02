import Foundation

// Deterministic property / fuzz tests for pure security and input policies.
// No external dependencies: fixed-seed PRNG makes failures reproducible.

private struct PropertyRNG {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }

    mutating func int(_ upper: Int) -> Int {
        guard upper > 0 else { return 0 }
        return Int(next() % UInt64(upper))
    }

    mutating func bool() -> Bool {
        next() & 1 == 0
    }
}

private func propertyTempDir(_ label: String) -> String {
    let dir = NSTemporaryDirectory() + "yabomish-property-\(label)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

private func scalarValue(_ c: Character) -> UInt32? {
    let scalars = String(c).unicodeScalars
    guard scalars.count == 1, let s = scalars.first else { return nil }
    return s.value
}

func testFullWidthInputProperties() {
    var violations: [String] = []
    let lowerBase: UInt32 = 0xFF41
    let upperBase: UInt32 = 0xFF21

    for offset in 0..<10 {
        let ch = Character(String(offset))
        let got = FullWidthInput.fullWidthDigit(ch)
        if scalarValue(got) != 0xFF10 + UInt32(offset) {
            violations.append("digit \(offset) -> \(got)")
        }
    }
    for offset in 0..<26 {
        let lower = Character(UnicodeScalar(97 + offset)!)
        let upper = Character(UnicodeScalar(65 + offset)!)
        if scalarValue(FullWidthInput.fullWidthLetter(lower, upper: false)) != lowerBase + UInt32(offset) {
            violations.append("lower \(lower) mismatch")
        }
        if scalarValue(FullWidthInput.fullWidthLetter(lower, upper: true)) != upperBase + UInt32(offset) {
            violations.append("lower-upper \(lower) mismatch")
        }
        if scalarValue(FullWidthInput.fullWidthLetter(upper, upper: false)) != upperBase + UInt32(offset) {
            violations.append("upper \(upper) mismatch")
        }
    }

    // Randomized ASCII / non-ASCII: non-target characters must stay unchanged.
    var rng = PropertyRNG(seed: 0xF011_DA7A)
    for _ in 0..<500 {
        let value = UInt32(rng.int(0x3000))
        guard let scalar = UnicodeScalar(value) else { continue }
        let ch = Character(scalar)
        if !(ch.isASCII && (ch.isLetter || ch.isNumber)) {
            if FullWidthInput.fullWidthLetter(ch) != ch {
                violations.append("letter changed \(value)")
            }
            if FullWidthInput.fullWidthDigit(ch) != ch {
                violations.append("digit changed \(value)")
            }
        }
    }
    check(violations.isEmpty, "FullWidthInput property violations: \(violations.prefix(3))")
    check(FullWidthInput.fullWidthSpace == "\u{3000}", "full-width space constant")
}

func testClipboardDeliveryPolicyProperties() {
    var violations: [String] = []
    var rng = PropertyRNG(seed: 0xC11B_0A2D)

    for _ in 0..<3000 {
        let length = rng.int(450)
        let elapsed = Double(rng.int(2500)) / 1000.0
        let clipboard = rng.bool()
        let focus = rng.bool()
        let composing = rng.bool()
        let selection = rng.bool()
        let expected: ClipboardDeliveryPolicy.Decision
        if !clipboard {
            expected = .clipboardOnly(.clipboardChanged)
        } else if !focus {
            expected = .clipboardOnly(.focusChanged)
        } else if composing {
            expected = .clipboardOnly(.composing)
        } else if !selection {
            expected = .clipboardOnly(.selectionChanged)
        } else if length > ClipboardDeliveryPolicy.autoPasteMaxCharacters {
            expected = .clipboardOnly(.longText)
        } else if elapsed > ClipboardDeliveryPolicy.autoPasteMaxLatency {
            expected = .clipboardOnly(.slow)
        } else {
            expected = .autoPaste
        }
        let actual = ClipboardDeliveryPolicy.decide(
            sourceLength: length,
            elapsed: elapsed,
            clipboardUnchanged: clipboard,
            focusUnchanged: focus,
            composing: composing,
            selectionUnchanged: selection
        )
        if actual != expected {
            violations.append("len=\(length) elapsed=\(elapsed) clip=\(clipboard) focus=\(focus) comp=\(composing) sel=\(selection): got \(actual), expected \(expected)")
            if violations.count >= 5 { break }
        }
    }
    check(violations.isEmpty, "ClipboardDeliveryPolicy property violations: \(violations)")
    let ok = ClipboardDeliveryPolicy.decide(sourceLength: 200, elapsed: 1.0,
                                             clipboardUnchanged: true, focusUnchanged: true,
                                             composing: false, selectionUnchanged: true)
    checkEqual(ok, .autoPaste, "auto-paste boundary 200 chars / 1.0s")
    let long = ClipboardDeliveryPolicy.decide(sourceLength: 201, elapsed: 0.1,
                                               clipboardUnchanged: true, focusUnchanged: true,
                                               composing: false, selectionUnchanged: true)
    checkEqual(long, .clipboardOnly(.longText), "201 chars requires clipboard-only")
}

func testAuthorizedKeyAccountProperties() {
    let endpointsJSON = #"{"openai":{"baseURL":"https://api.openai.com/v1","model":"m"},"local":{"baseURL":"http://127.0.0.1:11434/v1"}}"#
    let fx = makeCommandFixture(commands: "{}", endpoints: endpointsJSON)
    CommaCommandRunner.reload(path: fx.path)
    defer {
        CommaCommandRunner.reload()
        try? FileManager.default.removeItem(atPath: fx.dir)
    }

    let known: [String: String] = [
        "openai": "https://api.openai.com/v1",
        "local": "http://127.0.0.1:11434/v1",
    ]
    let bases = ["https://api.openai.com/v1", "http://127.0.0.1:11434/v1", "https://evil.example/v1"]
    var variants: [String] = []
    for b in bases {
        variants.append(b)
        variants.append(b + "/")
        variants.append("  " + b + "  ")
        variants.append(b.uppercased())
        variants.append(b + "///")
    }
    let accounts: [String?] = [
        nil, "", "default", "endpoint/openai", "endpoint/local",
        "endpoint/missing", "endpoint/", "default ", "DEFAULT", "free",
    ]

    var violations: [String] = []
    var rng = PropertyRNG(seed: 0xA11C_0A2D)
    for _ in 0..<1200 {
        let target = variants[rng.int(variants.count)]
        let global = variants[rng.int(variants.count)]
        let account = accounts[rng.int(accounts.count)]
        let granted = CommaCommandRunner.authorizedKeyAccount(
            account, forBaseURL: target, globalBaseURL: global
        )
        let targetNorm = CommaCommandRunner.normalizedBaseURL(target)
        if let granted {
            guard granted == account else {
                violations.append("returned different account \(granted) for \(account ?? "nil")")
                continue
            }
            if granted == "default" {
                if targetNorm != CommaCommandRunner.normalizedBaseURL(global) {
                    violations.append("default leaked to \(targetNorm) (global \(global))")
                }
            } else if granted.hasPrefix("endpoint/") {
                let name = String(granted.dropFirst("endpoint/".count))
                guard let ep = known[name],
                      CommaCommandRunner.normalizedBaseURL(ep) == targetNorm else {
                    violations.append("endpoint key \(granted) leaked to \(targetNorm)")
                    continue
                }
            } else {
                violations.append("arbitrary account granted: \(granted)")
            }
        }
        // Normalization must be idempotent; otherwise URL binding can be bypassed.
        let normalized = CommaCommandRunner.normalizedBaseURL(target)
        if CommaCommandRunner.normalizedBaseURL(normalized) != normalized {
            violations.append("normalizedBaseURL not idempotent: \(target)")
        }
        if violations.count >= 5 { break }
    }

    // Positive and negative binding cases (including whitespace/case/trailing slash).
    for b in variants {
        if CommaCommandRunner.authorizedKeyAccount("default", forBaseURL: b, globalBaseURL: bases[0]) != nil
            && CommaCommandRunner.normalizedBaseURL(b) != CommaCommandRunner.normalizedBaseURL(bases[0]) {
            violations.append("default accepted for \(b)")
        }
    }
    if CommaCommandRunner.authorizedKeyAccount("default", forBaseURL: bases[0] + "/", globalBaseURL: " " + bases[0].uppercased()) != "default" {
        violations.append("default rejected for matching global URL")
    }
    if CommaCommandRunner.authorizedKeyAccount("endpoint/openai", forBaseURL: bases[0] + "///", globalBaseURL: bases[1]) != "endpoint/openai" {
        violations.append("endpoint/openai rejected for matching URL")
    }
    if CommaCommandRunner.authorizedKeyAccount("endpoint/openai", forBaseURL: bases[2], globalBaseURL: bases[1]) != nil {
        violations.append("endpoint/openai accepted for attacker URL")
    }
    check(violations.isEmpty, "authorizedKeyAccount property violations: \(violations.prefix(3))")
}

func testCorpusAllowlistProperties() {
    let known: Set<String> = [
        "bigram.bin", "trigram.bin", "word_ngram.bin", "english_bigram.bin",
        "word_news.bin", "chengyu.bin", "phrases.bin", "ner_phrases.bin",
        "yoji.bin", "emoji_char_map.json", "region_tw.txt", "region_cn.txt",
    ]
    // NOTE: the authoritative known set is in DataDownloader; the structural
    // property below only needs to hold for any allowed value.
    let alphabet: [Character] = Array("abzAZ09_.-/: \\")
    var rng = PropertyRNG(seed: 0xF11E_0A2D)
    var violations: [String] = []
    for _ in 0..<5000 {
        let len = rng.int(28)
        var name = ""
        for _ in 0..<len {
            name.append(alphabet[rng.int(alphabet.count)])
        }
        if rng.bool() { name = "terms_" + name }
        if rng.bool() { name += ".bin" }
        if !DataDownloader.isAllowedCorpusFile(name) { continue }
        if name.contains("/") || name.contains("\\") || name.contains("..") || name.hasPrefix("/") {
            violations.append("path-like name allowed: \(name)")
            continue
        }
        if known.contains(name) { continue }
        guard name.hasPrefix("terms_"), name.hasSuffix(".bin") else {
            violations.append("unexpected allowed name: \(name)")
            continue
        }
        let mid = String(name.dropFirst("terms_".count).dropLast(".bin".count))
        if mid.isEmpty || !mid.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) {
            violations.append("bad terms_ payload allowed: \(name)")
        }
        if violations.count >= 5 { break }
    }
    for bad in ["commands.json", "ai-endpoints.json", "Plugins/x", "../foo.bin", "terms_a/b.bin", "terms_../commands.json", "terms_.bin"] {
        if DataDownloader.isAllowedCorpusFile(bad) {
            violations.append("malicious name allowed: \(bad)")
        }
    }
    check(violations.isEmpty, "corpus allowlist property violations: \(violations.prefix(3))")
}

private func putU32(_ bytes: inout [UInt8], _ off: Int, _ value: UInt32) {
    guard off >= 0, off + 4 <= bytes.count else { return }
    bytes[off] = UInt8(value & 0xFF)
    bytes[off + 1] = UInt8((value >> 8) & 0xFF)
    bytes[off + 2] = UInt8((value >> 16) & 0xFF)
    bytes[off + 3] = UInt8((value >> 24) & 0xFF)
}

func testCINFuzzProperties() {
    var rng = PropertyRNG(seed: 0xC1A0_5EED)
    let textAlphabet: [Character] = Array("abcABC0123 %chardefbeginend\t()$`<>\u{4E2D}\u{6587}/\\")
    let dir = propertyTempDir("cin-fuzz")
    defer { try? FileManager.default.removeItem(atPath: dir) }

    // Random textual CIN: compiler + parser must reject or load as data, never crash.
    for i in 0..<24 {
        var lines: [String] = []
        let lineCount = 5 + rng.int(30)
        for _ in 0..<lineCount {
            var line = ""
            let len = rng.int(40)
            for _ in 0..<len { line.append(textAlphabet[rng.int(textAlphabet.count)]) }
            lines.append(line)
        }
        let path = dir + "/fuzz-\(i).cin"
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        let table = CINTable()
        table.load(cinPath: path)
        _ = table.lookup("a")
        _ = table.hasPrefix("a")
        _ = table.validNextKeys(after: "a")
        _ = table.wildcardLookup("a*")
        _ = table.reverseLookup("a")
    }

    // Raw malformed CINM binaries: header bounds/offset/count checks must stay safe.
    for i in 0..<240 {
        let size = 128 + rng.int(700)
        var bytes = [UInt8](repeating: 0, count: size)
        if i % 2 == 0 {
            bytes[0] = 0x43; bytes[1] = 0x49; bytes[2] = 0x4E; bytes[3] = 0x4D
            bytes[4] = UInt8(rng.int(256)); bytes[5] = UInt8(rng.int(256))
            bytes[6] = UInt8(rng.int(256))
            // byte 7 doubles as version and high entry-count byte in CINM v1.
            bytes[7] = UInt8(i % 3)
            bytes[8] = UInt8(rng.int(40))
            putU32(&bytes, 20, UInt32(rng.int(max(0, size - 22))))
            if i % 3 == 0 {
                // Plausible ordered sections with attacker-controlled counts.
                let codes = 132
                let vals = codes + 6 * (1 + rng.int(8))
                let strings = vals + 8 * (1 + rng.int(8))
                let chars = strings + rng.int(max(1, size - strings - 1))
                putU32(&bytes, 96, UInt32(codes))
                putU32(&bytes, 100, UInt32(vals))
                putU32(&bytes, 104, UInt32(strings))
                putU32(&bytes, 108, UInt32(min(chars, size)))
            } else {
                putU32(&bytes, 96, UInt32(rng.int(size)))
                putU32(&bytes, 100, UInt32(rng.int(size)))
                putU32(&bytes, 104, UInt32(rng.int(size)))
                putU32(&bytes, 108, UInt32(rng.int(size)))
            }
        }
        for j in 0..<bytes.count where i % 2 != 0 {
            bytes[j] = UInt8(rng.next() & 0xFF)
        }
        let table = CINTable()
        table.loadRawBinForFuzzing(Data(bytes))
        _ = table.lookup("a")
        _ = table.hasPrefix("a")
        _ = table.validNextKeys(after: "a")
        _ = table.wildcardLookup("a*")
        _ = table.reverseLookup("a")
    }
    check(true, "CIN text/binary fuzz harness completed without crash")
}


func testCorpusBinaryFuzz() {
    var rng = PropertyRNG(seed: 0xC0A9_5EED)
    let corpus = WikiCorpus.shared
    // Deterministic valid WBMM fixture: one key "a" -> value suffix "b".
    func makeWBMM(valCount: UInt16 = 1) -> Data {
        var b = [UInt8](repeating: 0, count: 36)
        b[0] = 0x57; b[1] = 0x42; b[2] = 0x4D; b[3] = 0x4D
        putU32(&b, 4, 1)   // keyCount
        putU32(&b, 8, 16)  // keyIndexOff
        putU32(&b, 12, 28) // valIndexOff
        putU32(&b, 16, 34) // key strOff
        b[20] = 1          // key strLen
        putU32(&b, 22, 0)  // valStart
        b[26] = UInt8(truncatingIfNeeded: valCount)
        b[27] = UInt8(truncatingIfNeeded: valCount >> 8)
        putU32(&b, 28, 35) // val[0] strOff
        b[32] = 1          // val[0] strLen
        b[34] = 0x61       // "a"
        b[35] = 0x62       // "b"
        return Data(b)
    }
    let valid = makeWBMM()
    check(corpus.fuzzWBMMRawForTesting(valid, key: "a") == ["b"],
          "valid WBMM fixture returns value")
    check(corpus.fuzzWBMMRawForTesting(valid, key: "z").isEmpty,
          "valid WBMM fixture miss returns empty")
    check(corpus.fuzzWBMMRawForTesting(valid, key: "a", limit: -1).isEmpty,
          "WBMM negative limit is clamped to empty")
    check(corpus.fuzzWBMMRawForTesting(valid, key: "", limit: 3).isEmpty,
          "WBMM empty key returns empty")
    check(corpus.fuzzWBMMContainsForTesting(valid, word: "ab"),
          "wbmmContains matches key+suffix")
    check(!corpus.fuzzWBMMContainsForTesting(valid, word: "ac"),
          "wbmmContains rejects wrong suffix")
    check(!corpus.fuzzWBMMContainsForTesting(valid, word: ""),
          "wbmmContains empty word is false without trap")
    let manyVals = makeWBMM(valCount: 0xFFFF)
    check(corpus.fuzzWBMMContainsForTesting(manyVals, word: "ab"),
          "wbmmContains handles huge valCount capped")
    // Deterministic TGMM / PHMM payloads must exercise reader loops.
    var tgPayload = [UInt8](repeating: 0, count: 26)
    tgPayload[0] = 0x54; tgPayload[1] = 0x47; tgPayload[2] = 0x4D; tgPayload[3] = 0x4D
    putU32(&tgPayload, 4, 1)       // keyCount
    putU32(&tgPayload, 8, 0x4E2D)  // prev2 "中"
    putU32(&tgPayload, 12, 0x6587) // prev1 "文"
    putU32(&tgPayload, 16, 0)      // val offset
    tgPayload[20] = 1; tgPayload[21] = 0 // val count
    putU32(&tgPayload, 22, 0x41)
    check(corpus.fuzzTGReadersForTesting(Data(tgPayload)) == 1,
          "valid TGMM payload reader returns scalar")
    check(corpus.fuzzTGReadersForTesting(Data(tgPayload), limit: -1) == 0,
          "TGMM negative limit reader is clamped")
    var phPayload = [UInt8](repeating: 0, count: 23)
    phPayload[0] = 0x50; phPayload[1] = 0x48; phPayload[2] = 0x4D; phPayload[3] = 0x4D
    putU32(&phPayload, 4, 1)       // keyCount
    putU32(&phPayload, 8, 0x4E2D)  // key "中"
    putU32(&phPayload, 12, 0)      // phrase offset
    phPayload[16] = 1; phPayload[17] = 0 // phrase count
    phPayload[18] = 1              // 1 scalar in phrase
    putU32(&phPayload, 19, 0x41)
    check(corpus.fuzzPhraseReadersForTesting(Data(phPayload), magic: [0x50, 0x48, 0x4D, 0x4D]) == 1,
          "valid PHMM payload reader returns phrase scalar")
    check(corpus.fuzzPhraseReadersForTesting(Data(phPayload), magic: [0x50, 0x48, 0x4D, 0x4D], limit: -1) == 0,
          "PHMM negative limit reader is clamped")
    let phNR = Data([0x4E, 0x52] + phPayload.dropFirst(2))
    check(corpus.fuzzPhraseReadersForTesting(phNR, magic: [0x4E, 0x52, 0x4D, 0x4D]) == 1,
          "valid NRMM payload reader returns phrase scalar")

    // Header validation: section bound must accept minimal valid and reject one byte short.
    var ph = [UInt8](repeating: 0, count: 18)
    ph[0] = 0x50; ph[1] = 0x48; ph[2] = 0x4D; ph[3] = 0x4D
    putU32(&ph, 4, 1)
    check(corpus.fuzzCorpusHeadersForTesting(Data(ph)).ph,
          "minimal valid PHMM header accepted")
    check(!corpus.fuzzCorpusHeadersForTesting(Data(ph.dropLast())).ph,
          "truncated PHMM header rejected")
    var nr = ph; nr[0] = 0x4E; nr[1] = 0x52
    check(corpus.fuzzCorpusHeadersForTesting(Data(nr)).nr,
          "minimal valid NRMM header accepted")
    var tg = [UInt8](repeating: 0, count: 22)
    tg[0] = 0x54; tg[1] = 0x47; tg[2] = 0x4D; tg[3] = 0x4D
    putU32(&tg, 4, 1)
    check(corpus.fuzzCorpusHeadersForTesting(Data(tg)).tg,
          "minimal valid TGMM header accepted")
    // Random/truncated WBMM/TGMM/NRMM/PHMM buffers must return safely (no crash/OOB).
    for i in 0..<300 {
        let size = 16 + rng.int(900)
        var bytes = [UInt8](repeating: 0, count: size)
        for j in 0..<bytes.count { bytes[j] = UInt8(rng.next() & 0xFF) }
        if i % 2 == 0 {
            bytes[0] = 0x57; bytes[1] = 0x42; bytes[2] = 0x4D; bytes[3] = 0x4D
            putU32(&bytes, 4, UInt32(rng.int(max(1, size * 4))))
            putU32(&bytes, 8, UInt32(rng.int(size + 8)))
            putU32(&bytes, 12, UInt32(rng.int(size + 8)))
        }
        _ = corpus.fuzzWBMMRawForTesting(Data(bytes), key: "a", limit: 3)
        _ = corpus.fuzzWBMMRawForTesting(Data(bytes), key: "中華", limit: -1)
        _ = corpus.fuzzWBMMContainsForTesting(Data(bytes), word: "ab")
        _ = corpus.fuzzWBMMContainsForTesting(Data(bytes), word: "")
        _ = corpus.fuzzCorpusHeadersForTesting(Data(bytes))
        _ = corpus.fuzzTGReadersForTesting(Data(bytes), limit: 3)
        _ = corpus.fuzzPhraseReadersForTesting(Data(bytes), magic: [0x50, 0x48, 0x4D, 0x4D], limit: 3)
        _ = corpus.fuzzPhraseReadersForTesting(Data(bytes), magic: [0x4E, 0x52, 0x4D, 0x4D], limit: 3)
        if i % 7 == 0 {
            bytes[0] = 0x54; bytes[1] = 0x47; bytes[2] = 0x4D; bytes[3] = 0x4D
            putU32(&bytes, 4, UInt32(rng.int(max(1, (size - 8) / 14))))
            _ = corpus.fuzzCorpusHeadersForTesting(Data(bytes))
            _ = corpus.fuzzTGReadersForTesting(Data(bytes), limit: 3)
            bytes[0] = 0x4E; bytes[1] = 0x52
            putU32(&bytes, 4, UInt32(rng.int(max(1, (size - 8) / 10))))
            _ = corpus.fuzzCorpusHeadersForTesting(Data(bytes))
            _ = corpus.fuzzPhraseReadersForTesting(Data(bytes), magic: [0x4E, 0x52, 0x4D, 0x4D], limit: 3)
            bytes[0] = 0x50; bytes[1] = 0x48
            putU32(&bytes, 4, UInt32(rng.int(max(1, (size - 8) / 10))))
            _ = corpus.fuzzCorpusHeadersForTesting(Data(bytes))
            _ = corpus.fuzzPhraseReadersForTesting(Data(bytes), magic: [0x50, 0x48, 0x4D, 0x4D], limit: 3)
        }
    }
    // Public negative-limit boundary calls must clamp without trapping.
    _ = corpus.suggestWordNgram(context: ["中"], limit: -1)
    _ = corpus.suggestJingjing(prefix: "中", limit: -1)
    _ = corpus.suggestPhrases(after: "中", limit: -1)
    _ = corpus.phraseCompletions(for: "中華", limit: -1)
    _ = corpus.completions(for: "中華", limit: -1)
    _ = EnglishBigram.shared.nextWords(after: "the", limit: -1)
    check(true, "corpus binary fuzz completed without crash")
}
