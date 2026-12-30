import Foundation

// 英文候選樣式與英文模式（english*／eng*）偏好。
extension YabomishPrefs {
    // MARK: - English candidate style(中英分色)

    /// 鎖定(預設開):英文候選樣式全跟中文。解鎖後 eng* 鍵生效,空值逐項沿用。
    static var englishStyleLinked: Bool {
        get { snapshotValue(\.englishStyleLinked) }
        set {
            defaults.set(newValue, forKey: "englishStyleLinked")
            refreshSnapshot()
        }
    }

    /// 英文候選字色 hex,空串=沿用中文設定。
    static var engTextColor: String {
        get { snapshotValue(\.engTextColor) }
        set {
            defaults.set(newValue, forKey: "engTextColor")
            refreshSnapshot()
        }
    }

    /// 英文候選字體名(如 "Menlo"/"Avenir Next"),空串=沿用中文設定(系統字)。
    static var engFontName: String {
        get { snapshotValue(\.engFontName) }
        set {
            defaults.set(newValue, forKey: "engFontName")
            refreshSnapshot()
        }
    }

    /// 英文固定窗背景透明度覆寫:0=沿用 fixedAlpha;否則 0.3-1.0。
    static var engPanelAlpha: CGFloat {
        get { snapshotValue(\.engPanelAlpha) }
        set {
            defaults.set(Double(newValue), forKey: "engPanelAlpha")
            refreshSnapshot()
        }
    }

    /// 英文候選窗定位模式:cursor(預設,跟隨游標)/fixed(固定,同中文固定窗含迴避)/inherit(同中文設定)
    static var englishPanelMode: String {
        get { snapshotValue(\.englishPanelMode) }
        set {
            defaults.set(newValue, forKey: "englishPanelMode")
            refreshSnapshot()
        }
    }

    /// 英文模式下的字典補全聯想（移植自 iOS 版；預設開）
    static var englishNextWord: Bool {
        get { snapshotValue(\.englishNextWord) }
        set {
            defaults.set(newValue, forKey: "englishNextWord")
            refreshSnapshot()
        }
    }

    static var englishSuggest: Bool {
        get { snapshotValue(\.englishSuggest) }
        set {
            defaults.set(newValue, forKey: "englishSuggest")
            refreshSnapshot()
        }
    }

    /// 中英切換鍵："shift"（預設，Shift 快按）/ "capslock" / "both" / "none"。
    /// capslock/both 時 Caps Lock 變專用切換鍵——.capsLock flag 不再有
    /// 「大寫」語意（由 controller 遮罩），LED/系統 caps 狀態不影響打字行為。
    /// none 時兩鍵都不切（只能從輸入法選單選英文），.capsLock 恢復大寫語意。
    /// 注意：macOS 系統設定「使用 Caps Lock 切換輸入來源」若開啟會先攔截事件。
    static var englishToggleKey: String {
        get { snapshotValue(\.englishToggleKey) }
        set {
            defaults.set(newValue, forKey: "englishToggleKey")
            refreshSnapshot()
        }
    }
}
