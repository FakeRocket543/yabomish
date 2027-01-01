import Foundation

extension PrefsStore {
    var wordQuickEnabled: Bool {
        get { access(keyPath: \.wordQuickEnabled); return ud.object(forKey: "wordQuickEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.wordQuickEnabled) { ud.set(newValue, forKey: "wordQuickEnabled") }; postChange() }
    }

    /// 4字排列（H＝首碼、T＝尾碼）；預設 HHHH，補碼 HHHHT（5碼）。
    var wordQuickPattern: String {
        get {
            access(keyPath: \.wordQuickPattern)
            return WordQuickPattern.normalizedForWord(ud.string(forKey: "wordQuickPattern") ?? "HHHH",
                                                       wordLength: 4)
        }
        set {
            let normalized = WordQuickPattern.normalizedForWord(newValue, wordLength: 4)
            withMutation(keyPath: \.wordQuickPattern) { ud.set(normalized, forKey: "wordQuickPattern") }
            postChange()
        }
    }

    /// 3字排列（H＝首碼、T＝尾碼）；預設 HHH，補碼 HHHT（4碼）。
    var wordQuickPattern3: String {
        get {
            access(keyPath: \.wordQuickPattern3)
            return WordQuickPattern.normalizedForWord(ud.string(forKey: "wordQuickPattern3") ?? "HHH",
                                                       wordLength: 3)
        }
        set {
            let normalized = WordQuickPattern.normalizedForWord(newValue, wordLength: 3)
            withMutation(keyPath: \.wordQuickPattern3) { ud.set(normalized, forKey: "wordQuickPattern3") }
            postChange()
        }
    }

    var wordQuickUseMoedict: Bool {
        get { access(keyPath: \.wordQuickUseMoedict); return ud.object(forKey: "wordQuickUseMoedict") as? Bool ?? true }
        set { withMutation(keyPath: \.wordQuickUseMoedict) { ud.set(newValue, forKey: "wordQuickUseMoedict") }; postChange() }
    }
    var wordQuickUseWiki: Bool {
        get { access(keyPath: \.wordQuickUseWiki); return ud.object(forKey: "wordQuickUseWiki") as? Bool ?? true }
        set { withMutation(keyPath: \.wordQuickUseWiki) { ud.set(newValue, forKey: "wordQuickUseWiki") }; postChange() }
    }
    var wordQuickUseNews: Bool {
        get { access(keyPath: \.wordQuickUseNews); return ud.object(forKey: "wordQuickUseNews") as? Bool ?? true }
        set { withMutation(keyPath: \.wordQuickUseNews) { ud.set(newValue, forKey: "wordQuickUseNews") }; postChange() }
    }
    var wordQuickWikiThreshold: Int {
        get {
            access(keyPath: \.wordQuickWikiThreshold)
            let raw = ud.object(forKey: "wordQuickWikiThreshold") as? Int ?? 100
            return [50, 100, 200].contains(raw) ? raw : 100
        }
        set {
            let allowed = [50, 100, 200]
            withMutation(keyPath: \.wordQuickWikiThreshold) {
                ud.set(allowed.contains(newValue) ? newValue : 100, forKey: "wordQuickWikiThreshold")
            }
            postChange()
        }
    }
    var wordQuickAdvEnabled: Bool {
        get { access(keyPath: \.wordQuickAdvEnabled); return ud.object(forKey: "wordQuickAdvEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.wordQuickAdvEnabled) { ud.set(newValue, forKey: "wordQuickAdvEnabled") }; postChange() }
    }
    var wordQuickGeneralDictEnabled: Bool {
        get { access(keyPath: \.wordQuickGeneralDictEnabled); return ud.object(forKey: "wordQuickGeneralDictEnabled") as? Bool ?? false }
        set { withMutation(keyPath: \.wordQuickGeneralDictEnabled) { ud.set(newValue, forKey: "wordQuickGeneralDictEnabled") }; postChange() }
    }
}
