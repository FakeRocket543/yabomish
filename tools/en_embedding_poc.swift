import Foundation
import NaturalLanguage

// English embedding substitution POC for issue #94.
// Run: xcrun swift tools/en_embedding_poc.swift
// macOS 14+; NaturalLanguage framework; on-device, no network calls in this script.

struct WordCase {
    let word: String
    let goodSynonyms: Set<String>
    let badRelated: Set<String>
}

func cosine(_ a: [Double], _ b: [Double]) -> Double? {
    let n = min(a.count, b.count)
    guard n > 0 else { return nil }
    var dot = 0.0, na = 0.0, nb = 0.0
    for i in 0..<n { dot += a[i]*b[i]; na += a[i]*a[i]; nb += b[i]*b[i] }
    guard na > 0, nb > 0 else { return nil }
    return dot / sqrt(na * nb)
}

func pct(_ value: Double) -> String { String(format: "%.3f", value) }

print("## POC: English embedding word substitution")
print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")

let wordEmbedding = NLEmbedding.wordEmbedding(for: .english)
let sentenceEmbedding = NLEmbedding.sentenceEmbedding(for: .english)
let contextual = NLContextualEmbedding(language: .english)

print("\n### Models")
if let w = wordEmbedding {
    print("- wordEmbedding(.english): available, vocab=\(w.vocabularySize), dim=\(w.dimension), revision=\(w.revision)")
} else { print("- wordEmbedding(.english): nil") }
if let s = sentenceEmbedding {
    print("- sentenceEmbedding(.english): available, dim=\(s.dimension), revision=\(s.revision)")
} else { print("- sentenceEmbedding(.english): nil") }
if let c = contextual {
    print("- contextual(.english): id=\(c.modelIdentifier), dim=\(c.dimension), maxTokens=\(c.maximumSequenceLength), assets=\(c.hasAvailableAssets), languages=\(c.languages.count)")
} else { print("- contextual(.english): nil") }

let wordCases: [WordCase] = [
    WordCase(word: "happy", goodSynonyms: ["glad", "cheerful", "joyful", "delighted", "pleased", "content"], badRelated: ["miserable", "sad", "angry", "thing"]),
    WordCase(word: "quick", goodSynonyms: ["fast", "rapid", "swift", "speedy", "prompt", "effortless"], badRelated: ["slow", "quicker", "easy", "handy"]),
    WordCase(word: "big", goodSynonyms: ["large", "huge", "great", "massive", "enormous"], badRelated: ["small", "little", "happy", "heck"]),
    WordCase(word: "buy", goodSynonyms: ["purchase", "purchasing", "shop", "acquiring"], badRelated: ["sell", "sells", "buying", "selling"]),
    WordCase(word: "computer", goodSynonyms: ["workstation", "mainframe", "laptop", "pc", "machine"], badRelated: ["software", "folder", "mouse"]),
    WordCase(word: "house", goodSynonyms: ["home", "residence", "dwelling", "apartment", "building"], badRelated: ["room", "household", "repository"]),
    WordCase(word: "car", goodSynonyms: ["vehicle", "automobile", "truck", "sedan"], badRelated: ["train", "motor", "auto"]),
    WordCase(word: "beautiful", goodSynonyms: ["pretty", "lovely", "gorgeous", "attractive", "handsome"], badRelated: ["ugly", "nice", "wonderful"]),
    WordCase(word: "angry", goodSynonyms: ["mad", "furious", "upset", "annoyed", "irate"], badRelated: ["happy", "calm", "glad"]),
    WordCase(word: "food", goodSynonyms: ["meal", "eating", "dish", "cuisine"], badRelated: ["feed", "drink", "water"]),
]

func lexicalClass(_ word: String) -> String {
    let tagger = NLTagger(tagSchemes: [.lexicalClass])
    tagger.string = word
    let tag = tagger.tag(at: word.startIndex, unit: .word, scheme: .lexicalClass).0
    return tag?.rawValue ?? "nil"
}

