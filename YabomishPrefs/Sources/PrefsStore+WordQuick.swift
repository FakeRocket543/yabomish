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

    /// 3 字詞每字 1 碼的 H/T 排列；預設 HHH（每字首碼）。
    var wordQuickPattern3: String {
        get {
            access(keyPath: \.wordQuickPattern3)
            return WordQuickPattern.normalized(ud.string(forKey: "wordQuickPattern3") ?? "HHH",
                                               length: 3)
        }
        set {
            let normalized = WordQuickPattern.normalized(newValue, length: 3)
            withMutation(keyPath: \.wordQuickPattern3) { ud.set(normalized, forKey: "wordQuickPattern3") }
            postChange()
        }
    }
}
