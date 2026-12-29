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
    private struct Snapshot {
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
        var afmDisplayTimeout: Double = 6.0  // AFM 建議顯示秒數（0=不清除；0.5–10 秒，滑桿＋預設值）
        var afmNextSentence = false  // AFM 下一句建議模式（與續寫互斥，同開時下一句優先）
        var outputSimplified = false  // 繁體送出前轉簡體（預設關；variant-matrix output-conversion）
        var fuzzyMatch = true
        var suggestStrategy = "general"
        var wordCorpus = "wiki"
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
        s.afmDisplayTimeout = min(10.0, max(0, defaults.object(forKey: "afmDisplayTimeout") as? Double ?? 6.0))  // 載入夾限；0=不清除
        s.afmCandidateCount = min(3, max(1, defaults.object(forKey: "afmCandidateCount") as? Int ?? 2))  // 載入夾限（手改 plist 防越界），與 setter 一致
        s.afmNextSentence = defaults.object(forKey: "afmNextSentence") as? Bool ?? false
        s.outputSimplified = defaults.object(forKey: "outputSimplified") as? Bool ?? false
        s.fuzzyMatch = defaults.object(forKey: "fuzzyMatch") as? Bool ?? true
        s.suggestStrategy = defaults.string(forKey: "suggestStrategy") ?? "general"
        s.wordCorpus = defaults.string(forKey: "wordCorpus") ?? "wiki"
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
        #if !MINIMAL
        s.currentContext = defaults.string(forKey: "currentContext")
        #endif
        return s
    }

    /// 重讀 defaults 並替換快照。讀取與替換同在鎖內：並發 refresh 依完成
    /// 序序列化，後完成者必讀到較新的 defaults，不會以舊值蓋回新值。
    /// setter 寫入後立即呼叫，讓同行程的變更（如引擎的 ,,SG 切換）即刻生效。
    private static func refreshSnapshot() {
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

    /// Auto-commit when single candidate and code cannot extend further
    static var autoCommit: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.autoCommit
        }
        set {
            defaults.set(newValue, forKey: "autoCommit")
            refreshSnapshot()
        }
    }

    /// Candidate panel position: "cursor" (near input) or "fixed" (screen bottom-center)
    static var panelPosition: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.panelPosition
        }
        set {
            defaults.set(newValue, forKey: "panelPosition")
            refreshSnapshot()
        }
    }

    /// Cursor mode layout: when true, display candidates horizontally instead of vertically
    static var cursorHorizontal: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.cursorHorizontal
        }
        set {
            defaults.set(newValue, forKey: "cursorHorizontal")
            refreshSnapshot()
        }
    }

    /// 繁體送出前轉簡體（variant-matrix output-conversion；預設關）
    static var outputSimplified: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.outputSimplified
        }
        set {
            defaults.set(newValue, forKey: "outputSimplified")
            refreshSnapshot()
        }
    }

    // MARK: - Fixed-mode panel settings

    /// Horizontal alignment: "center", "left", "right"
    static var fixedAlignment: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedAlignment
        }
        set {
            defaults.set(newValue, forKey: "fixedAlignment")
            refreshSnapshot()
        }
    }

    /// Panel opacity 0.3–1.0
    static var fixedAlpha: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedAlpha
        }
        set {
            defaults.set(Double(newValue), forKey: "fixedAlpha")
            refreshSnapshot()
        }
    }

    // MARK: - English candidate style(中英分色)

    /// 鎖定(預設開):英文候選樣式全跟中文。解鎖後 eng* 鍵生效,空值逐項沿用。
    static var englishStyleLinked: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.englishStyleLinked }
        set { defaults.set(newValue, forKey: "englishStyleLinked"); refreshSnapshot() }
    }
    /// 英文候選字色 hex,空串=沿用中文設定。
    static var engTextColor: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.engTextColor }
        set { defaults.set(newValue, forKey: "engTextColor"); refreshSnapshot() }
    }
    /// 英文候選字體名(如 "Menlo"/"Avenir Next"),空串=沿用中文設定(系統字)。
    static var engFontName: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.engFontName }
        set { defaults.set(newValue, forKey: "engFontName"); refreshSnapshot() }
    }
    /// 英文固定窗背景透明度覆寫:0=沿用 fixedAlpha;否則 0.3-1.0。
    static var engPanelAlpha: CGFloat {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.engPanelAlpha }
        set { defaults.set(Double(newValue), forKey: "engPanelAlpha"); refreshSnapshot() }
    }

    // MARK: - Space thumb hint

    /// 拇指提示：顯示對側拇指該按 Space 的角落色點（預設關）
    static var spaceThumbHint: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHint
        }
        set {
            defaults.set(newValue, forKey: "spaceThumbHint")
            refreshSnapshot()
        }
    }

    /// 拇指提示透明度 0.1–1.0（預設 0.35）
    static var spaceThumbHintOpacity: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHintOpacity
        }
        set {
            defaults.set(Double(newValue), forKey: "spaceThumbHintOpacity")
            refreshSnapshot()
        }
    }

    /// 拇指提示色點直徑（pt，預設 8）
    static var spaceThumbHintSize: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHintSize
        }
        set {
            defaults.set(Double(newValue), forKey: "spaceThumbHintSize")
            refreshSnapshot()
        }
    }

    /// 拇指提示顯示時機：「cursor」僅隨游標模式（預設）；「always」固定模式也顯示
    static var spaceThumbHintMode: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHintMode
        }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintMode")
            refreshSnapshot()
        }
    }

    /// 左手拇指提示色（左下點），"#RRGGBB"
    static var spaceThumbHintLeftColor: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHintLeftColor
        }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintLeftColor")
            refreshSnapshot()
        }
    }

    /// 右手拇指提示色（右下點），"#RRGGBB"
    static var spaceThumbHintRightColor: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.spaceThumbHintRightColor
        }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintRightColor")
            refreshSnapshot()
        }
    }

    /// ,,AI 指令樣板：{prompt} 為佔位符，以空白切 argv。
    /// 預設 macOS 27+ 內建 fm；可換 ollama/llama.cpp/claude 等 CLI。
    static var aiCommand: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.aiCommand
        }
        set {
            defaults.set(newValue, forKey: "aiCommand")
            refreshSnapshot()
        }
    }

    /// aiMode: "cli" spawn aiCommand；"http" POST 到 aiBaseURL（OpenAI 相容）。
    static var aiMode: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiMode }
        set { defaults.set(newValue, forKey: "aiMode"); refreshSnapshot() }
    }
    static var aiBaseURL: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiBaseURL }
        set { defaults.set(newValue, forKey: "aiBaseURL"); refreshSnapshot() }
    }
    static var aiModel: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiModel }
        set { defaults.set(newValue, forKey: "aiModel"); refreshSnapshot() }
    }
    static var aiAPIMode: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiAPIMode }
        set { defaults.set(newValue, forKey: "aiAPIMode"); refreshSnapshot() }
    }
    static var aiExtra: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiExtra }
        set { defaults.set(newValue, forKey: "aiExtra"); refreshSnapshot() }
    }
    /// API key 存 suite plist 明文（與其他 pref 同等級的本機檔案保護）；
    /// 要更高隔離可日後搬 Keychain——launchd 行程兩者都讀得到。
    static var aiAPIKey: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.aiAPIKey }
        set { defaults.set(newValue, forKey: "aiAPIKey"); refreshSnapshot() }
    }

    /// Y offset above Dock (points)
    static var fixedYOffset: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedYOffset
        }
        set {
            defaults.set(Double(newValue), forKey: "fixedYOffset")
            refreshSnapshot()
        }
    }

    /// 固定窗底部碰撞迴避:"off"不迴避/"raise"自動抬升(預設)/"followCursor"隨游標
    static var fixedAvoidance: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedAvoidance
        }
        set {
            defaults.set(newValue, forKey: "fixedAvoidance")
            refreshSnapshot()
        }
    }

    /// 抬升迴避時窗底與輸入行頂的間隙(px)
    static var fixedAvoidanceGap: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedAvoidanceGap
        }
        set {
            defaults.set(Double(newValue), forKey: "fixedAvoidanceGap")
            refreshSnapshot()
        }
    }

    // MARK: - Font size

    /// Candidate panel font size (cursor mode)
    static var fontSize: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fontSize
        }
        set {
            defaults.set(Double(newValue), forKey: "fontSize")
            refreshSnapshot()
        }
    }

    /// Fixed-mode font size
    static var fixedFontSize: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fixedFontSize
        }
        set {
            defaults.set(Double(newValue), forKey: "fixedFontSize")
            refreshSnapshot()
        }
    }

    // MARK: - Learning aids

    /// Show Boshiamy code after committing a character
    static var showCodeHint: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.showCodeHint
        }
        set {
            defaults.set(newValue, forKey: "showCodeHint")
            refreshSnapshot()
        }
    }

    // MARK: - Mode toast

    /// Toast font size
    static var toastFontSize: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.toastFontSize
        }
        set {
            defaults.set(Double(newValue), forKey: "toastFontSize")
            refreshSnapshot()
        }
    }

    /// Toast 視窗透明度 0.3–1.0
    static var toastOpacity: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.toastOpacity
        }
        set {
            defaults.set(Double(newValue), forKey: "toastOpacity")
            refreshSnapshot()
        }
    }

    /// Toast 字體風格: "system" / "rounded" / "serif"
    static var toastFontStyle: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.toastFontStyle }
        set { defaults.set(newValue, forKey: "toastFontStyle"); refreshSnapshot() }
    }

    /// 視覺效果等級: "full"（Liquid Glass）/ "none"（純色無效果）
    static var visualEffects: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.visualEffects }
        set { defaults.set(newValue, forKey: "visualEffects"); refreshSnapshot() }
    }

    /// Toast 文字色（#RRGGBB hex）
    static var toastTextColor: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.toastTextColor }
        set { defaults.set(newValue, forKey: "toastTextColor"); refreshSnapshot() }
    }

    /// Toast 文字描邊（字幕式外框，亮背景可讀）
    static var toastStroke: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.toastStroke }
        set { defaults.set(newValue, forKey: "toastStroke"); refreshSnapshot() }
    }

    /// Toast 描邊色（#RRGGBB hex）
    static var toastStrokeColor: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.toastStrokeColor }
        set { defaults.set(newValue, forKey: "toastStrokeColor"); refreshSnapshot() }
    }

    /// 描邊粗細（px），套用到 strokeWidth 時換算為字號百分比
    static var toastStrokeWidth: Double {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.toastStrokeWidth }
        set { defaults.set(newValue, forKey: "toastStrokeWidth"); refreshSnapshot() }
    }

    /// 中文組字字碼顯示大小寫："lower"（預設 abc）／"upper"（ABC）；只影響顯示，不改查表。
    static var composingCodeCase: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.composingCodeCase
        }
        set {
            defaults.set(ComposingCodeDisplay.normalizedPref(newValue), forKey: "composingCodeCase")
            refreshSnapshot()
        }
    }

    /// 切換進 Yabomish 時顯示模式 toast
    static var showActivateToast: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.showActivateToast
        }
        set {
            defaults.set(newValue, forKey: "showActivateToast")
            refreshSnapshot()
        }
    }

    /// 可選的常駐中英模式指示器："off"（預設）／"menubar"（獨立選單列指示器）／
    /// "floating"（右下可拖曳狀態窗）／"both"（兩者同時顯示，複選）。
    /// 只顯示 Yabomish 內部模式，不改系統 menu bar 的 Input Source 圖示；不影響 showActivateToast 的中央 HUD。
    static var modeIndicatorStyle: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.modeIndicatorStyle
        }
        set {
            defaults.set(ModeIndicatorPolicy.normalizedStyle(newValue), forKey: "modeIndicatorStyle")
            refreshSnapshot()
        }
    }

    /// 右下狀態窗圖示大小（10...24 pt）；只影響常駐右下狀態窗的炸蝦標。
    static var modeIndicatorFontSize: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.modeIndicatorFontSize
        }
        set {
            defaults.set(Double(ModeIndicatorPolicy.normalizedFloatingFontSize(newValue)),
                         forKey: "modeIndicatorFontSize")
            refreshSnapshot()
        }
    }

    /// 右下狀態窗背景透明度（0.3...1.0）；只套底色，文字保持不透明。
    static var modeIndicatorBgOpacity: CGFloat {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.modeIndicatorBgOpacity
        }
        set {
            defaults.set(Double(ModeIndicatorPolicy.normalizedFloatingBgOpacity(newValue)),
                         forKey: "modeIndicatorBgOpacity")
            refreshSnapshot()
        }
    }

    private static let modeIndicatorXKey = "modeIndicatorX"
    private static let modeIndicatorYKey = "modeIndicatorY"

    /// 右下狀態窗最後儲存的螢幕座標（nil = 尚未拖曳過，使用右下角預設位置）。
    static var modeIndicatorOrigin: NSPoint? {
        get {
            guard defaults.object(forKey: modeIndicatorXKey) != nil,
                  defaults.object(forKey: modeIndicatorYKey) != nil else { return nil }
            return NSPoint(x: defaults.double(forKey: modeIndicatorXKey),
                           y: defaults.double(forKey: modeIndicatorYKey))
        }
        set {
            if let p = newValue {
                defaults.set(Double(p.x), forKey: modeIndicatorXKey)
                defaults.set(Double(p.y), forKey: modeIndicatorYKey)
            } else {
                defaults.removeObject(forKey: modeIndicatorXKey)
                defaults.removeObject(forKey: modeIndicatorYKey)
            }
        }
    }

    /// 英文候選窗定位模式:cursor(預設,跟隨游標)/fixed(固定,同中文固定窗含迴避)/inherit(同中文設定)
    static var englishPanelMode: String {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.englishPanelMode }
        set { defaults.set(newValue, forKey: "englishPanelMode"); refreshSnapshot() }
    }
    /// 英文模式下的字典補全聯想（移植自 iOS 版；預設開）
    static var englishNextWord: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.englishNextWord }
        set { defaults.set(newValue, forKey: "englishNextWord"); refreshSnapshot() }
    }
    static var englishSuggest: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.englishSuggest }
        set { defaults.set(newValue, forKey: "englishSuggest"); refreshSnapshot() }
    }

    // MARK: - Appearance

    /// 介面外觀（候選字窗／提示窗）: "auto"（跟隨系統）/ "light" / "dark"
    static var appearanceMode: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.appearanceMode
        }
        set {
            defaults.set(newValue, forKey: "appearanceMode")
            refreshSnapshot()
        }
    }

    /// `,,TR` 系統翻譯的目標語言（預設繁體中文；僅接受 TranslationSupport.targets 清單）
    static var translationTargetLanguage: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.translationTargetLanguage
        }
        set {
            defaults.set(TranslationSupport.normalizedTarget(newValue), forKey: "translationTargetLanguage")
            refreshSnapshot()
        }
    }

    /// 自定義 `,,TR<alias>` 翻譯指令（JSON 物件字串：alias → 目標語言代碼）
    static var translationCustomCommands: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.translationCustomCommands
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: "translationCustomCommands")
            } else {
                defaults.set(newValue, forKey: "translationCustomCommands")
            }
            refreshSnapshot()
        }
    }

    /// 浮動視窗套用的 NSAppearance；nil = 跟隨系統
    static var resolvedAppearance: NSAppearance? {
        switch appearanceMode {
        case "light": return NSAppearance(named: .aqua)
        case "dark":  return NSAppearance(named: .darkAqua)
        default:      return nil
        }
    }

    /// 同音字查詢包含多音字的罕見讀音（如「色」的 ㄕㄜˋ）
    static var homophoneMultiReading: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.homophoneMultiReading
        }
        set {
            defaults.set(newValue, forKey: "homophoneMultiReading")
            refreshSnapshot()
        }
    }

    /// 同音字模式：選字送出後自動退出（預設關閉，維持既有行為）
    static var homophoneAutoExit: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.homophoneAutoExit
        }
        set {
            defaults.set(newValue, forKey: "homophoneAutoExit")
            refreshSnapshot()
        }
    }

    /// Deprecated — 舊版用 bigramSuggest 控制所有聯想，已遷移。
    static func migrateLegacyPrefs() {
        // One-time migration: copy old standard-only values into the shared suite
        // so existing users keep their settings when the IM moves to the suite.
        let migrationFlag = "yabomishMigratedToSuite_v1"
        if !_standard.bool(forKey: migrationFlag) {
            let knownKeys = [
                "autoCommit", "panelPosition", "fixedAlignment", "fixedAlpha", "fixedYOffset",
                "fontSize", "fixedFontSize", "showCodeHint", "zhuyinReverseLookup",
                "toastFontSize", "toastOpacity", "toastFontStyle", "toastTextColor",
                "toastStroke", "toastStrokeColor", "toastStrokeWidth", "showActivateToast", "menuBarLabel",
                "appearanceMode",
                "homophoneMultiReading", "homophoneAutoExit", "suggestEnabled", "useNewEngine",
                "fuzzyMatch", "suggestStrategy", "wordCorpus", "regionVariant", "charSuggest",
                "emojiSuggest", "emojiFirst", "suggestPreselect", "corpusVariant", "shiftDigitOutput",
                "englishToggleKey", "inputModePolicy", "allowSecureInput", "englishSuggest", "englishNextWord", "englishPanelMode", "visualEffects",
                "punctuationPairing", "debugMode", "highContrast", "syncFolder", "currentContext",
                "domainOrder", "suggestLayerOrder", "outputSimplified", "composingCodeCase",
                "modeIndicatorStyle", "modeIndicatorFontSize", "modeIndicatorBgOpacity",
                "modeIndicatorX", "modeIndicatorY"
            ]
            for key in knownKeys {
                if defaults.object(forKey: key) == nil, let value = _standard.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
            for (key, value) in _standard.dictionaryRepresentation() where key.hasPrefix("domain_") {
                if defaults.object(forKey: key) == nil {
                    defaults.set(value, forKey: key)
                }
            }
            // 上面是直接寫 defaults（未走 setter），需手動重讀讓快照同步。
            refreshSnapshot()
            _standard.set(true, forKey: migrationFlag)
        }

        if let old = defaults.object(forKey: "bigramSuggest") as? Bool, old {
            if defaults.object(forKey: "charSuggest") == nil { charSuggest = true }
        }
        for key in ["bigramSuggest", "communityBoost", "contextMode", "wordSuggest", "chengyuFirst"] {
            defaults.removeObject(forKey: key)
            _standard.removeObject(forKey: key)
        }
    }

    // MARK: - Suggestion system

    /// Master switch for suggestion system
    static var suggestEnabled: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.suggestEnabled
        }
        set {
            defaults.set(newValue, forKey: "suggestEnabled")
            refreshSnapshot()
        }
    }
    /// 純聯想態（打完字、composing 空）方向鍵是否瀏覽候選；關＝穿透給 app。
    static var arrowNavigateSuggest: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.arrowNavigateSuggest
        }
        set {
            defaults.set(newValue, forKey: "arrowNavigateSuggest")
            refreshSnapshot()
        }
    }

    /// AFM 背景補全（停頓 1.2s 觸發，預設關；需 macOS 26 + FoundationModels）。
    static var afmSuggest: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmSuggest }
        set { defaults.set(newValue, forKey: "afmSuggest"); refreshSnapshot() }
    }
    /// AFM 候選數（1...3，越界夾限；每次額外一條多一次 respond，停頓非同步）。
    static var afmCandidateCount: Int {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmCandidateCount }
        set { defaults.set(min(3, max(1, newValue)), forKey: "afmCandidateCount"); refreshSnapshot() }
    }
    /// AFM 停頓秒數（0.5–10 秒，越界夾限）。
    static var afmPauseSeconds: Double {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmPauseSeconds }
        set { defaults.set(min(10.0, max(0.5, newValue)), forKey: "afmPauseSeconds"); refreshSnapshot() }
    }
    /// AFM 建議顯示秒數（0=不清除；0–10 秒，越界夾限）。
    static var afmDisplayTimeout: Double {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmDisplayTimeout }
        set { defaults.set(min(10.0, max(0, newValue)), forKey: "afmDisplayTimeout"); refreshSnapshot() }
    }
    /// AFM 模式：false = 續寫最後一段；true = 建議下一句開頭（同開時下一句優先）。
    static var afmNextSentence: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmNextSentence }
        set { defaults.set(newValue, forKey: "afmNextSentence"); refreshSnapshot() }
    }
    /// AFM 英數模式 opt-in(POC,預設關):開啟後英數模式也觸發/顯示停頓補全。
    /// 不進遷移鍵清單——與 afm* 家族一致,各 suite 獨立。
    static var afmInEnglishMode: Bool {
        get { snapshotLock.lock(); defer { snapshotLock.unlock() }; return _snapshot.afmInEnglishMode }
        set { defaults.set(newValue, forKey: "afmInEnglishMode"); refreshSnapshot() }
    }

    /// Fuzzy match: try adjacent-key substitution when no candidates found
    static var fuzzyMatch: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.fuzzyMatch
        }
        set {
            defaults.set(newValue, forKey: "fuzzyMatch")
            refreshSnapshot()
        }
    }

    /// 策略：general（詞級→詞庫→字級）/ domain（詞庫→詞級→字級）/ char（字級→詞級→詞庫）
    static var suggestStrategy: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.suggestStrategy
        }
        set {
            defaults.set(newValue, forKey: "suggestStrategy")
            defaults.removeObject(forKey: "suggestLayerOrder")   // 舊策略改寫後，完整順序失效（FEAT-004）
            refreshSnapshot()
        }
    }

    /// 詞級語料：moedict / wiki / news
    static var wordCorpus: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.wordCorpus
        }
        set {
            defaults.set(newValue, forKey: "wordCorpus")
            refreshSnapshot()
        }
    }

    /// 地區用詞：tw / cn
    static var regionVariant: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.regionVariant
        }
        set {
            defaults.set(newValue, forKey: "regionVariant")
            refreshSnapshot()
        }
    }

    /// Char-level suggestions (bigram, trigram)
    static var charSuggest: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.charSuggest
        }
        set {
            defaults.set(newValue, forKey: "charSuggest")
            refreshSnapshot()
        }
    }

    /// 聯想列是否包含 Emoji 建議（Unicode CLDR 字元對照）
    static var emojiSuggest: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.emojiSuggest
        }
        set {
            defaults.set(newValue, forKey: "emojiSuggest")
            refreshSnapshot()
        }
    }

    /// Emoji 建議位置：true = 排聯想列最前（既有行為）；false = 文字聯想優先，有剩餘空間才顯示
    static var emojiFirst: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.emojiFirst
        }
        set {
            defaults.set(newValue, forKey: "emojiFirst")
            refreshSnapshot()
        }
    }

    /// 完整聯想層順序（FEAT-004）。字串陣列，四個層 id（word／domain／char／emoji）各一次。
    /// 空陣列或沒有這個鍵時，沿用 suggestStrategy 與 emojiFirst 推導（見 SuggestionLayerOrder）。
    static var suggestLayerOrder: [String] {
        get { defaults.stringArray(forKey: "suggestLayerOrder") ?? [] }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: "suggestLayerOrder") }
            else { defaults.set(newValue, forKey: "suggestLayerOrder") }
        }
    }

    /// 語料下載等級（網路版）："lite"（預設，基礎語料約 15MB）或 "full"（全量語料＋專業詞典）。
    /// 由安裝程式在安裝時寫入；只有純聯想顯示資料不存在時的下載行為會參考它。
    static var corpusVariant: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.corpusVariant
        }
        set {
            defaults.set(newValue, forKey: "corpusVariant")
            refreshSnapshot()
        }
    }

    /// 聯想列預先反白第一個候選（預設關：純聯想顯示不反白，升級使用者如偏好舊觀感可開啟）。
    /// 關閉時數字鍵仍可直接選詞、方向鍵從第一個候選開始導航。
    /// 僅影響純聯想顯示（組字已空）；組字候選一律反白第一個，不受此偏好影響。
    static var suggestPreselect: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.suggestPreselect
        }
        set {
            defaults.set(newValue, forKey: "suggestPreselect")
            refreshSnapshot()
        }
    }

    /// 候選／聯想顯示時 Shift+數字鍵的輸出："symbol"（預設，!@#$%^&*()）或 "digit"（1234567890）。
    /// 僅影響候選顯示中；idle 狀態的 Shift+數字恆為符號，組字中的 Shift+8 萬用碼不受此偏好影響。
    static var shiftDigitOutput: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.shiftDigitOutput
        }
        set {
            defaults.set(newValue, forKey: "shiftDigitOutput")
            refreshSnapshot()
        }
    }

    /// 中英切換鍵："shift"（預設，Shift 快按）/ "capslock" / "both" / "none"。
    /// capslock/both 時 Caps Lock 變專用切換鍵——.capsLock flag 不再有
    /// 「大寫」語意（由 controller 遮罩），LED/系統 caps 狀態不影響打字行為。
    /// none 時兩鍵都不切（只能從輸入法選單選英文），.capsLock 恢復大寫語意。
    /// 注意：macOS 系統設定「使用 Caps Lock 切換輸入來源」若開啟會先攔截事件。
    static var englishToggleKey: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.englishToggleKey
        }
        set {
            defaults.set(newValue, forKey: "englishToggleKey")
            refreshSnapshot()
        }
    }

    /// 輸入模式策略：remember(預設)／resetChinese／resetEnglish。
    static var inputModePolicy: String {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.inputModePolicy
        }
        set {
            defaults.set(newValue, forKey: "inputModePolicy")
            refreshSnapshot()
        }
    }

    // MARK: - Per-app 模式記憶（remember 策略的持久層；不進 snapshot——非熱讀）

    private static let appModeMemoryKey = "appModeMemory"
    /// 全域中英模式共用鍵(issue #31):inputModePolicy="global" 時的唯一事實來源。
    private static let globalEnglishModeKey = "globalEnglishMode"

    /// 讀某 bundle-id 上次明示的模式（true=英文）；無記錄回 nil。
    static func rememberedEnglishMode(bundleID: String) -> Bool? {
        (defaults.dictionary(forKey: appModeMemoryKey)?[bundleID] as? Bool)
    }

    /// 寫某 bundle-id 的模式記憶。僅使用者明示切換（shift/選單）時呼叫——
    /// 政策驅動的啟用推送不寫，表內只留「意圖」，不留「衍生狀態」。
    /// 同寫全域鍵:無論政策一律寫(最後切換者贏),policy 只影響讀——
    /// 未選 global 者此鍵躺著無害,日後切政策無縫銜接。寫入咽喉本來就
    /// 收斂在此(shift 與選單兩路),正確性由收斂結構保證。
    static func recordEnglishMode(bundleID: String, english: Bool) {
        var table = defaults.dictionary(forKey: appModeMemoryKey) ?? [:]
        table[bundleID] = english
        defaults.set(table, forKey: appModeMemoryKey)
        defaults.set(english, forKey: globalEnglishModeKey)
    }

    /// 讀全域中英模式(issue #31);無記錄回 false(中文)。照 per-app 先例直讀
    /// defaults 不進 snapshot——啟用瞬間才讀,不在打字熱路徑。
    static func readGlobalEnglishMode() -> Bool {
        defaults.object(forKey: globalEnglishModeKey) as? Bool ?? false
    }

    /// 密碼／安全欄位放行：macOS Secure Event Input 啟用時，預設（false）
    /// IM 直接放行按鍵不處理——組字緩衝、字頻學習、debug.log 都不接觸密碼。
    /// 設 true 則安全欄位照常組字；即使如此，安全期間 debug.log 與字頻
    /// 學習依然靜音（不落檔），僅在記憶體中處理。
    static var allowSecureInput: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.allowSecureInput
        }
        set {
            defaults.set(newValue, forKey: "allowSecureInput")
            refreshSnapshot()
        }
    }

    /// Domain dictionary toggle (per-domain key, e.g. "domain_it")
    static func domainEnabled(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? false
    }
    static func setDomainEnabled(_ key: String, _ value: Bool) {
        defaults.set(value, forKey: key)
    }

    /// Domain priority: smaller = higher priority (like nice). Default 0.
    static func domainPriority(_ key: String) -> Int {
        defaults.object(forKey: key + "_pri") as? Int ?? 0
    }
    static func setDomainPriority(_ key: String, _ value: Int) {
        defaults.set(value, forKey: key + "_pri")
    }

    /// 標點配對：打「自動補」（iOS 風格）。關閉則各別輸出（macOS 傳統）。
    static var punctuationPairing: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.punctuationPairing
        }
        set {
            defaults.set(newValue, forKey: "punctuationPairing")
            refreshSnapshot()
        }
    }


    /// Debug mode: write detailed logs to AppConstants.sharedDir/debug.log
    static var debugMode: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.debugMode
        }
        set {
            defaults.set(newValue, forKey: "debugMode")
            refreshSnapshot()
        }
    }

    /// 候選字高對比模式：加粗 + 文字陰影
    static var highContrast: Bool {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.highContrast
        }
        set {
            defaults.set(newValue, forKey: "highContrast")
            refreshSnapshot()
        }
    }

    /// 同步資料夾（nil = 不開啟，使用本機 AppConstants.sharedDir）— 同步 freq.json + tables/*.txt
    static var syncFolder: String? {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.syncFolder
        }
        set {
            defaults.set(newValue, forKey: "syncFolder")
            refreshSnapshot()
        }
    }

    // MARK: - Context Switcher

    #if !MINIMAL
    static var currentContext: String? {
        get {
            snapshotLock.lock(); defer { snapshotLock.unlock() }
            return _snapshot.currentContext
        }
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
    #endif
}
