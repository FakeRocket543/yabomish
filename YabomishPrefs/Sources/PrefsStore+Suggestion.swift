import Foundation

extension PrefsStore {
    /// 候選顯示時 Shift+數字鍵輸出："symbol"（預設）／"digit"；nano 也有此行為。
    var shiftDigitOutput: String {
        get { access(keyPath: \.shiftDigitOutput); return ud.string(forKey: "shiftDigitOutput") ?? "symbol" }
        set { withMutation(keyPath: \.shiftDigitOutput) { ud.set(newValue, forKey: "shiftDigitOutput") }; postChange() }
    }
}

#if !MINIMAL
extension PrefsStore {
    // MARK: - Suggestion

    var suggestEnabled: Bool {
        get { access(keyPath: \.suggestEnabled); return ud.object(forKey: "suggestEnabled") as? Bool ?? true }
        set { withMutation(keyPath: \.suggestEnabled) { ud.set(newValue, forKey: "suggestEnabled") }; postChange() }
    }
    var arrowNavigateSuggest: Bool {
        get { access(keyPath: \.arrowNavigateSuggest); return ud.object(forKey: "arrowNavigateSuggest") as? Bool ?? true }
        set { withMutation(keyPath: \.arrowNavigateSuggest) { ud.set(newValue, forKey: "arrowNavigateSuggest") }; postChange() }
    }
    var suggestStrategy: String {
        get { access(keyPath: \.suggestStrategy); return ud.string(forKey: "suggestStrategy") ?? "general" }
        set {
            withMutation(keyPath: \.suggestStrategy) {
                ud.set(newValue, forKey: "suggestStrategy")
                // 舊策略被改寫時，已保存的完整順序可能已過時，清掉讓舊策略重新生效（FEAT-004）
                ud.removeObject(forKey: "suggestLayerOrder")
            }
            postChange()
        }
    }
    /// 完整聯想層順序（FEAT-004）。空陣列表示未設定。
    var suggestLayerOrder: [String] {
        get { access(keyPath: \.suggestLayerOrder); return ud.stringArray(forKey: "suggestLayerOrder") ?? [] }
        set {
            withMutation(keyPath: \.suggestLayerOrder) {
                if newValue.isEmpty { ud.removeObject(forKey: "suggestLayerOrder") }
                else { ud.set(newValue, forKey: "suggestLayerOrder") }
            }
            postChange()
        }
    }
    var wordCorpus: String {
        get { access(keyPath: \.wordCorpus); return ud.string(forKey: "wordCorpus") ?? "wiki" }
        set { withMutation(keyPath: \.wordCorpus) { ud.set(newValue, forKey: "wordCorpus") }; postChange() }
    }
    var regionVariant: String {
        get { access(keyPath: \.regionVariant); return ud.string(forKey: "regionVariant") ?? "tw" }
        set { withMutation(keyPath: \.regionVariant) { ud.set(newValue, forKey: "regionVariant") }; postChange() }
    }
    var charSuggest: Bool {
        get { access(keyPath: \.charSuggest); return ud.object(forKey: "charSuggest") as? Bool ?? true }
        set { withMutation(keyPath: \.charSuggest) { ud.set(newValue, forKey: "charSuggest") }; postChange() }
    }
    var emojiSuggest: Bool {
        get { access(keyPath: \.emojiSuggest); return ud.object(forKey: "emojiSuggest") as? Bool ?? true }
        set { withMutation(keyPath: \.emojiSuggest) { ud.set(newValue, forKey: "emojiSuggest") }; postChange() }
    }
    var emojiFirst: Bool {
        get { access(keyPath: \.emojiFirst); return ud.object(forKey: "emojiFirst") as? Bool ?? true }
        set { withMutation(keyPath: \.emojiFirst) { ud.set(newValue, forKey: "emojiFirst") }; postChange() }
    }
    /// 聯想列預先反白第一個候選（預設關）。關閉時聯想顯示不反白，
    /// 數字鍵仍可選詞、方向鍵從第一個候選開始導航
    var afmSuggest: Bool {
        get { access(keyPath: \.afmSuggest); return ud.object(forKey: "afmSuggest") as? Bool ?? false }
        set { withMutation(keyPath: \.afmSuggest) { ud.set(newValue, forKey: "afmSuggest") }; postChange() }
    }
    var afmCandidateCount: Int {
        get { access(keyPath: \.afmCandidateCount); return min(3, max(1, ud.object(forKey: "afmCandidateCount") as? Int ?? 2)) }
        set { withMutation(keyPath: \.afmCandidateCount) { ud.set(min(3, max(1, newValue)), forKey: "afmCandidateCount") }; postChange() }
    }
    var afmPauseSeconds: Double {
        get { access(keyPath: \.afmPauseSeconds); return min(10.0, max(0.5, ud.object(forKey: "afmPauseSeconds") as? Double ?? 1.2)) }
        set { withMutation(keyPath: \.afmPauseSeconds) { ud.set(min(10.0, max(0.5, newValue)), forKey: "afmPauseSeconds") }; postChange() }
    }
    /// 一般聯想候選窗停留秒數；首次升級未設定新 key 時 fallback 舊共用 afmDisplayTimeout。
    var suggestDisplayTimeout: Double {
        get {
            access(keyPath: \.suggestDisplayTimeout)
            if let value = ud.object(forKey: "suggestDisplayTimeout") as? Double {
                return min(10.0, max(0, value))
            }
            return min(10.0, max(0, ud.object(forKey: "afmDisplayTimeout") as? Double ?? 6.0))
        }
        set { withMutation(keyPath: \.suggestDisplayTimeout) { ud.set(min(10.0, max(0, newValue)), forKey: "suggestDisplayTimeout") }; postChange() }
    }
    /// AFM 建議顯示秒數（只影響 AFM；與一般聯想分開）。
    var afmDisplayTimeout: Double {
        get { access(keyPath: \.afmDisplayTimeout); return min(10.0, max(0, ud.object(forKey: "afmDisplayTimeout") as? Double ?? 6.0)) }
        set { withMutation(keyPath: \.afmDisplayTimeout) { ud.set(min(10.0, max(0, newValue)), forKey: "afmDisplayTimeout") }; postChange() }
    }
    var afmNextSentence: Bool {
        get { access(keyPath: \.afmNextSentence); return ud.object(forKey: "afmNextSentence") as? Bool ?? false }
        set { withMutation(keyPath: \.afmNextSentence) { ud.set(newValue, forKey: "afmNextSentence") }; postChange() }
    }
    /// 英數模式 AFM 續寫 opt-in（預設關，POC）：開啟後英數模式停頓且組字已空時，
    /// 亦由系統小模型依最近語境續寫英文；詞中（engPrefix 非空）仍由英文聯想主導、不搶候選窗
    var afmInEnglishMode: Bool {
        get { access(keyPath: \.afmInEnglishMode); return ud.object(forKey: "afmInEnglishMode") as? Bool ?? false }
        set { withMutation(keyPath: \.afmInEnglishMode) { ud.set(newValue, forKey: "afmInEnglishMode") }; postChange() }
    }
    var suggestPreselect: Bool {
        get { access(keyPath: \.suggestPreselect); return ud.object(forKey: "suggestPreselect") as? Bool ?? false }
        set { withMutation(keyPath: \.suggestPreselect) { ud.set(newValue, forKey: "suggestPreselect") }; postChange() }
    }

    // MARK: - Domain ordering

    var domainOrder: [String] {
        get { access(keyPath: \.domainOrder); return ud.stringArray(forKey: "domainOrder") ?? [] }
        set { withMutation(keyPath: \.domainOrder) { ud.set(newValue, forKey: "domainOrder") }; postChange() }
    }
}
#endif

extension PrefsStore {
    /// 語料等級:lite(基本款~15MB)/full(全量~100MB)/none(不下載)
    /// 值域無夾限字串——IM 端 DataDownloader 只認三值,異常值落入 lite 分支(manifest url 後備)
    var corpusVariant: String {
        get { access(keyPath: \.corpusVariant); return ud.string(forKey: "corpusVariant") ?? "lite" }
        set { withMutation(keyPath: \.corpusVariant) { ud.set(newValue, forKey: "corpusVariant") }; postChange() }
    }
}
