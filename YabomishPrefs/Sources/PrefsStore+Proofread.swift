import Foundation

extension PrefsStore {
    /// 本機 deterministic 輸入校訂提示（#89；預設關）。
    var proofreadEnabled: Bool {
        get { access(keyPath: \.proofreadEnabled); return ud.object(forKey: "proofreadEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.proofreadEnabled) { ud.set(newValue, forKey: "proofreadEnabled") }; postChange() }
    }
}
