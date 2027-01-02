import Foundation
import Cocoa

/// User preferences stored in UserDefaults
struct YabomishPrefs {
    /// Shared defaults using the same suite as YabomishPrefs, so that the
    /// input method and the preferences app read/write the same keys.
    /// Suite 名跟隨本 bundle 的 CFBundleIdentifier：stable=…YabomishIM，
    /// dev 變體（…YabomishIMDev）自動取得獨立 suite，實驗偏好不會漏進 stable。
    /// 對應的 prefs app（YabomishPrefs.app／YabomishDevPrefs.app）以
    /// `-prefsSuite` 參數指到同一個 suite；openPrefs 依 bundle ID 選對的 app。
    private static let _standard = UserDefaults.standard
    static let defaults = UserDefaults(suiteName:
        Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM") ?? _standard

    // MARK: - 偏好快照（按鍵熱路徑效能）

    /// 所有純量偏好的內部快照；欄位預設值與各屬性的 fallback 完全一致。
    /// 讀取走快照（uncontended NSLock 約數十 ns），setter 寫入 defaults 後
    /// 立即重讀替換快照；跨行程（YabomishPrefs app）的變更則由
    /// "com.yabomish.prefsChanged" 廣播觸發重讀。
    /// internal（非 private）僅供 Prefs+*.swift 的領域擴充透過 snapshotValue 讀取。
    struct Snapshot {
        var autoCommit = false
        var panelPosition = "cursor"
        var cursorHorizontal = false
        var fixedAlignment = "center"
        var fixedAlpha: CGFloat = 0.85
        var fixedYOffset: CGFloat = 8.0
        var fixedAvoidance = "raise"  // off/raise/followCursor--固定窗碰撞迴避(預設抬升)
        var fixedAvoidanceGap: CGFloat = 8.0
        // 英文候選樣式(中英分色):linked=true 時全跟中文;解鎖後三鍵各自獨立,
        // 空值=沿用中文設定(漸進覆寫,不是全有或全無)。
        var englishStyleLinked = true
        var engTextColor = ""     // hex,空=沿用
        var engFontName = ""      // 字體名,空=沿用(系統字)
        var engPanelAlpha: CGFloat = 0  // 0=沿用 fixedAlpha;0.3-1.0 覆寫(僅固定窗,與 fixedAlpha 同作用域)
        var spaceThumbHint = false
        var spaceThumbHintOpacity: CGFloat = 0.35
        var spaceThumbHintSize: CGFloat = 8.0
        var spaceThumbHintMode = "cursor"         // cursor = 僅隨游標模式顯示；always = 固定模式也顯示
        var spaceThumbHintLeftColor = "#FF9500"   // 左手拇指（左下點），預設 systemOrange
        var spaceThumbHintRightColor = "#32ADE6"  // 右手拇指（右下點），預設 systemTeal
        var aiCommand = "/usr/bin/fm respond {prompt}"
        var aiMode = "cli"                    // cli = spawn aiCommand；http = POST aiBaseURL
        var aiBaseURL = "http://127.0.0.1:11434/v1"
        var aiModel = ""
        var aiAPIMode = "chat_completions"    // chat_completions（OpenAI 相容）；anthropic/responses 未實作
        var aiExtra = ""                      // 進階 body 參數 JSON（{"reasoning_effort":"low"} 等，preset.extra 覆寫）
        var aiAPIKey = ""                     // 存 suite plist（本機帳號檔案），GUI 遮蔽顯示
        var fontSize: CGFloat = 16.0
        var fixedFontSize: CGFloat = 18.0
        var showCodeHint = false
        var proofreadEnabled = false  // deterministic 輸入校訂提示（#89；預設關）
        var composingCodeCase = "lower"   // lower=abc（預設）／upper=ABC（僅顯示）
        var toastFontSize: CGFloat = 36.0
        var toastOpacity: CGFloat = 1.0
        var toastFontStyle = "system"     // system / rounded / serif / heiti
        var visualEffects = "full"      // full（Liquid Glass 完整效果）/ none（純色無效果）
        var toastTextColor = "#FFFFFF"
        var toastStroke = false
        var toastStrokeColor = "#000000"
        var toastStrokeWidth = 1.0
        var showActivateToast = true
        var typewriterSoundEnabled = false   // 打字機按鍵音（預設關）
        var typewriterSoundVolume = 0.7       // 0...1
        var errorSoundEnabled = false        // 需要提醒的失敗提示音（預設關）
        var errorSoundVolume = 0.7            // 0...1
        var modeIndicatorStyle = "off"   // off/menubar/floating/both（#50/#51 常駐模式指示器；兩個位置可複選）
        var modeIndicatorFontSize: CGFloat = 13.0
        var modeIndicatorBgOpacity: CGFloat = 0.85
        var appearanceMode = "auto"
        var translationTargetLanguage = "zh-Hant"
        var translationCustomCommands = ""
        var homophoneMultiReading = false
        var homophoneAutoExit = false
        var suggestEnabled = true
        var arrowNavigateSuggest = true  // 純聯想態方向鍵瀏覽候選（預設開＝維持現狀；關＝穿透給 app）
        var afmSuggest = false  // Apple Foundation Models 停頓補全（預設關，macOS 26+）
        var afmInEnglishMode = false  // AFM 英數模式 opt-in(POC;預設關——英數多 exact-string,噪音率不同)
        var afmCandidateCount: Int = 2  // AFM 候選數（1...3）
        var afmPauseSeconds: Double = 1.2  // AFM 停頓觸發秒數（0.5–10 秒，滑桿＋預設值）
        var suggestDisplayTimeout: Double = 6.0  // 一般聯想候選窗停留秒數（0=不清除；0–10 秒）
        var afmDisplayTimeout: Double = 6.0  // AFM 建議顯示秒數（0=不清除；0–10 秒）
        var afmNextSentence = false  // AFM 下一句建議模式（與續寫互斥，同開時下一句優先）
        var outputSimplified = false  // 繁體送出前轉簡體（預設關；variant-matrix output-conversion）
        var fuzzyMatch = true
        var suggestStrategy = "general"
        var wordCorpus = "wiki"
        var wordQuickEnabled = false
        var wordQuickPattern = "HHHH"
        var wordQuickPattern3 = "HHH"
        var wordQuickUseMoedict = true
        var wordQuickUseWiki = true
        var wordQuickUseNews = true
        var wordQuickWikiThreshold = 100
        var wordQuickAdvEnabled = false
        var wordQuickGeneralDictEnabled = false
        var regionVariant = "tw"
        var charSuggest = true
        var emojiSuggest = true
        var emojiFirst = true
        var suggestPreselect = false
        var corpusVariant = "lite"  // lite/full/none——none=不下載(精靈/聯想頁可選,已裝語料照用)
        var shiftDigitOutput = "symbol"
        var englishToggleKey = "shift"
        // 輸入模式策略(啟用時):remember=記住各 app(持久化 per bundle-id)/
        // resetChinese=一律重置中文/resetEnglish=一律重置英文(shift 派英文優勢)。
        var inputModePolicy = "remember"
        var allowSecureInput = false
        var englishSuggest = true
        var englishNextWord = true
        var englishPanelMode = "cursor" // cursor/fixed/inherit--英文候選窗獨立定位
        #if os(iOS)
        var punctuationPairing = true
        #else
        var punctuationPairing = false
        #endif
        var debugMode = false
        var highContrast = false
        var syncFolder: String?
        var mcpEnabled = false
        var mcpPort: Int = 8080
        var mcpVaultPath = ""
        #if !MINIMAL
        var currentContext: String?
        #endif
    }

    /// 保護 _snapshot 讀取與替換的鎖。
    private static let snapshotLock = NSLock()

    /// 偏好快照。static var 的初始值為 lazy + 執行緒安全，
    /// 首次存取時才呼叫 loadSnapshot() 讀取一次 defaults。
    private static var _snapshot: Snapshot = loadSnapshot()

    /// 從 UserDefaults 一次性讀取所有偏好建立快照（fallback 與原本各 getter 相同）。
    private static func loadSnapshot() -> Snapshot {
        #if os(macOS)
        // 首次存取快照時順帶註冊跨行程通知；static let 保證只註冊一次。
        _ = prefsChangedObserver
        #endif
        var s = Snapshot()
        s.autoCommit = defaults.object(forKey: "autoCommit") as? Bool ?? false
        s.panelPosition = defaults.string(forKey: "panelPosition") ?? "cursor"
        s.cursorHorizontal = defaults.object(forKey: "cursorHorizontal") as? Bool ?? false
        s.fixedAlignment = defaults.string(forKey: "fixedAlignment") ?? "center"
        s.fixedAlpha = CGFloat(defaults.object(forKey: "fixedAlpha") as? Double ?? 0.85)
        s.englishStyleLinked = defaults.object(forKey: "englishStyleLinked") as? Bool ?? true
        s.engTextColor = defaults.string(forKey: "engTextColor") ?? ""
        s.engFontName = defaults.string(forKey: "engFontName") ?? ""
        s.engPanelAlpha = CGFloat(defaults.object(forKey: "engPanelAlpha") as? Double ?? 0)
        s.fixedYOffset = CGFloat(defaults.object(forKey: "fixedYOffset") as? Double ?? 8.0)
        s.fixedAvoidance = defaults.string(forKey: "fixedAvoidance") ?? "raise"
        s.fixedAvoidanceGap = CGFloat(defaults.object(forKey: "fixedAvoidanceGap") as? Double ?? 8.0)
        s.spaceThumbHint = defaults.object(forKey: "spaceThumbHint") as? Bool ?? false
        s.spaceThumbHintOpacity = CGFloat(defaults.object(forKey: "spaceThumbHintOpacity") as? Double ?? 0.35)
        s.spaceThumbHintSize = CGFloat(defaults.object(forKey: "spaceThumbHintSize") as? Double ?? 8.0)
        s.spaceThumbHintMode = defaults.string(forKey: "spaceThumbHintMode") ?? "cursor"
        s.spaceThumbHintLeftColor = defaults.string(forKey: "spaceThumbHintLeftColor") ?? "#FF9500"
        s.spaceThumbHintRightColor = defaults.string(forKey: "spaceThumbHintRightColor") ?? "#32ADE6"
        s.aiCommand = defaults.string(forKey: "aiCommand") ?? "/usr/bin/fm respond {prompt}"
        s.aiMode = defaults.string(forKey: "aiMode") ?? "cli"
        s.aiBaseURL = defaults.string(forKey: "aiBaseURL") ?? "http://127.0.0.1:11434/v1"
        s.aiModel = defaults.string(forKey: "aiModel") ?? ""
        s.aiAPIMode = defaults.string(forKey: "aiAPIMode") ?? "chat_completions"
        s.aiExtra = defaults.string(forKey: "aiExtra") ?? ""
        s.aiAPIKey = defaults.string(forKey: "aiAPIKey") ?? ""
        s.fontSize = CGFloat(defaults.object(forKey: "fontSize") as? Double ?? 16.0)
        s.fixedFontSize = CGFloat(defaults.object(forKey: "fixedFontSize") as? Double ?? 18.0)
        s.showCodeHint = defaults.object(forKey: "showCodeHint") as? Bool ?? false
        s.proofreadEnabled = defaults.object(forKey: "proofreadEnabled") as? Bool ?? false
        s.composingCodeCase = defaults.string(forKey: "composingCodeCase") ?? "lower"
        if s.composingCodeCase != "upper" { s.composingCodeCase = "lower" }
        s.toastFontSize = CGFloat(defaults.object(forKey: "toastFontSize") as? Double ?? 36.0)
        s.toastOpacity = CGFloat(defaults.object(forKey: "toastOpacity") as? Double ?? 1.0)
        s.toastFontStyle = defaults.string(forKey: "toastFontStyle") ?? "system"
        s.visualEffects = defaults.string(forKey: "visualEffects") ?? "full"
        s.toastTextColor = defaults.string(forKey: "toastTextColor") ?? "#FFFFFF"
        s.toastStroke = defaults.object(forKey: "toastStroke") as? Bool ?? false
        s.toastStrokeColor = defaults.string(forKey: "toastStrokeColor") ?? "#000000"
        s.toastStrokeWidth = defaults.object(forKey: "toastStrokeWidth") as? Double ?? 1.0
        s.showActivateToast = defaults.object(forKey: "showActivateToast") as? Bool ?? true
        s.typewriterSoundEnabled = defaults.object(forKey: "typewriterSoundEnabled") as? Bool ?? false
        s.typewriterSoundVolume = min(1.0, max(0.0, defaults.object(forKey: "typewriterSoundVolume") as? Double ?? 0.7))
        s.errorSoundEnabled = defaults.object(forKey: "errorSoundEnabled") as? Bool ?? false
        s.errorSoundVolume = min(1.0, max(0.0, defaults.object(forKey: "errorSoundVolume") as? Double ?? 0.7))
        s.modeIndicatorStyle = ModeIndicatorPolicy.normalizedStyle(defaults.string(forKey: "modeIndicatorStyle") ?? "off")
        s.modeIndicatorFontSize = min(24, max(10, CGFloat(defaults.object(forKey: "modeIndicatorFontSize") as? Double ?? 13.0)))
        s.modeIndicatorBgOpacity = min(1.0, max(0.3, CGFloat(defaults.object(forKey: "modeIndicatorBgOpacity") as? Double ?? 0.85)))
        s.appearanceMode = defaults.string(forKey: "appearanceMode") ?? "auto"
        s.translationTargetLanguage = TranslationSupport.normalizedTarget(defaults.string(forKey: "translationTargetLanguage") ?? "zh-Hant")
        s.translationCustomCommands = defaults.string(forKey: "translationCustomCommands") ?? ""
        s.homophoneMultiReading = defaults.object(forKey: "homophoneMultiReading") as? Bool ?? false
        s.homophoneAutoExit = defaults.object(forKey: "homophoneAutoExit") as? Bool ?? false
        s.suggestEnabled = defaults.object(forKey: "suggestEnabled") as? Bool ?? true
        s.arrowNavigateSuggest = defaults.object(forKey: "arrowNavigateSuggest") as? Bool ?? true
        s.afmSuggest = defaults.object(forKey: "afmSuggest") as? Bool ?? false
        s.afmInEnglishMode = defaults.object(forKey: "afmInEnglishMode") as? Bool ?? false
        s.afmPauseSeconds = min(10.0, max(0.5, defaults.object(forKey: "afmPauseSeconds") as? Double ?? 1.2))  // 載入夾限（手改 plist 防越界）
        s.afmDisplayTimeout = min(10.0, max(0, defaults.object(forKey: "afmDisplayTimeout") as? Double ?? 6.0))  // AFM 載入夾限；0=不清除
        s.suggestDisplayTimeout = min(10.0, max(0, defaults.object(forKey: "suggestDisplayTimeout") as? Double ?? 6.0))  // 一般聯想載入夾限
        if defaults.object(forKey: "suggestDisplayTimeout") == nil { s.suggestDisplayTimeout = s.afmDisplayTimeout }  // 舊版共用值升級 fallback
        s.afmCandidateCount = min(3, max(1, defaults.object(forKey: "afmCandidateCount") as? Int ?? 2))  // 載入夾限（手改 plist 防越界），與 setter 一致
        s.afmNextSentence = defaults.object(forKey: "afmNextSentence") as? Bool ?? false
        s.outputSimplified = defaults.object(forKey: "outputSimplified") as? Bool ?? false
        s.fuzzyMatch = defaults.object(forKey: "fuzzyMatch") as? Bool ?? true
        s.suggestStrategy = defaults.string(forKey: "suggestStrategy") ?? "general"
        s.wordCorpus = defaults.string(forKey: "wordCorpus") ?? "wiki"
        s.wordQuickEnabled = defaults.object(forKey: "wordQuickEnabled") as? Bool ?? false
        s.wordQuickPattern = defaults.string(forKey: "wordQuickPattern") ?? "HHHH"
        s.wordQuickPattern = WordQuickPattern.normalizedForWord(s.wordQuickPattern, wordLength: 4)
        s.wordQuickPattern3 = defaults.string(forKey: "wordQuickPattern3") ?? "HHH"
        s.wordQuickPattern3 = WordQuickPattern.normalizedForWord(s.wordQuickPattern3, wordLength: 3)
        s.wordQuickUseMoedict = defaults.object(forKey: "wordQuickUseMoedict") as? Bool ?? true
        s.wordQuickUseWiki = defaults.object(forKey: "wordQuickUseWiki") as? Bool ?? true
        s.wordQuickUseNews = defaults.object(forKey: "wordQuickUseNews") as? Bool ?? true
        let wqThreshold = defaults.object(forKey: "wordQuickWikiThreshold") as? Int ?? 100
        s.wordQuickWikiThreshold = [50, 100, 200].contains(wqThreshold) ? wqThreshold : 100
        s.wordQuickAdvEnabled = defaults.object(forKey: "wordQuickAdvEnabled") as? Bool ?? false
        s.wordQuickGeneralDictEnabled = defaults.object(forKey: "wordQuickGeneralDictEnabled") as? Bool ?? false
        s.regionVariant = defaults.string(forKey: "regionVariant") ?? "tw"
        s.charSuggest = defaults.object(forKey: "charSuggest") as? Bool ?? true
        s.emojiSuggest = defaults.object(forKey: "emojiSuggest") as? Bool ?? true
        s.emojiFirst = defaults.object(forKey: "emojiFirst") as? Bool ?? true
        s.suggestPreselect = defaults.object(forKey: "suggestPreselect") as? Bool ?? false
        s.corpusVariant = defaults.string(forKey: "corpusVariant") ?? "lite"
        s.shiftDigitOutput = defaults.string(forKey: "shiftDigitOutput") ?? "symbol"
        s.englishToggleKey = defaults.string(forKey: "englishToggleKey") ?? "shift"
        // 合法值只有四種；異常值（舊版/手改）一律回落 shift 保現行行為
        if !["shift", "capslock", "both", "none"].contains(s.englishToggleKey) { s.englishToggleKey = "shift" }
        s.inputModePolicy = defaults.string(forKey: "inputModePolicy") ?? "remember"
        if !["remember", "resetChinese", "resetEnglish", "global"].contains(s.inputModePolicy) { s.inputModePolicy = "remember" }
        s.allowSecureInput = defaults.object(forKey: "allowSecureInput") as? Bool ?? false
        s.englishSuggest = defaults.object(forKey: "englishSuggest") as? Bool ?? true
        s.englishNextWord = defaults.object(forKey: "englishNextWord") as? Bool ?? true
        s.englishPanelMode = defaults.string(forKey: "englishPanelMode") ?? "cursor"
        #if os(iOS)
        s.punctuationPairing = defaults.object(forKey: "punctuationPairing") as? Bool ?? true
        #else
        s.punctuationPairing = defaults.object(forKey: "punctuationPairing") as? Bool ?? false
        #endif
        s.debugMode = defaults.object(forKey: "debugMode") as? Bool ?? false
        s.highContrast = defaults.object(forKey: "highContrast") as? Bool ?? false
        s.syncFolder = defaults.string(forKey: "syncFolder")
        s.mcpEnabled = defaults.object(forKey: "mcpEnabled") as? Bool ?? false
        s.mcpPort = defaults.object(forKey: "mcpPort") as? Int ?? 8080
        if !(1024...65535).contains(s.mcpPort) { s.mcpPort = 8080 }
        s.mcpVaultPath = defaults.string(forKey: "mcpVaultPath") ?? ""
        #if !MINIMAL
        s.currentContext = defaults.string(forKey: "currentContext")
        #endif
        return s
    }

    /// 重讀 defaults 並替換快照。讀取與替換同在鎖內：並發 refresh 依完成
    /// 序序列化，後完成者必讀到較新的 defaults，不會以舊值蓋回新值。
    /// setter 寫入後立即呼叫，讓同行程的變更（如引擎的 ,,SG 切換）即刻生效。
    static func refreshSnapshot() {
        snapshotLock.lock()
        _snapshot = loadSnapshot()
        snapshotLock.unlock()
        // 語境列握手：ContextBar 套用語境前先寫暫態鍵 "pendingInputMode" 再
        // 廣播 prefsChanged；重讀快照後於此把鍵讀走（讀後即移除，單一消費者），
        // 由 YabomishInputController.activateServer 取用套用到引擎。
        if let mode = defaults.string(forKey: "pendingInputMode") {
            defaults.removeObject(forKey: "pendingInputMode")
            pendingInputMode = mode
        }
    }

    /// 領域擴充檔案讀取快照欄位的唯一入口，維持與原本 getter 相同的鎖與原子性。
    static func snapshotValue<T>(_ keyPath: KeyPath<Snapshot, T>) -> T {
        snapshotLock.lock(); defer { snapshotLock.unlock() }
        return _snapshot[keyPath: keyPath]
    }

    #if os(macOS)
    /// 跨行程偏好變更通知：YabomishPrefs app 寫入 defaults 後廣播此名稱。
    /// 以 static let 的 lazy 執行緒安全初始化保證整個程式生命週期只註冊一次。
    private static let prefsChangedObserver: Void = {
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { _ in YabomishPrefs.refreshSnapshot() }
    }()
    #endif

    /// 廣播偏好變更給共用 suite 的另一行程（IM ↔ Prefs app）。
    static func postPrefsChanged() {
        #if os(macOS)
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.prefsChanged"), object: nil)
        #endif
    }

    /// 語境列套用的暫態輸入模式（InputMode rawValue）。refreshSnapshot() 收到
    /// prefsChanged 後讀走 defaults 的 "pendingInputMode" 存放於此（鍵即移除）。
    /// 單一消費者：YabomishInputController.activateServer 讀取後須清為 nil。
    static var pendingInputMode: String?
}
