#if canImport(FoundationModels)
import FoundationModels
#endif
import Cocoa
import InputMethodKit

/// 跨執行緒共用的單一值，讀寫都在鎖內（URLSession 回呼、watchdog 與等待端之間使用）。
final class LockedBox<T> {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

@objc(YabomishInputController)
class YabomishInputController: IMKInputController {

    // MARK: - Shared

    static let cinTable: CINTable = {
        let t = CINTable()
        t.reload()
        if t.isEmpty { DebugLog.log("YabomishIM: No CIN table. Place liu.cin in \(AppConstants.sharedDir)") }
        return t
    }()

    static let freqTracker = FreqTracker()
    static weak var activeSession: YabomishInputController?
    static var yabomishWasActive = false
    private static var sharedFullWidthInputMode = false

    /// Classic Boshiamy full-width direct input state, toggled by Shift+Space.
    /// Shared across input contexts so switching apps keeps the chosen width mode.
    var fullWidthInputMode: Bool {
        get { Self.sharedFullWidthInputMode }
        set { Self.sharedFullWidthInputMode = newValue }
    }

    /// App 啟動後的一次性背景任務：字頻同步資料夾合併（syncFolder ↔ freq.db）。
    /// 於背景執行緒觸發，避免 FreqTracker 首次建立時的 SQLite／JSON I/O 落在主執行緒。
    static func startBackgroundTasks() {
        DispatchQueue.global(qos: .utility).async { freqTracker.deferredMerge() }
    }

    static let inputSourceObserver: Void = {
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"),
            object: nil, queue: .main
        ) { _ in
            let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
            let id = src.flatMap { TISGetInputSourceProperty($0, kTISPropertyInputSourceID) }
                .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
            if id?.contains("yabomishim") != true {
                yabomishWasActive = false
            }
        }
    }()

    var panel: CandidatePanel { CandidatePanel.shared }
    /// 剪貼簿非同步流程的協調器：持有 request/session 狀態，controller 只負責路由。
    let translationCoordinator = ClipboardTranslationCoordinator()
    let ocrCoordinator = ClipboardOCRCoordinator()
    /// 英文聯想／next-word 狀態與候選流程（控制器的 engPrefix 等為相容代理）。
    let englishSuggestion = EnglishSuggestionCoordinator()
    /// AFM 停頓補全狀態與流程（cross-session 作廢計數在 coordinator 內為 static）。
    let afmCompletion = AFMCompletionCoordinator()
    #if !MINIMAL
    /// LLM 指令／浮窗／runFM 流程（整檔 #if !MINIMAL：nano 離線契約）。
    let llmCommand = LLMCommandCoordinator()
    #endif
    /// 按鍵路由：handleWithNewEngine 全流程（flagsChanged、英文、注音／拼音、特殊鍵與選字）。
    let keyRouter = InputKeyRouter()
    /// 引擎 delegate／候選窗事件處理（marked 組字、候選、送出、貼上、聯想收起計時）。
    let engineEventHandler = InputEngineEventHandler()

    /// 收編期間旗標：exitZhuyin/exitPinyinMode、handleEscape 會經 delegate 觸發
    /// engineDidShowToast，而此時 IM 已停用、焦點常已移到新 app，toast 會彈在
    /// 錯的畫面上；收編期間於 engineDidShowToast 靜音。
    var isDeactivating = false

    /// 啟用窗口：activateServer 起 0.5s 內的 inputMode 交付視為系統狀態交付,
    /// 非使用者選單意圖——setValue 依此分級（詳該處註）。
    var activationModeWindow = false
    /// 本次啟用解析是否命中 per-app 記憶（remember 政策的交付分級用）。
    var activationMemoryHit = false
    /// 最近一次推送給系統的 mode——交付值相同即推送回聲,純噪音。
    var lastPushedModeID: String?

    // MARK: - Key Handling

