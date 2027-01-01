import Foundation

func testInputProofreader() {
    let known: (String) -> Bool? = { _ in true }
    let unknown: (String) -> Bool? = { _ in false }

    let rep3 = InputProofreader.analyze("打打打", containsWord: known)
    check(rep3.contains(where: { $0.kind == .repeatedCharacters && $0.message.contains("打打打") }),
          "three repeated Han chars flagged: \(rep3)")

    let doubleNormal = InputProofreader.analyze("謝謝", containsWord: known)
    check(!doubleNormal.contains(where: { $0.kind == .repeatedCharacters }), "禮貌重疊詞 謝謝 not flagged")

    let particle = InputProofreader.analyze("的的", containsWord: known)
    check(particle.contains(where: { $0.kind == .repeatedCharacters && $0.message.contains("的的") }),
          "double particle 的的 flagged")

    let repeatedWord = InputProofreader.analyze("台北 台北", containsWord: known)
    check(repeatedWord.contains(where: { $0.kind == .repeatedWord && $0.message.contains("台北 台北") }),
          "adjacent repeated word flagged: \(repeatedWord)")

    let repeatedEnglish = InputProofreader.analyze("hello hello", containsWord: known)
    check(repeatedEnglish.contains(where: { $0.kind == .repeatedWord && $0.text == "hello hello" }),
          "adjacent repeated English word flagged")

    let missing = InputProofreader.analyze("這是火星詞", containsWord: unknown)
    check(missing.contains(where: { $0.kind == .unknownWord && $0.text.contains("火星") }),
          "unknown newest Chinese token flagged: \(missing)")

    let present = InputProofreader.analyze("這是牛肉麵", containsWord: known)
    check(!present.contains(where: { $0.kind == .unknownWord }), "known word not flagged")

    let noLexicon = InputProofreader.analyze("火星詞", containsWord: nil)
    check(!noLexicon.contains(where: { $0.kind == .unknownWord }), "nil lexicon skips unknown-word hint")

    let nilDictionary: (String) -> Bool? = { _ in nil }
    let unavailable = InputProofreader.analyze("火星詞", containsWord: nilDictionary)
    check(!unavailable.contains(where: { $0.kind == .unknownWord }), "unavailable lexicon skips unknown-word hint")

    checkEqual(InputProofreader.recentWindow("abcdef", maxChars: 3), "def", "recent window takes suffix")
    checkEqual(InputProofreader.analyze("", containsWord: known), [], "empty window no issues")
    checkEqual(InputProofreader.analyze("。，！", containsWord: known), [], "punctuation only no issues")

    // 自訂 tokenizer（可測試純邏輯、不依賴 NLTokenizer 分詞結果）
    let custom = InputProofreader.analyze("甲乙甲乙", tokenize: { _ in ["甲乙", "甲乙"] },
                                         containsWord: known)
    check(custom.contains(where: { $0.kind == .repeatedWord && $0.text == "甲乙 甲乙" }),
          "custom tokenizer repeated word")
}
