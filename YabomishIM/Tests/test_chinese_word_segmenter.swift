import Foundation

func testChineseWordSegmenter() {
    let sample = "今天天氣很好，我想去台北車站附近吃牛肉麵，順便買一些水果。"
    let segments = ChineseWordSegmenter.segments(in: sample)
    let words = segments.map(\.text)
    check(!words.isEmpty, "NLTokenizer traditional Chinese segments non-empty")
    for expected in ["今天", "天氣", "台北", "車站", "牛肉麵", "水果", "順便"] {
        check(words.contains(expected), "segment sample contains \(expected), got \(words)")
    }
    check(!words.contains("，") && !words.contains("。"), "segments exclude punctuation")
    check(segments.allSatisfy { String(sample[$0.range]) == $0.text }, "segment ranges slice back to token")
    check(segments.allSatisfy { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }, "segments have non-empty trimmed text")

    checkEqual(ChineseWordSegmenter.words(in: ""), [], "empty text has no segments")
    checkEqual(ChineseWordSegmenter.words(in: "，。！？ \n\t"), [], "punctuation/whitespace only has no segments")

    let mixed = ChineseWordSegmenter.words(in: "I like 台北 101 and 牛肉麵")
    check(mixed.contains("like") && mixed.contains("101") && mixed.contains("牛肉麵"),
          "mixed English/number/Chinese keeps tokens, got \(mixed)")

    let simplified = ChineseWordSegmenter.words(in: "今天天气很好，我想吃牛肉面", language: .simplifiedChinese)
    check(simplified.contains("天气") && simplified.contains("牛肉面"),
          "simplified Chinese language path works, got \(simplified)")
}