if let w = wordEmbedding {
    print("\n### Word neighbors (top 5) + POS")
    var totalTop = 0, goodHits = 0, badHits = 0, otherHits = 0
    for c in wordCases {
        let neighbors = w.neighbors(for: c.word, maximumCount: 5)
        let formatted = neighbors.map { "\($0.0)[\(lexicalClass($0.0))] \(String(format: "%.2f", $0.1))" }.joined(separator: ", ")
        print("- \(c.word)[\(lexicalClass(c.word))]: \(formatted)")
        totalTop += neighbors.count
        for (n, _) in neighbors {
            if c.goodSynonyms.contains(n) { goodHits += 1 }
            else if c.badRelated.contains(n) { badHits += 1 }
            else { otherHits += 1 }
        }
    }
    print("- top-5 counts: total=\(totalTop), curated-good=\(goodHits), curated-bad=\(badHits), unclassified=\(otherHits)")

    print("\n### Curated word-pair distances (wordEmbedding.distance; lower = closer)")
    let goodPairs: [(String, String)] = [
        ("happy", "glad"), ("quick", "fast"), ("big", "large"), ("buy", "purchase"),
        ("house", "home"), ("car", "automobile"), ("beautiful", "pretty"), ("angry", "mad"), ("food", "meal"),
    ]
    let badPairs: [(String, String)] = [
        ("happy", "miserable"), ("quick", "slow"), ("big", "small"), ("buy", "sell"),
        ("house", "repository"), ("car", "train"), ("beautiful", "ugly"), ("angry", "happy"), ("food", "drink"),
    ]
    func average(_ pairs: [(String, String)], _ fn: (String, String) -> Double?) -> (Double, Int, Int) {
        var vals: [Double] = []; var nilCount = 0
        for (a, b) in pairs { if let d = fn(a, b) { vals.append(d) } else { nilCount += 1 } }
        return (vals.reduce(0, +) / Double(max(vals.count, 1)), vals.count, nilCount)
    }
    for (a, b) in goodPairs {
        let d = w.distance(between: a, and: b)
        print("- GOOD \(a) ~ \(b): \(pct(d))")
    }
    for (a, b) in badPairs {
        let d = w.distance(between: a, and: b)
        print("- BAD  \(a) ~ \(b): \(pct(d))")
    }
    let avgGood = average(goodPairs) { w.distance(between: $0, and: $1) }
    let avgBad = average(badPairs) { w.distance(between: $0, and: $1) }
    print("- averages: good=\(pct(avgGood.0)) (n=\(avgGood.1)), bad=\(pct(avgBad.0)) (n=\(avgBad.1))")

    print("\n### Word-level substitution candidates (raw neighbors; filtering required)")
    let substitutions: [(sentence: String, target: String)] = [
        ("The computer is fast", "computer"),
        ("I am happy", "happy"),
        ("She bought a big house", "big"),
        ("This car is quick", "quick"),
        ("Please send me the file", "file"),
    ]
    for sub in substitutions {
        let raw = w.neighbors(for: sub.target, maximumCount: 6).map(\.0)
        let posOrig = lexicalClass(sub.target)
        let filtered = raw.filter { lexicalClass($0) == posOrig }
        print("- \"\(sub.sentence)\" target=\(sub.target)[\(posOrig)] raw=\(raw) samePOS=\(filtered)")
    }
}

