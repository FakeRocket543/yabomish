import Foundation

// 模式指示器、輸入模式策略與一般開關。
extension PrefsStore {
    // MARK: - Toggles

    var showActivateToast: Bool {
        get { access(keyPath: \.showActivateToast); return ud.object(forKey: "showActivateToast") as? Bool ?? true }
        set { withMutation(keyPath: \.showActivateToast) { ud.set(newValue, forKey: "showActivateToast") }; postChange() }
    }
    /// 可選的常駐中英模式指示器："off"（預設）／"menubar"（選單列獨立圖示）／"floating"（右下狀態窗）
    var modeIndicatorStyle: String {
        get {
            access(keyPath: \.modeIndicatorStyle)
            let raw = ud.string(forKey: "modeIndicatorStyle") ?? "off"
            return ModeIndicatorPolicy.allStyles.contains(raw) ? raw : "off"
        }
        set {
            withMutation(keyPath: \.modeIndicatorStyle) {
                ud.set(ModeIndicatorPolicy.normalizedStyle(newValue), forKey: "modeIndicatorStyle")
            }
            postChange()
        }
    }
    /// 選單列指示器開關；與右下狀態窗可同時開啟（modeIndicatorStyle=both）。
    func setModeIndicatorMenubar(_ enabled: Bool) {
        let floating = ModeIndicatorPolicy.showsFloating(style: modeIndicatorStyle)
        modeIndicatorStyle = ModeIndicatorPolicy.combinedStyle(menubar: enabled, floating: floating)
    }
    /// 右下狀態窗開關；與選單列指示器可同時開啟（modeIndicatorStyle=both）。
    func setModeIndicatorFloating(_ enabled: Bool) {
        let menubar = ModeIndicatorPolicy.showsMenubar(style: modeIndicatorStyle)
        modeIndicatorStyle = ModeIndicatorPolicy.combinedStyle(menubar: menubar, floating: enabled)
    }
    /// 右下狀態窗圖示大小（10...24 pt）；只影響常駐右下狀態窗的炸蝦標。
    var modeIndicatorFontSize: Double {
        get {
            access(keyPath: \.modeIndicatorFontSize)
            return min(24, max(10, ud.object(forKey: "modeIndicatorFontSize") as? Double ?? 13.0))
        }
        set {
            withMutation(keyPath: \.modeIndicatorFontSize) {
                ud.set(min(24, max(10, newValue)), forKey: "modeIndicatorFontSize")
            }
            postChange()
        }
    }
    /// 右下狀態窗背景透明度（0.3...1.0）；只套底色，文字保持不透明。
    var modeIndicatorBgOpacity: Double {
        get {
            access(keyPath: \.modeIndicatorBgOpacity)
            return min(1.0, max(0.3, ud.object(forKey: "modeIndicatorBgOpacity") as? Double ?? 0.85))
        }
        set {
            withMutation(keyPath: \.modeIndicatorBgOpacity) {
                ud.set(min(1.0, max(0.3, newValue)), forKey: "modeIndicatorBgOpacity")
            }
            postChange()
        }
    }
    /// 清除右下狀態窗拖曳位置，回到預設右下角。
    func resetModeIndicatorPosition() {
        ud.removeObject(forKey: "modeIndicatorX")
        ud.removeObject(forKey: "modeIndicatorY")
        postChange()
    }
    var debugMode: Bool {
        get { access(keyPath: \.debugMode); return ud.object(forKey: "debugMode") as? Bool ?? false }
        set { withMutation(keyPath: \.debugMode) { ud.set(newValue, forKey: "debugMode") }; postChange() }
    }
    var highContrast: Bool {
        get { access(keyPath: \.highContrast); return ud.object(forKey: "highContrast") as? Bool ?? false }
        set { withMutation(keyPath: \.highContrast) { ud.set(newValue, forKey: "highContrast") }; postChange() }
    }
    var autoCommit: Bool {
        get { access(keyPath: \.autoCommit); return ud.object(forKey: "autoCommit") as? Bool ?? false }
        set { withMutation(keyPath: \.autoCommit) { ud.set(newValue, forKey: "autoCommit") }; postChange() }
    }
    var showCodeHint: Bool {
        get { access(keyPath: \.showCodeHint); return ud.object(forKey: "showCodeHint") as? Bool ?? false }
        set { withMutation(keyPath: \.showCodeHint) { ud.set(newValue, forKey: "showCodeHint") }; postChange() }
    }
    /// 中文組字字碼顯示大小寫："lower"（預設 abc）／"upper"（ABC）；只改顯示
    var composingCodeCase: String {
        get {
            access(keyPath: \.composingCodeCase)
            return (ud.string(forKey: "composingCodeCase") ?? "lower") == "upper" ? "upper" : "lower"
        }
        set {
            withMutation(keyPath: \.composingCodeCase) {
                ud.set(newValue == "upper" ? "upper" : "lower", forKey: "composingCodeCase")
            }
            postChange()
        }
    }
    /// 輸入模式策略："remember"（預設）/ "global" / "resetChinese" / "resetEnglish"
    var inputModePolicy: String {
        get { access(keyPath: \.inputModePolicy); return ud.string(forKey: "inputModePolicy") ?? "remember" }
        set { withMutation(keyPath: \.inputModePolicy) { ud.set(newValue, forKey: "inputModePolicy") }; postChange() }
    }

