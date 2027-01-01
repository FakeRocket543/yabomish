import Foundation

/// Protocol to decouple Shared/ engine layer from concrete YabomishPrefs.
/// Inject a test-double to unit-test engines without UserDefaults.
protocol IMEPreferences {
    var suggestEnabled: Bool { get }
    var autoCommit: Bool { get }
    var fuzzyMatch: Bool { get }
    var showCodeHint: Bool { get }
    /// 本機 deterministic 輸入校訂提示（#89；預設關）。
    var proofreadEnabled: Bool { get }
    var suggestStrategy: String { get }
    var wordCorpus: String { get }
    var wordQuickEnabled: Bool { get }
    var charSuggest: Bool { get }
    var emojiSuggest: Bool { get }
    var emojiFirst: Bool { get }
    /// 完整聯想層順序（FEAT-004）；空陣列表示未設定，沿用 suggestStrategy 與 emojiFirst 推導。
    var suggestLayerOrder: [String] { get }
    var regionVariant: String { get }
    func domainEnabled(_ key: String) -> Bool
    func domainPriority(_ key: String) -> Int
    var punctuationPairing: Bool { get }
    var homophoneAutoExit: Bool { get }
    var afmSuggest: Bool { get }
    var afmNextSentence: Bool { get }
    var afmPauseSeconds: Double { get }
    var afmCandidateCount: Int { get }
    /// AFM 在英數模式啟用(POC opt-in,預設關):開啟時六閘放行、engPrefix 詞中壓制。
    var afmInEnglishMode: Bool { get }
    /// 繁體送出前轉簡體（variant-matrix: output-conversion；預設關，純嘸蝦米行為）
    var outputSimplified: Bool { get }
}

extension IMEPreferences {
    var proofreadEnabled: Bool { false }
}

/// Bridges the static YabomishPrefs into an instance conforming to IMEPreferences.
final class DefaultPreferences: IMEPreferences {
    static let shared = DefaultPreferences()
    var suggestEnabled: Bool { YabomishPrefs.suggestEnabled }
    var autoCommit: Bool { YabomishPrefs.autoCommit }
    var fuzzyMatch: Bool { YabomishPrefs.fuzzyMatch }
    var showCodeHint: Bool { YabomishPrefs.showCodeHint }
    var proofreadEnabled: Bool { YabomishPrefs.proofreadEnabled }
    var suggestStrategy: String { YabomishPrefs.suggestStrategy }
    var wordCorpus: String { YabomishPrefs.wordCorpus }
    var wordQuickEnabled: Bool { YabomishPrefs.wordQuickEnabled }
    var charSuggest: Bool { YabomishPrefs.charSuggest }
    var emojiSuggest: Bool { YabomishPrefs.emojiSuggest }
    var emojiFirst: Bool { YabomishPrefs.emojiFirst }
    var suggestLayerOrder: [String] { YabomishPrefs.suggestLayerOrder }
    var regionVariant: String { YabomishPrefs.regionVariant }
    func domainEnabled(_ key: String) -> Bool { YabomishPrefs.domainEnabled(key) }
    func domainPriority(_ key: String) -> Int { YabomishPrefs.domainPriority(key) }
    var punctuationPairing: Bool { YabomishPrefs.punctuationPairing }
    var homophoneAutoExit: Bool { YabomishPrefs.homophoneAutoExit }
    var afmSuggest: Bool { YabomishPrefs.afmSuggest }
    var afmNextSentence: Bool { YabomishPrefs.afmNextSentence }
    var afmPauseSeconds: Double { YabomishPrefs.afmPauseSeconds }
    var afmCandidateCount: Int { YabomishPrefs.afmCandidateCount }
    var afmInEnglishMode: Bool { YabomishPrefs.afmInEnglishMode }
    var outputSimplified: Bool { YabomishPrefs.outputSimplified }
}
