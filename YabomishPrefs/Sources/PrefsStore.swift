import Foundation

/// Thin @Observable wrapper over the same UserDefaults keys used by YabomishPrefs (in the IM bundle).
/// All reads/writes go directly through UserDefaults — no stored copies, no duplicated defaults.
/// 啟動參數 `-prefsSuite <suite>` 可改指其他 suite（dev 變體用，例如
/// `YabomishPrefs -prefsSuite com.yabomishim.inputmethod.YabomishIMDev`）；
/// NSArgumentDomain 自動把 `-prefsSuite value` 收進 standard defaults。
@Observable final class PrefsStore {
    @ObservationIgnored private let ud = UserDefaults(suiteName:
        UserDefaults.standard.string(forKey: "prefsSuite")
        ?? "com.yabomishim.inputmethod.YabomishIM") ?? .standard

    /// IM 端 AppConstants.sharedDir 對應的資料目錄名（dev suite → YabomishDev、nano → YabomishNano）。
    var dataDirName: String {
        let s = UserDefaults.standard.string(forKey: "prefsSuite") ?? ""
        if s.contains("Dev") { return "YabomishDev" }
        if s.contains("Nano") { return "YabomishNano" }
        return "Yabomish"
    }

    // MARK: - Suggestion

    #if !MINIMAL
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
    /// 候選顯示時 Shift+數字鍵輸出："symbol"（預設）／"digit"
    var shiftDigitOutput: String {
        get { access(keyPath: \.shiftDigitOutput); return ud.string(forKey: "shiftDigitOutput") ?? "symbol" }
        set { withMutation(keyPath: \.shiftDigitOutput) { ud.set(newValue, forKey: "shiftDigitOutput") }; postChange() }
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
    #endif

    // MARK: - Translation

    /// `,,TR` system translation target language (used by both stable and nano).
    var translationTargetLanguage: String {
        get {
            access(keyPath: \.translationTargetLanguage)
            return TranslationSupport.normalizedTarget(ud.string(forKey: "translationTargetLanguage") ?? "zh-Hant")
        }
        set {
            withMutation(keyPath: \.translationTargetLanguage) {
                ud.set(TranslationSupport.normalizedTarget(newValue), forKey: "translationTargetLanguage")
            }
            postChange()
        }
    }

    /// 自定義 `,,TR<alias>` 翻譯指令（JSON 物件字串：alias → 目標語言代碼）
    var translationCustomCommands: String {
        get {
            access(keyPath: \.translationCustomCommands)
            return ud.string(forKey: "translationCustomCommands") ?? ""
        }
        set {
            withMutation(keyPath: \.translationCustomCommands) {
                if newValue.isEmpty {
                    ud.removeObject(forKey: "translationCustomCommands")
                } else {
                    ud.set(newValue, forKey: "translationCustomCommands")
                }
            }
            postChange()
        }
    }

    // MARK: - Font sizes

    var fontSize: Double {
        get { access(keyPath: \.fontSize); return ud.object(forKey: "fontSize") as? Double ?? 16.0 }
        set { withMutation(keyPath: \.fontSize) { ud.set(newValue, forKey: "fontSize") }; postChange() }
    }
    var fixedFontSize: Double {
        get { access(keyPath: \.fixedFontSize); return ud.object(forKey: "fixedFontSize") as? Double ?? 18.0 }
        set { withMutation(keyPath: \.fixedFontSize) { ud.set(newValue, forKey: "fixedFontSize") }; postChange() }
    }
    var toastFontSize: Double {
        get { access(keyPath: \.toastFontSize); return ud.object(forKey: "toastFontSize") as? Double ?? 36.0 }
        set { withMutation(keyPath: \.toastFontSize) { ud.set(newValue, forKey: "toastFontSize") }; postChange() }
    }
    var toastOpacity: Double {
        get { access(keyPath: \.toastOpacity); return ud.object(forKey: "toastOpacity") as? Double ?? 1.0 }
        set { withMutation(keyPath: \.toastOpacity) { ud.set(newValue, forKey: "toastOpacity") }; postChange() }
    }
    var toastFontStyle: String {
        get { access(keyPath: \.toastFontStyle); return ud.string(forKey: "toastFontStyle") ?? "system" }
        set { withMutation(keyPath: \.toastFontStyle) { ud.set(newValue, forKey: "toastFontStyle") }; postChange() }
    }

    var visualEffects: String {
        get { access(keyPath: \.visualEffects); return ud.string(forKey: "visualEffects") ?? "full" }
        set { withMutation(keyPath: \.visualEffects) { ud.set(newValue, forKey: "visualEffects") }; postChange() }
    }
    var toastTextColor: String {
        get { access(keyPath: \.toastTextColor); return ud.string(forKey: "toastTextColor") ?? "#FFFFFF" }
        set { withMutation(keyPath: \.toastTextColor) { ud.set(newValue, forKey: "toastTextColor") }; postChange() }
    }
    /// 使用者是否明確設過字色（nil = 未設，候選窗預覽回落 .labelColor 深淺自適應）
    var hasToastTextColor: Bool { ud.object(forKey: "toastTextColor") != nil }
    var toastStroke: Bool {
        get { access(keyPath: \.toastStroke); return ud.object(forKey: "toastStroke") as? Bool ?? false }
        set { withMutation(keyPath: \.toastStroke) { ud.set(newValue, forKey: "toastStroke") }; postChange() }
    }
    var toastStrokeColor: String {
        get { access(keyPath: \.toastStrokeColor); return ud.string(forKey: "toastStrokeColor") ?? "#000000" }
        set { withMutation(keyPath: \.toastStrokeColor) { ud.set(newValue, forKey: "toastStrokeColor") }; postChange() }
    }
    /// 描邊粗細（px，0.5–4.0）
    var toastStrokeWidth: Double {
        get { access(keyPath: \.toastStrokeWidth); return ud.object(forKey: "toastStrokeWidth") as? Double ?? 1.0 }
        set { withMutation(keyPath: \.toastStrokeWidth) { ud.set(newValue, forKey: "toastStrokeWidth") }; postChange() }
    }

    // MARK: - Panel

    /// 介面外觀: "auto"（跟隨系統）/ "light" / "dark"
    var appearanceMode: String {
        get { access(keyPath: \.appearanceMode); return ud.string(forKey: "appearanceMode") ?? "auto" }
        set { withMutation(keyPath: \.appearanceMode) { ud.set(newValue, forKey: "appearanceMode") }; postChange() }
    }
    var fixedAlpha: Double {
        get { access(keyPath: \.fixedAlpha); return ud.object(forKey: "fixedAlpha") as? Double ?? 0.85 }
        set { withMutation(keyPath: \.fixedAlpha) { ud.set(newValue, forKey: "fixedAlpha") }; postChange() }
    }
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
    var panelPosition: String {
        get { access(keyPath: \.panelPosition); return ud.string(forKey: "panelPosition") ?? "cursor" }
        set { withMutation(keyPath: \.panelPosition) { ud.set(newValue, forKey: "panelPosition") }; postChange() }
    }
    var cursorHorizontal: Bool {
        get { access(keyPath: \.cursorHorizontal); return ud.object(forKey: "cursorHorizontal") as? Bool ?? false }
        set { withMutation(keyPath: \.cursorHorizontal) { ud.set(newValue, forKey: "cursorHorizontal") }; postChange() }
    }
    var fixedAlignment: String {
        get { access(keyPath: \.fixedAlignment); return ud.string(forKey: "fixedAlignment") ?? "center" }
        set { withMutation(keyPath: \.fixedAlignment) { ud.set(newValue, forKey: "fixedAlignment") }; postChange() }
    }
    var fixedYOffset: Double {
        get { access(keyPath: \.fixedYOffset); return ud.object(forKey: "fixedYOffset") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.fixedYOffset) { ud.set(newValue, forKey: "fixedYOffset") }; postChange() }
    }
    /// 固定窗底部碰撞迴避:off/raise/followCursor,預設 raise
    var fixedAvoidance: String {
        get { access(keyPath: \.fixedAvoidance); return ud.string(forKey: "fixedAvoidance") ?? "raise" }
        set { withMutation(keyPath: \.fixedAvoidance) { ud.set(newValue, forKey: "fixedAvoidance") }; postChange() }
    }
    var fixedAvoidanceGap: Double {
        get { access(keyPath: \.fixedAvoidanceGap); return ud.object(forKey: "fixedAvoidanceGap") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.fixedAvoidanceGap) { ud.set(newValue, forKey: "fixedAvoidanceGap") }; postChange() }
    }
    var spaceThumbHint: Bool {
        get { access(keyPath: \.spaceThumbHint); return ud.object(forKey: "spaceThumbHint") as? Bool ?? false }
        set { withMutation(keyPath: \.spaceThumbHint) { ud.set(newValue, forKey: "spaceThumbHint") }; postChange() }
    }
    var spaceThumbHintOpacity: Double {
        get { access(keyPath: \.spaceThumbHintOpacity); return ud.object(forKey: "spaceThumbHintOpacity") as? Double ?? 0.35 }
        set { withMutation(keyPath: \.spaceThumbHintOpacity) { ud.set(newValue, forKey: "spaceThumbHintOpacity") }; postChange() }
    }
    var spaceThumbHintSize: Double {
        get { access(keyPath: \.spaceThumbHintSize); return ud.object(forKey: "spaceThumbHintSize") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.spaceThumbHintSize) { ud.set(newValue, forKey: "spaceThumbHintSize") }; postChange() }
    }
    /// 拇指提示顯示時機：「cursor」僅隨游標模式（預設）；「always」固定模式也顯示
    var spaceThumbHintMode: String {
        get { access(keyPath: \.spaceThumbHintMode); return ud.string(forKey: "spaceThumbHintMode") ?? "cursor" }
        set { withMutation(keyPath: \.spaceThumbHintMode) { ud.set(newValue, forKey: "spaceThumbHintMode") }; postChange() }
    }
    /// 左手拇指提示色（左下點），"#RRGGBB"，預設 systemOrange
    var spaceThumbHintLeftColor: String {
        get { access(keyPath: \.spaceThumbHintLeftColor); return ud.string(forKey: "spaceThumbHintLeftColor") ?? "#FF9500" }
        set { withMutation(keyPath: \.spaceThumbHintLeftColor) { ud.set(newValue, forKey: "spaceThumbHintLeftColor") }; postChange() }
    }
    /// 右手拇指提示色（右下點），"#RRGGBB"，預設 systemTeal
    var spaceThumbHintRightColor: String {
        get { access(keyPath: \.spaceThumbHintRightColor); return ud.string(forKey: "spaceThumbHintRightColor") ?? "#32ADE6" }
        set { withMutation(keyPath: \.spaceThumbHintRightColor) { ud.set(newValue, forKey: "spaceThumbHintRightColor") }; postChange() }
    }
    // MARK: - AI(整段編譯期排除:nano 離線契約,MINIMAL binary 不留 ai* 鍵路徑與 Keychain 讀寫)
    #if !MINIMAL
    var aiCommand: String {
        get { access(keyPath: \.aiCommand); return ud.string(forKey: "aiCommand") ?? "/usr/bin/fm respond {prompt}" }
        set { withMutation(keyPath: \.aiCommand) { ud.set(newValue, forKey: "aiCommand") }; postChange() }
    }
    var aiMode: String {
        get { access(keyPath: \.aiMode); return ud.string(forKey: "aiMode") ?? "cli" }
        set { withMutation(keyPath: \.aiMode) { ud.set(newValue, forKey: "aiMode") }; postChange() }
    }
    var aiBaseURL: String {
        get { access(keyPath: \.aiBaseURL); return ud.string(forKey: "aiBaseURL") ?? "http://127.0.0.1:11434/v1" }
        set { withMutation(keyPath: \.aiBaseURL) { ud.set(newValue, forKey: "aiBaseURL") }; postChange() }
    }
    var aiModel: String {
        get { access(keyPath: \.aiModel); return ud.string(forKey: "aiModel") ?? "" }
        set { withMutation(keyPath: \.aiModel) { ud.set(newValue, forKey: "aiModel") }; postChange() }
    }
    var aiAPIMode: String {
        get { access(keyPath: \.aiAPIMode); return ud.string(forKey: "aiAPIMode") ?? "chat_completions" }
        set { withMutation(keyPath: \.aiAPIMode) { ud.set(newValue, forKey: "aiAPIMode") }; postChange() }
    }
    /// 進階 body 參數（JSON 字串）：{"reasoning_effort":"low"} 之類，
    /// preset 的 extra 會覆寫同名鍵；model/messages 保留鍵不給寫。
    var aiExtra: String {
        get { access(keyPath: \.aiExtra); return ud.string(forKey: "aiExtra") ?? "" }
        set { withMutation(keyPath: \.aiExtra) { ud.set(newValue, forKey: "aiExtra") }; postChange() }
    }
    /// 全域 API key：存 macOS Keychain（service `com.yabomish.aikey.<suite>`、account "default"）。
    /// 本 app 是 owner；IM 首次讀取時系統彈「總是允許」對話——
    /// 系統對話本身是給使用者的信任證明。
    /// 舊版存在 plist 的 aiAPIKey：讀取時自動遷移進 Keychain 並清掉明文。
    var aiAPIKey: String {
        get {
            access(keyPath: \.aiAPIKey)
            if let k = AIKeychain.read(account: "default"), !k.isEmpty { return k }
            // 一次性遷移：plist 殘值搬進 Keychain 後移除明文
            if let legacy = ud.string(forKey: "aiAPIKey"), !legacy.isEmpty {
                if AIKeychain.write(legacy, account: "default") {
                    ud.removeObject(forKey: "aiAPIKey")
                    return legacy
                }
                return legacy   // Keychain 寫入失敗仍先用舊值，下輪再試
            }
            return ""
        }
        set {
            if AIKeychain.write(newValue, account: "default") {
                ud.removeObject(forKey: "aiAPIKey")   // 不留明文
            } else {
                ud.set(newValue, forKey: "aiAPIKey")  // Keychain 不可用時退回 plist
            }
            withMutation(keyPath: \.aiAPIKey) {}; postChange()
        }
    }
    /// AI 設定精靈是否完成過（prefs-app 本地狀態，IM 不讀）
    var aiSetupDone: Bool {
        get { access(keyPath: \.aiSetupDone); return ud.object(forKey: "aiSetupDone") as? Bool ?? false }
        set { withMutation(keyPath: \.aiSetupDone) { ud.set(newValue, forKey: "aiSetupDone") } }
    }
    #endif

    /// 語料等級:lite(基本款~15MB)/full(全量~100MB)/none(不下載)
    /// 值域無夾限字串——IM 端 DataDownloader 只認三值,異常值落入 lite 分支(manifest url 後備)
    var corpusVariant: String {
        get { access(keyPath: \.corpusVariant); return ud.string(forKey: "corpusVariant") ?? "lite" }
        set { withMutation(keyPath: \.corpusVariant) { ud.set(newValue, forKey: "corpusVariant") }; postChange() }
    }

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
    /// 中英切換鍵："shift"（預設，Shift 快按）/ "capslock" / "both" / "none"（只從選單切）
    var englishToggleKey: String {
        get { access(keyPath: \.englishToggleKey); return ud.string(forKey: "englishToggleKey") ?? "shift" }
        set { withMutation(keyPath: \.englishToggleKey) { ud.set(newValue, forKey: "englishToggleKey") }; postChange() }
    }
    /// 輸入模式策略："remember"（預設）/ "global" / "resetChinese" / "resetEnglish"
    var inputModePolicy: String {
        get { access(keyPath: \.inputModePolicy); return ud.string(forKey: "inputModePolicy") ?? "remember" }
        set { withMutation(keyPath: \.inputModePolicy) { ud.set(newValue, forKey: "inputModePolicy") }; postChange() }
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

    // MARK: - Context Switcher

    #if !MINIMAL
    var currentContext: String? {
        get { access(keyPath: \.currentContext); return ud.string(forKey: "currentContext") }
        set { withMutation(keyPath: \.currentContext) { ud.set(newValue, forKey: "currentContext") }; postChange() }
    }

    // MARK: - Domain enable/disable (dynamic keys, tracked)

    var domainStates: [String: Bool] = [:] {
        didSet { /* @Observable tracks this automatically */ }
    }

    func domainEnabled(_ key: String) -> Bool {
        access(keyPath: \.domainStates)
        return domainStates[key] ?? (ud.object(forKey: key) as? Bool ?? false)
    }

    func setDomainEnabled(_ key: String, _ val: Bool) {
        withMutation(keyPath: \.domainStates) {
            domainStates[key] = val
            ud.set(val, forKey: key)
        }
        postChange()
    }
    #endif

    // MARK: - IM 端變更同步（#39）

    /// IM 端（,,SG／,,X）改設定時，開著的 prefs 視窗得重讀 defaults：
    /// 收到 prefsChanged 就清掉 domainStates 快取並 bump generation；
    /// onChange 讀取 generation 的 view（SuggestionTab／ContextBar）隨之重繪、重讀。
    var generation: Int = 0

    @ObservationIgnored private var prefsObserver: (any NSObjectProtocol)?

    init() {
        prefsObserver = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            #if !MINIMAL
            domainStates.removeAll()
            #endif
            generation += 1
        }
    }

    deinit {
        if let prefsObserver {
            DistributedNotificationCenter.default().removeObserver(prefsObserver)
        }
    }

    #if !MINIMAL
    /// 語境套用前寫入 transient key：IM 端 refreshSnapshot 排空後套用到 engine
    /// （只寫不 post，由後續屬性 setter 的 postChange 一併通知）
    func setPendingInputMode(_ mode: String) {
        ud.set(mode, forKey: "pendingInputMode")
    }
    #endif

    // MARK: - Onboarding

    var hasSeenWelcome: Bool {
        get { access(keyPath: \.hasSeenWelcome); return ud.object(forKey: "hasSeenWelcome") as? Bool ?? false }
        set { withMutation(keyPath: \.hasSeenWelcome) { ud.set(newValue, forKey: "hasSeenWelcome") } }
    }

    func postChange() {
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.prefsChanged"), object: nil)
    }
}