    /// 密碼／安全欄位放行（預設關）：開啟後 macOS 安全輸入期間 IM 照常組字；
    /// 安全期間 debug 記錄與字頻學習一律靜音（IM 端強制，與本開關無關）。
    var allowSecureInput: Bool {
        get { access(keyPath: \.allowSecureInput); return ud.object(forKey: "allowSecureInput") as? Bool ?? false }
        set { withMutation(keyPath: \.allowSecureInput) { ud.set(newValue, forKey: "allowSecureInput") }; postChange() }
    }
    var homophoneMultiReading: Bool {
        get { access(keyPath: \.homophoneMultiReading); return ud.object(forKey: "homophoneMultiReading") as? Bool ?? false }
        set { withMutation(keyPath: \.homophoneMultiReading) { ud.set(newValue, forKey: "homophoneMultiReading") }; postChange() }
    }
    var homophoneAutoExit: Bool {
        get { access(keyPath: \.homophoneAutoExit); return ud.object(forKey: "homophoneAutoExit") as? Bool ?? false }
        set { withMutation(keyPath: \.homophoneAutoExit) { ud.set(newValue, forKey: "homophoneAutoExit") }; postChange() }
    }
    var fuzzyMatch: Bool {
        get { access(keyPath: \.fuzzyMatch); return ud.object(forKey: "fuzzyMatch") as? Bool ?? true }
        set { withMutation(keyPath: \.fuzzyMatch) { ud.set(newValue, forKey: "fuzzyMatch") }; postChange() }
    }
    var punctuationPairing: Bool {
        get { access(keyPath: \.punctuationPairing); return ud.object(forKey: "punctuationPairing") as? Bool ?? false }
        set { withMutation(keyPath: \.punctuationPairing) { ud.set(newValue, forKey: "punctuationPairing") }; postChange() }
    }
    var syncFolder: String? {
        get { access(keyPath: \.syncFolder); return ud.string(forKey: "syncFolder") }
        set { withMutation(keyPath: \.syncFolder) { ud.set(newValue, forKey: "syncFolder") }; postChange() }
    }

    // MARK: - Onboarding

    var hasSeenWelcome: Bool {
        get { access(keyPath: \.hasSeenWelcome); return ud.object(forKey: "hasSeenWelcome") as? Bool ?? false }
        set { withMutation(keyPath: \.hasSeenWelcome) { ud.set(newValue, forKey: "hasSeenWelcome") } }
    }
}