    override func recognizedEvents(_ sender: Any!) -> Int {
        let flags: NSEvent.EventTypeMask = [.keyDown, .flagsChanged]
        return Int(flags.rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event = event else { return false }
        guard event.type == .keyDown || event.type == .flagsChanged else { return false }
        guard let client = sender as? (NSObjectProtocol & IMKTextInput) else { return false }
        // macOS Secure Event Input（密碼欄／Keychain 提示等）：
        // 預設放行不處理（密碼原樣送達，IM 完全不接觸）；使用者於偏好
        // 開放 allowSecureInput 時照常組字——但即使放行，安全期間
        // debug.log 與字頻學習一律靜音，不落檔不留學習記錄。
        let secure = IsSecureEventInputEnabled()
        DebugLog.muted = secure
        Self.freqTracker.suppressRecording = secure
        if secure {
            if !YabomishPrefs.allowSecureInput {
                // 安全輸入攔截期間仍追蹤 Caps Lock 狀態，離開密碼欄後第一次大小寫提示不會被當成重複。
                if event.type == .flagsChanged && event.keyCode == 57 {
                    newEngineLastCapsLockOn = event.modifierFlags.contains(.capsLock)
                }
                if !engine.composing.isEmpty { engine.handleEscape() }
                panel.hide()
                if !Self.didNotifySecureInput {
                    Self.didNotifySecureInput = true
                    showModeToast("密碼欄位：輸入法暫停（可在設定開放）")
                }
                return false
            }
        }
        let handled = handleWithNewEngine(event, client: client)
        if !secure { playTypewriterSound(for: event) }
        return handled
    }

    /// 打字機音效跟隨實體 keyDown：字母／標點、空白、退格、換行各走自己的聲音；
    /// 同一鍵固定音色；快捷鍵、修飾鍵、自動重複與安全輸入欄位不播（細部判定在 SoundEffectPolicy）。
    private func playTypewriterSound(for event: NSEvent) {
        guard event.type == .keyDown, !event.isARepeat else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else { return }
        SoundEffectPlayer.shared.playTypewriter(keyCode: event.keyCode)
    }

    func showModeToast(_ text: String) {
        HUDToastPresenter.shared.showModeToast(text)
    }

    /// 模式提示 HUD 的統一閘門（中英切換、特殊模式進出、英文 Caps Lock 大小寫、切入輸入法）。
    /// 受「模式提示」開關（`showActivateToast`）控制；指令回饋／錯誤訊息走 `engineDidShowToast` 不受此閘門影響。
    func showModeHint(_ text: String) {
        guard !isDeactivating, YabomishPrefs.showActivateToast else { return }
        showModeToast(text)
    }

    /// 以系統 Caps Lock 狀態校準大小寫提示快取；IOHID 不可用時清 nil（下一個事件仍會提示）。
    /// 避免在其他 app 翻轉 Caps Lock 後回來時，舊快取讓第一次轉換被誤判成重複事件。
    func syncCapsLockCaseState() {
        newEngineLastCapsLockOn = CapsLockControl.available ? CapsLockControl.isLocked() : nil
    }

    func showCodeHintToast(_ text: String, duration: Double = 1.2) {
        HUDToastPresenter.shared.showCodeHintToast(text, duration: duration)
    }

    // MARK: - Candidate Panel

    override func candidates(_ sender: Any!) -> [Any]! {
        engine.currentCandidates as [Any]
    }
}

// MARK: - New InputEngine Integration

extension YabomishInputController {

    private class WeakClientWrapper {
        weak var client: (NSObjectProtocol & IMKTextInput)?
        init(_ client: (NSObjectProtocol & IMKTextInput)?) { self.client = client }
    }

    private static var _engineClientKey = 0
    weak var engineClient: (NSObjectProtocol & IMKTextInput)? {
        get { (objc_getAssociatedObject(self, &Self._engineClientKey) as? WeakClientWrapper)?.client }
        set { objc_setAssociatedObject(self, &Self._engineClientKey, WeakClientWrapper(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    private static var _engineKey = 0
    var engine: InputEngine {
        if let e = objc_getAssociatedObject(self, &Self._engineKey) as? InputEngine { return e }
        let e = InputEngine(cinTable: Self.cinTable, freqTracker: Self.freqTracker)
        e.delegate = self
        e.loadTable()
        objc_setAssociatedObject(self, &Self._engineKey, e, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return e
    }

    var notFoundRange: NSRange {
        NSRange(location: NSNotFound, length: NSNotFound)
    }

    /// 於目前候選中查找指定文字的索引；找不到時回退 0（沿用原行為）。
    func candidateIndex(of text: String) -> Int {
        engine.currentCandidates.firstIndex(of: text) ?? 0
    }

    /// 相容入口：完整按鍵路由在 InputKeyRouter；controller `handle` 與外部呼叫端仍走此處。
    func handleWithNewEngine(_ event: NSEvent, client: NSObjectProtocol & IMKTextInput) -> Bool {
        keyRouter.handle(event, client: client, host: self)
    }
}
