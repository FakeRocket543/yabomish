import Foundation

// 本機 deterministic 輸入校訂提示（#89；預設關）。
extension YabomishPrefs {
    static var proofreadEnabled: Bool {
        get { snapshotValue(\.proofreadEnabled) }
        set {
            defaults.set(newValue, forKey: "proofreadEnabled")
            refreshSnapshot()
        }
    }
}
