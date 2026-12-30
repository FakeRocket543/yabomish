import Foundation

// 英文候選樣式（中英分色）與英文模式偏好。
extension PrefsStore {
    // MARK: - 英文候選樣式（中英分色；IM 端同名鍵，空值=逐項沿用中文設定）
    var englishStyleLinked: Bool {
        get { access(keyPath: \.englishStyleLinked); return ud.object(forKey: "englishStyleLinked") as? Bool ?? true }
        set { withMutation(keyPath: \.englishStyleLinked) { ud.set(newValue, forKey: "englishStyleLinked") }; postChange() }
    }
    var engTextColor: String {
        get { access(keyPath: \.engTextColor); return ud.string(forKey: "engTextColor") ?? "" }
        set { withMutation(keyPath: \.engTextColor) { ud.set(newValue, forKey: "engTextColor") }; postChange() }
    }
    var engFontName: String {
        get { access(keyPath: \.engFontName); return ud.string(forKey: "engFontName") ?? "" }
        set { withMutation(keyPath: \.engFontName) { ud.set(newValue, forKey: "engFontName") }; postChange() }
    }
    var engPanelAlpha: Double {
        get { access(keyPath: \.engPanelAlpha); return ud.object(forKey: "engPanelAlpha") as? Double ?? 0 }
        set { withMutation(keyPath: \.engPanelAlpha) { ud.set(newValue, forKey: "engPanelAlpha") }; postChange() }
    }

    /// 中英切換鍵："shift"（預設，Shift 快按）/ "capslock" / "both" / "none"（只從選單切）
    var englishToggleKey: String {
        get { access(keyPath: \.englishToggleKey); return ud.string(forKey: "englishToggleKey") ?? "shift" }
        set { withMutation(keyPath: \.englishToggleKey) { ud.set(newValue, forKey: "englishToggleKey") }; postChange() }
    }

    /// 英文聯想（預設開）：英文模式下字母組成標記字串、候選窗顯示單字補全。
    var englishSuggest: Bool {
        get { access(keyPath: \.englishSuggest); return ud.object(forKey: "englishSuggest") as? Bool ?? true }
        set { withMutation(keyPath: \.englishSuggest) { ud.set(newValue, forKey: "englishSuggest") }; postChange() }
    }
    /// 英文候選窗定位:cursor 跟隨游標(預設)/fixed 固定/inherit 同中文設定
    var englishPanelMode: String {
        get { access(keyPath: \.englishPanelMode); return ud.string(forKey: "englishPanelMode") ?? "cursor" }
        set { withMutation(keyPath: \.englishPanelMode) { ud.set(newValue, forKey: "englishPanelMode") }; postChange() }
    }
    /// 英文 next-word 預測(bigram,空格落詞後出接續候選)
    var englishNextWord: Bool {
        get { access(keyPath: \.englishNextWord); return ud.object(forKey: "englishNextWord") as? Bool ?? true }
        set { withMutation(keyPath: \.englishNextWord) { ud.set(newValue, forKey: "englishNextWord") }; postChange() }
    }
}
