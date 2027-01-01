import Foundation

// 蝦米詞快拼（實驗；3／4 碼詞輸入）偏好。詞碼表固定放 sharedDir/word_quick.tsv，
// 由使用者以 tools/build_word_quick.py 產生後在設定程式匯入；不提交字表。
extension YabomishPrefs {
    static var wordQuickEnabled: Bool {
        get { snapshotValue(\.wordQuickEnabled) }
        set {
            defaults.set(newValue, forKey: "wordQuickEnabled")
            refreshSnapshot()
        }
    }

    /// 4字排列（H＝首碼、T＝尾碼）；預設 HHHH，補碼 HHHHT（5碼）。
    static var wordQuickPattern: String {
        get { snapshotValue(\.wordQuickPattern) }
        set {
            defaults.set(WordQuickPattern.normalizedForWord(newValue, wordLength: 4), forKey: "wordQuickPattern")
            refreshSnapshot()
        }
    }

    /// 3字排列（H＝首碼、T＝尾碼）；預設 HHH，補碼 HHHT（4碼）。
    static var wordQuickPattern3: String {
        get { snapshotValue(\.wordQuickPattern3) }
        set {
            defaults.set(WordQuickPattern.normalizedForWord(newValue, wordLength: 3), forKey: "wordQuickPattern3")
            refreshSnapshot()
        }
    }

    static var wordQuickUseMoedict: Bool {
        get { snapshotValue(\.wordQuickUseMoedict) }
        set { defaults.set(newValue, forKey: "wordQuickUseMoedict"); refreshSnapshot() }
    }
    static var wordQuickUseWiki: Bool {
        get { snapshotValue(\.wordQuickUseWiki) }
        set { defaults.set(newValue, forKey: "wordQuickUseWiki"); refreshSnapshot() }
    }
    static var wordQuickUseNews: Bool {
        get { snapshotValue(\.wordQuickUseNews) }
        set { defaults.set(newValue, forKey: "wordQuickUseNews"); refreshSnapshot() }
    }
    static var wordQuickWikiThreshold: Int {
        get { snapshotValue(\.wordQuickWikiThreshold) }
        set {
            let allowed = [50, 100, 200]
            defaults.set(allowed.contains(newValue) ? newValue : 100, forKey: "wordQuickWikiThreshold")
            refreshSnapshot()
        }
    }
    static var wordQuickAdvEnabled: Bool {
        get { snapshotValue(\.wordQuickAdvEnabled) }
        set { defaults.set(newValue, forKey: "wordQuickAdvEnabled"); refreshSnapshot() }
    }
    static var wordQuickGeneralDictEnabled: Bool {
        get { snapshotValue(\.wordQuickGeneralDictEnabled) }
        set { defaults.set(newValue, forKey: "wordQuickGeneralDictEnabled"); refreshSnapshot() }
    }
}
