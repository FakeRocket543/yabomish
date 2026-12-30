import Foundation

// Context Switcher（前後文情境設定檔）偏好；nano 變體整段編譯排除。
#if !MINIMAL
extension YabomishPrefs {
    static var currentContext: String? {
        get { snapshotValue(\.currentContext) }
        set {
            defaults.set(newValue, forKey: "currentContext")
            refreshSnapshot()
        }
    }

    static func applyProfile(_ profile: ContextProfile) {
        // 一次寫齊所有鍵再統一重讀快照：逐 setter 寫入會各觸發一次
        // refreshSnapshot，跨行程觀察端也可能讀到只套了一半的 profile。
        defaults.set(profile.suggestEnabled, forKey: "suggestEnabled")
        defaults.set(profile.suggestStrategy, forKey: "suggestStrategy")
        // 語境保存的完整順序（FEAT-004）。舊語境沒有這個欄位：清掉鍵，改由舊策略推導，行為與以前相同。
        if let order = profile.suggestLayerOrder, !order.isEmpty {
            defaults.set(order, forKey: "suggestLayerOrder")
        } else {
            defaults.removeObject(forKey: "suggestLayerOrder")
        }
        defaults.set(profile.charSuggest, forKey: "charSuggest")
        defaults.set(profile.wordCorpus, forKey: "wordCorpus")
        defaults.set(profile.regionVariant, forKey: "regionVariant")
        defaults.set(profile.fuzzyMatch, forKey: "fuzzyMatch")
        defaults.set(profile.autoCommit, forKey: "autoCommit")
        defaults.set(profile.domainOrder, forKey: "domainOrder")
        // Clear all domain toggles first, then apply profile's
        for (key, _) in defaults.dictionaryRepresentation() where key.hasPrefix("domain_") && !key.hasSuffix("_pri") {
            defaults.set(false, forKey: key)
        }
        for (key, val) in profile.domainEnabled {
            defaults.set(val, forKey: key)
        }
        defaults.set(profile.code, forKey: "currentContext")
        refreshSnapshot()
        postPrefsChanged()
    }
}
#endif
