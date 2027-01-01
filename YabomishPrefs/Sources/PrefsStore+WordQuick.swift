import Foundation

extension PrefsStore {
    var wordQuickEnabled: Bool {
        get { access(keyPath: \.wordQuickEnabled); return ud.object(forKey: "wordQuickEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.wordQuickEnabled) { ud.set(newValue, forKey: "wordQuickEnabled") }; postChange() }
    }

    /// 每字 1 碼的 H/T 排列（H＝首碼、T＝尾碼）；預設 HHHH（每字首碼）。
    var wordQuickPattern: String {
        get {
            access(keyPath: \.wordQuickPattern)
            return WordQuickPattern.normalized(ud.string(forKey: "wordQuickPattern") ?? "HHHH")
        }
        set {
            let normalized = WordQuickPattern.normalized(newValue)
            withMutation(keyPath: \.wordQuickPattern) { ud.set(normalized, forKey: "wordQuickPattern") }
            postChange()
        }
    }
}
