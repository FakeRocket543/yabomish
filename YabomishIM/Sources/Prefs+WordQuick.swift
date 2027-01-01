import Foundation

// 4 碼詞快拼（實驗）偏好。詞碼表固定放 sharedDir/word_quick.tsv，
// 由使用者以 tools/build_word_quick.py 產生後在設定程式匯入；不提交字表。
extension YabomishPrefs {
    static var wordQuickEnabled: Bool {
        get { snapshotValue(\.wordQuickEnabled) }
        set {
            defaults.set(newValue, forKey: "wordQuickEnabled")
            refreshSnapshot()
        }
    }

    /// 每字 1 碼的 H/T 排列（H＝首碼、T＝尾碼）；預設 THTH（尾頭尾頭）。
    static var wordQuickPattern: String {
        get { snapshotValue(\.wordQuickPattern) }
        set {
            defaults.set(WordQuickPattern.normalized(newValue), forKey: "wordQuickPattern")
            refreshSnapshot()
        }
    }
}