if let s = sentenceEmbedding {
    print("\n### Sentence embeddings (sentenceEmbedding .english; distance 0..2, lower = closer)")
    let pairs: [(label: String, a: String, b: String)] = [
        ("GOOD", "I love apples", "I like apples"),
        ("GOOD", "The computer is fast", "The laptop is fast"),
        ("GOOD", "The computer is fast", "The workstation is fast"),
        ("GOOD", "He is happy", "He is glad"),
        ("GOOD", "Please send me the file", "Please send me the document"),
        ("GOOD", "She bought a big house", "She bought a large house"),
        ("GOOD", "This car is quick", "This car is fast"),
        ("BAD", "I love apples", "I hate bananas"),
        ("BAD", "The computer is fast", "The food is fast"),
        ("BAD", "He is happy", "He is miserable"),
        ("BAD", "Please send me the file", "Please delete the file"),
        ("BAD", "She bought a big house", "She sold a small house"),
        ("BAD", "This car is quick", "This car is slow"),
    ]
    var good: [(String, Double)] = []; var bad: [(String, Double)] = []
    for p in pairs {
        let d = s.distance(between: p.a, and: p.b)
        print("- \(p.label) \(pct(d)): \"\(p.a)\" ~ \"\(p.b)\"")
        if p.label == "GOOD" { good.append((p.b, d)) } else { bad.append((p.b, d)) }
    }
    let gvals = good.map(\.1), bvals = bad.map(\.1)
    print("- summary: GOOD min=\(pct(gvals.min() ?? 0)) max=\(pct(gvals.max() ?? 0)) avg=\(pct(gvals.reduce(0,+)/Double(gvals.count))); BAD min=\(pct(bvals.min() ?? 0)) max=\(pct(bvals.max() ?? 0)) avg=\(pct(bvals.reduce(0,+)/Double(bvals.count)))")
    print("\n### Threshold sweep (accept substitution if sentence distance <= threshold)")
    for t in [0.25, 0.30, 0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 0.70] {
        let tp = gvals.filter { $0 <= t }.count
        let fp = bvals.filter { $0 <= t }.count
        print("- threshold \(pct(t)): GOOD accepted=\(tp)/\(gvals.count), BAD accepted=\(fp)/\(bvals.count)")
    }
} else { print("\n(sentenceEmbedding unavailable; skipping sentence benchmark)") }

if let c = contextual, c.hasAvailableAssets {
    print("\n### Contextual embedding (.english) pooled sentence similarity (cosine; higher = closer)")
    func pooled(_ text: String) -> [Double]? {
        guard let result = try? c.embeddingResult(for: text, language: .english) else { return nil }
        var sum: [Double] = []; var n = 0
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { v, _ in
            if sum.isEmpty { sum = Array(repeating: 0, count: v.count) }
            for i in 0..<min(sum.count, v.count) { sum[i] += v[i] }
            n += 1; return true
        }
        guard n > 0 else { return nil }
        return sum.map { $0 / Double(n) }
    }
    let pairs = [
        ("GOOD", "The computer is fast", "The laptop is fast"),
        ("GOOD", "I love apples", "I like apples"),
        ("GOOD", "Please send me the file", "Please send me the document"),
        ("BAD", "The computer is fast", "The food is fast"),
        ("BAD", "I love apples", "I hate bananas"),
        ("BAD", "Please send me the file", "Please delete the file"),
        ("BAD", "He is happy", "He is miserable"),
    ]
    let t0 = Date()
    for p in pairs {
        if let a = pooled(p.1), let b = pooled(p.2), let sim = cosine(a, b) {
            print("- \(p.0) cosine=\(pct(sim)): \"\(p.1)\" ~ \"\(p.2)\"")
        } else { print("- \(p.0) unavailable: \"\(p.1)\" ~ \"\(p.2)\"") }
    }
    print("- timing: \(String(format: "%.3f", Date().timeIntervalSince(t0)))s for \(pairs.count) pairs (2 embeddings each)")
} else { print("\n(contextual .english unavailable or assets missing; skipping)") }

print("\n### Timing")
if let w = wordEmbedding {
    let t0 = Date()
    var count = 0
    for c in wordCases { count += w.neighbors(for: c.word, maximumCount: 5).count }
    let ms = Date().timeIntervalSince(t0) * 1000
    print("- word neighbors: \(count) results across \(wordCases.count) words in \(String(format: "%.2f", ms)) ms")
}
if let s = sentenceEmbedding {
    let pairs = [("The computer is fast", "The laptop is fast"), ("I love apples", "I like apples"), ("Please send me the file", "Please delete the file")]
    let t0 = Date()
    for (a, b) in pairs { _ = s.distance(between: a, and: b) }
    let ms = Date().timeIntervalSince(t0) * 1000
    print("- sentence distances: \(pairs.count) pairs in \(String(format: "%.2f", ms)) ms")
}
