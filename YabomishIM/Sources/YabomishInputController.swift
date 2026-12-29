#if canImport(FoundationModels)
import FoundationModels
#endif
import Cocoa
import InputMethodKit



/// Hardware keyCode → QWERTY character mapping (layout-independent)
let keyCodeToChar: [UInt16: Character] = [
    0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x",
    8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e", 15: "r",
    16: "y", 17: "t", 32: "u", 34: "i", 31: "o", 35: "p",
    38: "j", 40: "k", 37: "l", 45: "n", 46: "m",
    43: ",", 47: ".", 41: ";", 44: "/", 39: "'",
    33: "[", 30: "]",
    27: "-", 24: "=", 42: "\\", 50: "`",
]

/// Selection key keyCodes (number row: 1-9, 0)
let keyCodeToDigit: [UInt16: Character] = [
    18: "1", 19: "2", 20: "3", 21: "4", 23: "5",
    22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
]

/// Shift+key → QWERTY shifted symbol (layout-independent)
private let keyCodeToShifted: [UInt16: Character] = [
    18: "!", 19: "@", 20: "#", 21: "$", 23: "%",
    22: "^", 26: "&", 28: "*", 25: "(", 29: ")",
    27: "_", 24: "+", 33: "{", 30: "}", 42: "|",
    41: ":", 39: "\"", 43: "<", 47: ">", 44: "?",
    50: "~",
]

/// Standard Zhuyin keyboard: keyCode → Zhuyin symbol
private let keyCodeToZhuyin: [UInt16: String] = [
    // Number row: 1→ㄅ, 2→ㄉ, 5→ㄓ, 8→ㄚ, 9→ㄞ, 0→ㄢ, -→ㄦ
    18: "ㄅ", 19: "ㄉ", 23: "ㄓ", 28: "ㄚ", 25: "ㄞ", 29: "ㄢ", 27: "ㄦ",
    // Q row
    12: "ㄆ", 13: "ㄊ", 14: "ㄍ", 15: "ㄐ", 17: "ㄔ", 16: "ㄗ",
    32: "ㄧ", 34: "ㄛ", 31: "ㄟ", 35: "ㄣ",
    // A row
    0: "ㄇ", 1: "ㄋ", 2: "ㄎ", 3: "ㄑ", 5: "ㄕ", 4: "ㄘ",
    38: "ㄨ", 40: "ㄜ", 37: "ㄠ", 41: "ㄤ",
    // Z row
    6: "ㄈ", 7: "ㄌ", 8: "ㄏ", 9: "ㄒ", 11: "ㄖ", 45: "ㄙ",
    46: "ㄩ", 43: "ㄝ", 47: "ㄡ", 44: "ㄥ",
]

/// 拇指提示手別分類（QWERTY 硬體 keyCode，不依賴 layout）：
/// 左手 qwert/asdfg/zxcvb → 右手拇指按 Space；右手 yuiop/hjkl/nm → 左手拇指按 Space。
private let leftHandKeyCodes: Set<UInt16> = [12, 13, 14, 15, 17, 0, 1, 2, 3, 5, 6, 7, 8, 9, 11]
private let rightHandKeyCodes: Set<UInt16> = [16, 32, 34, 31, 35, 4, 38, 40, 45, 46, 37]

/// Tone keyCodes: 3→ˇ, 4→ˋ, 6→ˊ, 7→˙  (space = tone 1)
private let keyCodeToTone: [UInt16: String] = [
    22: "ˊ", 20: "ˇ", 21: "ˋ", 26: "˙",
]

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

    private static let freqTracker = FreqTracker()
    static weak var activeSession: YabomishInputController?
    private static var yabomishWasActive = false

    // AFM per-instance 狀態（宣告放在主 class 本體：extension 不得含 stored property）。
    // 與 engine 同為 per-client 生命週期；僅 _afmGen 保持靜態，作為跨 session 作廢計數——
    // 任一 session 的啟用／停用 bump 後，其他 session 的在途 completion 皆因 gen 不符而失效。
    var afmSessionStyle: String? = nil
    static var _afmGen = 0
    var afmPendingWork: DispatchWorkItem?
    /// 最近一次 AFM 建議（供退格至空 re-arm，不重呼模型）；30 秒過期。
    var afmLastSuggestion: String?
    var afmLastContext: String = ""
    var afmLastTime: Date = .distantPast
    /// 快取建議產生時的目標語言（英文模式／英文語境尾巴）；模式切換時防舊語言 re-arm。
    var afmLastEnglish = false
    /// AFM ghost 顯示計時器（afmDisplayTimeout 秒後自動清除；0=不清除）。
    var afmDismissWork: DispatchWorkItem?
    /// 候選窗目前顯示的是 AFM ghost（非組字候選）——任何按鍵活動即消滅；
    /// 僅 afmComplete26／afmRearmIfNeeded 顯示點設 true，dismiss／接受／新組字時清。
    var afmGhostVisible = false

    /// App 啟動後的一次性背景任務：字頻同步資料夾合併（syncFolder ↔ freq.db）。
    /// 於背景執行緒觸發，避免 FreqTracker 首次建立時的 SQLite／JSON I/O 落在主執行緒。
    static func startBackgroundTasks() {
        DispatchQueue.global(qos: .utility).async { freqTracker.deferredMerge() }
    }

    private static let inputSourceObserver: Void = {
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
    /// 文件空間(轉換後)最後送出單元——delete-back 計量用。
    /// 學習鏈留原字空間(freq 表以原字為鍵),此處必須與文件內容一致,
    /// 否則擴展區字元(俓→𠇹,UTF-16 長 1→2)退格只刪半個字。
    private var _lastOutputUnit = ""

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
        return handleWithNewEngine(event, client: client)
    }

    // MARK: - HUD Toast（模式切換／查碼提示共用流程）

    private static var modeWindow: NSPanel?
    private static var codeHintWindow: NSPanel?

    /// 提示視窗的靜態槽位：兩種提示各自獨立，互不覆蓋。
    private enum ToastSlot {
        case mode
        case codeHint
    }

    /// 垂直位置：模式提示置中；查碼提示固定在中線上方 60pt。
    private enum ToastVertical {
        case centered
        case fixedOffset(CGFloat)
    }

    /// 兩種提示僅以下外觀參數不同（對應原 showModeToast / showCodeHintToast）。
    private struct ToastStyle {
        let font: NSFont
        let horizontalPadding: CGFloat
        let minWidth: CGFloat          // 查碼提示無最小寬，填 0
        let verticalPadding: CGFloat
        let vertical: ToastVertical
        let cornerRadius: CGFloat
        let labelYOffset: CGFloat
    }

    private static func toastPanel(for slot: ToastSlot) -> NSPanel? {
        switch slot {
        case .mode: return modeWindow
        case .codeHint: return codeHintWindow
        }
    }

    private static func storeToastPanel(_ win: NSPanel?, for slot: ToastSlot) {
        switch slot {
        case .mode: modeWindow = win
        case .codeHint: codeHintWindow = win
        }
    }

    /// 依偏好組合 toast 字體：system／rounded（SF Rounded）／serif（宋體系）／heiti（黑體系）
    private func toastLabelFont(size: CGFloat) -> NSFont {
        switch YabomishPrefs.toastFontStyle {
        case "rounded":
            if let desc = NSFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor.withDesign(.rounded),
               let f = NSFont(descriptor: desc, size: size) { return f }
            return .systemFont(ofSize: size, weight: .semibold)
        case "serif":
            // 名稱是「Songti TC」（空格）；「Songti-TC」在系統上不存在會靜默回退
            return NSFont(name: "Songti TC", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case "heiti":
            return NSFont(name: "PingFang TC", size: size)
                ?? NSFont(name: "Heiti TC", size: size)
                ?? .systemFont(ofSize: size, weight: .medium)
        default:
            return .systemFont(ofSize: size, weight: .medium)
        }
    }

    /// #RRGGBB → NSColor（解析失敗回 fallback）；實作與候選窗共用 TextStyle
    private static func hexColor(_ hex: String, fallback: NSColor) -> NSColor {
        TextStyle.color(hex, fallback: fallback)
    }

    /// 建立並顯示 HUD 提示：先收起同槽位舊窗，淡出後僅在仍是同窗時清空槽位。
    private func showToast(_ text: String, style: ToastStyle, duration: Double, slot: ToastSlot) {
        Self.toastPanel(for: slot)?.orderOut(nil)
        guard let screen = NSScreen.main else { return }
        let label = OutlinedLabel(labelWithString: text)
        label.font = style.font
        let fill = Self.hexColor(YabomishPrefs.toastTextColor, fallback: .white)
        if YabomishPrefs.toastStroke {
            // 字幕式 outer 描邊：strokeWidth 傳正值（OutlinedLabel 兩段式，
            // 內部 ×2 補回外側半邊），px→% 走 TextStyle.strokePercent
            label.attributedStringValue = NSAttributedString(string: text, attributes: [
                .font: style.font,
                .foregroundColor: fill,
                .strokeColor: Self.hexColor(YabomishPrefs.toastStrokeColor, fallback: .black),
                .strokeWidth: -TextStyle.strokePercent(px: YabomishPrefs.toastStrokeWidth,
                                                       fontSize: style.font.pointSize),
            ])
        } else {
            label.textColor = fill
        }
        label.alignment = .center
        label.sizeToFit()
        let w = max(label.frame.width + style.horizontalPadding, style.minWidth)
        let h = label.frame.height + style.verticalPadding
        let y: CGFloat
        switch style.vertical {
        case .centered: y = screen.frame.midY - h/2
        case .fixedOffset(let offset): y = screen.frame.midY + offset
        }
        let rect = NSRect(x: screen.frame.midX - w/2, y: y, width: w, height: h)
        let win = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        win.level = .popUpMenu
        win.isOpaque = false
        win.backgroundColor = .clear
        win.alphaValue = YabomishPrefs.toastOpacity
        win.appearance = YabomishPrefs.resolvedAppearance
        label.frame = NSRect(x: 0, y: style.labelYOffset, width: rect.width, height: label.frame.height)
        let effects = YabomishPrefs.visualEffects
        if effects == "none" {
            // 無視覺效果：純色不透明底，無材質無玻璃
            let bg = FlatBackdropView(frame: NSRect(origin: .zero, size: rect.size))
            bg.radius = style.cornerRadius
            bg.addSubview(label)
            win.contentView = bg
        } else if effects == "full", #available(macOS 26.0, *) {
            // 完整效果：Liquid Glass——邊緣折射＋果凍質感
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: rect.size))
            glass.cornerRadius = style.cornerRadius
            let container = NSView(frame: NSRect(origin: .zero, size: rect.size))
            container.addSubview(label)
            glass.contentView = container
            win.contentView = glass
        } else {
            // 舊系統回落：hudWindow 毛玻璃
            let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
            bg.material = .hudWindow; bg.state = .active; bg.wantsLayer = true; bg.layer?.cornerRadius = style.cornerRadius
            bg.addSubview(label)
            win.contentView = bg
        }
        win.orderFront(nil)
        Self.storeToastPanel(win, for: slot)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.3; win.animator().alphaValue = 0 }) {
                win.orderOut(nil); if Self.toastPanel(for: slot) === win { Self.storeToastPanel(nil, for: slot) }
            }
        }
    }

    func showModeToast(_ text: String) {
        showToast(text, style: ToastStyle(
            font: toastLabelFont(size: YabomishPrefs.toastFontSize),
            horizontalPadding: 32, minWidth: 56, verticalPadding: 20,
            vertical: .centered, cornerRadius: 12, labelYOffset: 10
        ), duration: 0.6, slot: .mode)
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
        showToast(text, style: ToastStyle(
            font: .systemFont(ofSize: 14, weight: .regular),
            horizontalPadding: 24, minWidth: 0, verticalPadding: 12,
            vertical: .fixedOffset(60), cornerRadius: 8, labelYOffset: 4
        ), duration: duration, slot: .codeHint)
    }

    // MARK: - Candidate Panel

    override func candidates(_ sender: Any!) -> [Any]! {
        engine.currentCandidates as [Any]
    }

    // MARK: - Session

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        #if MINIMAL
        // nano 選單(variant-matrix im-menu:nano=custom):MINIMAL 設定程式+自給切換項
        // 編譯期分岔取代舊 runtime bundle-id 字串偵測——變體是編譯事實,不是字串猜測
        let prefsItem = NSMenuItem(title: "偏好設定⋯", action: #selector(openPrefs), keyEquivalent: "")
        prefsItem.target = self
        menu.addItem(prefsItem)
        menu.addItem(.separator())
        let importItem = NSMenuItem(title: "匯入字表⋯", action: #selector(importTableFromMenu), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)
        menu.addItem(.separator())
        let convItem = NSMenuItem(title: "輸出簡體中文", action: #selector(toggleOutputSimplified), keyEquivalent: "")
        convItem.target = self
        convItem.state = YabomishPrefs.outputSimplified ? .on : .off
        menu.addItem(convItem)
        let autoItem = NSMenuItem(title: "自動送字", action: #selector(toggleAutoCommit), keyEquivalent: "")
        autoItem.target = self
        autoItem.state = YabomishPrefs.autoCommit ? .on : .off
        menu.addItem(autoItem)
        menu.addItem(.separator())
        // 發現性提示:候選窗右鍵選單(字級/透明度/對齊/固定↔跟隨)雙模式通用但無任何
        // 可見入口——使用者回報「什麼都不能調」。灰階資訊項是零行為風險的導引。
        let hintItem = NSMenuItem(title: "右鍵點候選窗:字級·位置調整", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)
        #else
        let prefsItem = NSMenuItem(title: "偏好設定⋯", action: #selector(openPrefs), keyEquivalent: "")
        prefsItem.target = self
        menu.addItem(prefsItem)
        #endif
        return menu
    }

    #if MINIMAL
    @objc private func importTableFromMenu() {
        Self.promptImportCIN()
    }

    @objc private func toggleOutputSimplified() {
        YabomishPrefs.outputSimplified = !YabomishPrefs.outputSimplified
        showModeToast(YabomishPrefs.outputSimplified ? "輸出：簡體" : "輸出：繁體")
    }

    @objc private func toggleAutoCommit() {
        YabomishPrefs.autoCommit = !YabomishPrefs.autoCommit
        showModeToast(YabomishPrefs.autoCommit ? "自動送字：開" : "自動送字：關")
    }
    #endif

    @objc private func openPrefs() {
        // 依 bundle ID 選偏好程式：dev 變體開 ~/Applications/YabomishDevPrefs.app
        //（寫 dev suite），stable 開 /Applications/YabomishPrefs.app。
        // 寫錯 suite 的話 IM 的偏好快照永遠看不到（這就是「調了沒反應」）。
        // 追查「設定程式不定時自行跳出」：每次觸發都記呼叫鏈——
        // 若是 ,,P 誤觸會看到引擎 dispatch 幀；若是選單則是 IMK 幀。
        let frames = Thread.callStackSymbols.suffix(14).joined(separator: " | ")
        DebugLog.log("YabomishIM: openPrefs triggered — \(frames)")
        #if MINIMAL
        // nano 設定程式:MINIMAL 編譯變體+wrapper 以 -prefsSuite 指向 nano suite。
        // 使用者層安裝(與 dev 同模式),不存在則提示先跑 yabomish.sh。
        let appPath = NSHomeDirectory() + "/Applications/YabomishNanoPrefs.app"
        #else
        // nano 必然是 MINIMAL 編譯——非 MINIMAL binary 不可能是 nano,無需 runtime 判斷
        let isDev = (Bundle.main.bundleIdentifier ?? "").contains("Dev")
        let appPath = isDev
            ? NSHomeDirectory() + "/Applications/YabomishDevPrefs.app"
            : "/Applications/YabomishPrefs.app"
        #endif
        guard FileManager.default.fileExists(atPath: appPath) else {
            let a = NSAlert()
            a.messageText = "找不到設定程式"
            a.informativeText = "請執行 yabomish.sh 安裝 \((appPath as NSString).lastPathComponent)。"
            a.runModal()
            return
        }
        // 從輸入法（背景 LSUIElement 行程）啟動 App，NSWorkspace.openApplication
        // 在某些 App（如 Ghostty）下無法前景化。改用 `open` 指令走
        // LaunchServices，可靠地觸發 applicationShouldHandleReopen →
        // NSApp.activate(ignoringOtherApps: true)。
        let proc = Process()
        proc.launchPath = "/usr/bin/open"
        proc.arguments = [appPath]
        try? proc.run()
    }

    /// engine `,,P` → 與選單「偏好設定⋯」共用 openPrefs() 的 dev/stable 判斷。
    func engineDidOpenPrefs() { openPrefs() }

    /// InputModeID（同時是該 mode 的 TISInputSourceID），與
    /// Info.plist 的 ComponentInputModeDict/tsInputModeListKey 對應；
    /// 切換透過 kTextServiceInputModePropertyTag 通知系統目前模式。
    /// 注意：menu bar 圖示代表整體 Input Source，不會因此切換（issue #50）。
    private static let inputModeIDChinese = Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM"
    private static let inputModeIDEnglish = (Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM") + ".English"

    /// 依引擎目前的中/英狀態設定系統 input mode（只同步系統輸入模式狀態，
    /// 不改變 menu bar 圖示；中英提示由中央 HUD 負責，issue #50）。
    /// engine 是 per-client（controller 實例），此 property 亦 per-client。
    func applyInputModeIcon(client: NSObjectProtocol & IMKTextInput) {
        let modeID = engine.isEnglishMode ? Self.inputModeIDEnglish : Self.inputModeIDChinese
        DebugLog.log("YabomishIM: applyInputModeIcon -> \(modeID) client=\(type(of: client))")
        lastPushedModeID = modeID
        super.setValue(modeID, forTag: kTextServiceInputModePropertyTag, client: client)
        DebugLog.log("YabomishIM: applyInputModeIcon done")
    }

    private static var lastAppliedKeyboardLayout: String?

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        _ = Self.inputSourceObserver
        let targetLayout = "com.apple.keylayout.ABC"
        activationModeWindow = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.activationModeWindow = false
        }
        if let client = sender as? (NSObjectProtocol & IMKTextInput) {
            client.overrideKeyboard(withKeyboardNamed: targetLayout)
            resolveInputModeOnActivation(client: client)
            // 啟用當下呼叫 overrideKeyboard 經常被 IMK 忽略（尤其 Globe/Fn 切過來）；
            // 延遲重送一次，確保鍵盤佈局真的換成 ABC 而非沿用前一個來源（如 AZERTY）。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak client] in
                client?.overrideKeyboard(withKeyboardNamed: targetLayout)
            }
        }
        syncCapsLockCaseState()
        if Self.cinTable.isEmpty && !CINImportCoordinator.hasPromptedImport {
            CINImportCoordinator.hasPromptedImport = true
            #if MINIMAL
            panel.showGuide("尚未匯入字表 — 輸入法選單 → 匯入字表⋯")
            #else
            panel.showGuide("尚未匯入字表 — 右鍵狀態列圖示 → 偏好設定 → 匯入字表")
            #endif
            DispatchQueue.main.async { Self.promptImportCIN() }
        }
        let fromOtherIM = !Self.yabomishWasActive
        Self.yabomishWasActive = true
        if fromOtherIM {
            DispatchQueue.global(qos: .userInitiated).async {
                #if !MINIMAL
                // nano 無語料(離線承諾)——warmup 整組剔除,不付載入成本
                _ = WikiCorpus.shared
                _ = BigramSuggest.shared
                // variant-matrix zhuyin-input: nano 無注音/拼音/同音字,不付三份 JSON 解析成本。
                ZhuyinLookup.shared.preheat()
                #endif
                _ = Self.cinTable.shortestCodesTable
            }
        }
        Self.activeSession = self
        translationGeneration += 1
        ocrGeneration += 1
        // 新 session 啟用：bump 靜態 gen 作廢其他 session 的在途 AFM，並清本實例快取
        // （re-arm 建議不得跨 app 存活到下一個 session）。
        invalidateAFMSession()
        panel.onCandidateSelected = { [weak self] text in
            guard let self else { return }
            if self.engine.isEnglishMode, !self.engCandidates.isEmpty,
               let client = self.engineClient ?? self.client() {
                self.selectEnglishCandidate(text, client: client)
                return
            }
            let idx = self.candidateIndex(of: text)
            self.engine.selectCandidate(at: idx)
        }
        // Reset engine state for new session
        engine.handleEscape()
        engine.clearCandidates()
        resetEnglishSuggestState()
        // 語境列握手（Prefs app → IM）：ContextBar 套用語境時先寫暫態鍵
        // "pendingInputMode" 再廣播 prefsChanged，refreshSnapshot() 已把該鍵
        // 讀走（讀後即移除）；於此消費（讀後即清），比照 ,,X<code> 套用輸入模式。
        // 點語境 chip 必先使 Prefs app 取得焦點（本 session 已 deactivate），
        // 故暫態值的消費點即下次 activateServer。
        #if !MINIMAL
        // variant-matrix input-modes-7: 語境列握手消費點亦屬模式切換家族,nano 編譯期剔除。
        if let mode = YabomishPrefs.pendingInputMode {
            YabomishPrefs.pendingInputMode = nil
            engine.switchToMode(mode)
        }
        #endif
        ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode, sourceSelected: true)
        if fromOtherIM {
            showModeHint(engine.currentModeLabel)
        }
        if CINImportCoordinator.showFirstUseTip {
            CINImportCoordinator.showFirstUseTip = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.showModeToast("空白鍵送字 ｜ \(self?.toggleKeyDisplay ?? "Shift") 切英文 ｜ ,,H 說明")
            }
        }
        #if !MINIMAL
        // 網路版（dl）安裝：首次啟用自動下載語料。完成後即時重載，不需重啟輸入法。
        // 失敗時靜默（僅記錄），下次啟用自動重試；離線時打字／查碼不受影響。
        if DataDownloader.needsDownload && !DataDownloader.isInBackoff && !DataDownloader.isDownloadInProgress {
            showModeToast("下載聯想語料中…")
            DataDownloader.ensureData { [weak self] ok in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    guard ok else {
                        DebugLog.log("YabomishIM: 語料尚未下載，聯想/重排功能停用")
                        return
                    }
                    self.engine.reloadSuggestionCorpus()
                    self.showModeToast("聯想語料就緒")
                }
            }
        }
        #endif
    }

    /// 系統經此交付 input mode。來源有三,必須分級（log 實證 activation 推送後
    /// 系統還會再交付,三者行為不可混同）：
    /// 1. 推送回聲（值==lastPushedModeID）→ 純噪音,不採用不記憶。
    /// 2. 啟用窗口內的系統狀態交付 → 非使用者意圖:reset 政策無視(政策優先,
    ///    否則強制的模式會被交付翻回、政策形同虛設);remember 且記憶已命中
    ///    同樣無視(記憶優先);remember 無記憶時採用但不記憶。
    /// 3. 穩態下的變更 → 使用者選單明示:採用並寫入 per-app 記憶。
    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag {
            DebugLog.log("YabomishIM: setValue inputMode <- \(String(describing: value))")
            if let modeID = value as? String {
                let isEcho = (modeID == lastPushedModeID)
                if isEcho {
                    DebugLog.log("YabomishIM: inputMode 交付為推送回聲,略過")
                } else if activationModeWindow {
                    let policy = YabomishPrefs.inputModePolicy
                    if policy != "remember" {
                        DebugLog.log("YabomishIM: 啟用交付 \(modeID) 被 \(policy) 政策覆蓋,不採用")
                    } else if activationMemoryHit {
                        DebugLog.log("YabomishIM: 啟用交付 \(modeID) 不敵 per-app 記憶,不採用")
                    } else {
                        resetEnglishSuggest(client: sender as? (NSObjectProtocol & IMKTextInput))
                        engine.setEnglishMode(modeID == Self.inputModeIDEnglish)
                    }
                } else {
                    let targetEnglish = modeID == Self.inputModeIDEnglish
                    transitionEnglishMode(to: targetEnglish,
                                          client: sender as? (NSObjectProtocol & IMKTextInput))
                    if let client = sender as? (NSObjectProtocol & IMKTextInput),
                       let bid = client.bundleIdentifier() {
                        YabomishPrefs.recordEnglishMode(bundleID: bid, english: targetEnglish)
                    }
                }
            }
            syncCapsLockCaseState()
            ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode)
        }
        super.setValue(value, forTag: tag, client: sender)
    }

    /// 收編期間旗標：exitZhuyin/exitPinyinMode、handleEscape 會經 delegate 觸發
    /// engineDidShowToast，而此時 IM 已停用、焦點常已移到新 app，toast 會彈在
    /// 錯的畫面上；收編期間於 engineDidShowToast 靜音。
    private var isDeactivating = false

    /// 啟用窗口：activateServer 起 0.5s 內的 inputMode 交付視為系統狀態交付,
    /// 非使用者選單意圖——setValue 依此分級（詳該處註）。
    private var activationModeWindow = false
    /// 本次啟用解析是否命中 per-app 記憶（remember 政策的交付分級用）。
    private var activationMemoryHit = false
    /// 最近一次推送給系統的 mode——交付值相同即推送回聲,純噪音。
    private var lastPushedModeID: String?

    override func deactivateServer(_ sender: Any!) {
        isDeactivating = true
        defer { isDeactivating = false }
        guard Self.activeSession === self else {
            // 過期 session：共享面板與 activeSession 一概不碰（引擎狀態由
            // 下次 activateServer 重置），但仍要清掉自己 client 殘留的組字
            // 底線，否則原 app 畫面留著未確認的底線組字。
            if let client = sender as? (NSObjectProtocol & IMKTextInput),
               !engine.composing.isEmpty || !engPrefix.isEmpty {
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
            // 過期 session 同樣清本實例 AFM（不 bump gen：遲到的 deactivate 不得誤殺
            // 新 session 在途 completion；本 session 結果由 activeSession 守衛擋下）。
            invalidateAFMSession(bumpGen: false)
            resetEnglishSuggestState()
            super.deactivateServer(sender)
            return
        }
        if let client = sender as? (NSObjectProtocol & IMKTextInput) {
            if engine.isZhuyinMode || engine.isPinyinMode {
                if engine.isZhuyinMode { engine.exitZhuyinMode() }
                if engine.isPinyinMode { engine.exitPinyinMode() }
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            } else if !engine.composing.isEmpty || !engPrefix.isEmpty {
                // 切換視窗／輸入法時丟棄組字（多數 IM 慣例：未確認的字不代送）。
                // 舊行為有候選時以空白鍵代送第一候選，使用者切個視窗字就憑空落底文。
                engine.handleEscape()
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
        }
        invalidateAFMSession()  // AFM 跨 session 清理：bump gen 作廢在途工作、清本實例快取與會話語境（不落盤）
        #if !MINIMAL
        llmGeneration += 1   // 切 app → 丟棄進行中的 LLM 結果
        #endif
        translationGeneration += 1
        ocrGeneration += 1
        resetEnglishSuggestState()
        panel.avoidanceCaretRect = nil  // 插入點矩形是 session 物件——跨 session 留存會讓下次迴避拿他 app 的座標誤判
        panel.hide()
        Self.freqTracker.flushAll()
        Self.activeSession = nil
        ModeIndicatorController.shared.sessionEnded()
        super.deactivateServer(sender)
    }

    // MARK: - CIN Import (delegates to CINImportCoordinator)

    static func promptImportCIN() { CINImportCoordinator.promptImportCIN() }
    static func reloadTable() { CINImportCoordinator.reloadTable() }
    static func importCIN(from url: URL, attachedTo window: NSWindow?) {
        CINImportCoordinator.importCIN(from: url, attachedTo: window)
    }
    static func importCIN(attachedTo window: NSWindow? = nil) {
        CINImportCoordinator.importCIN(attachedTo: window)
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

    /// 最後一碼的左右手別（拇指提示用）；非字母鍵或 pref 關閉時為 nil。
    /// 候選窗 show 時才把 side 餵給 CandidatePanel.thumbHintSide。
    private static var _lastKeyHandKey = 0
    private var lastKeyHand: CandidatePanel.ThumbSide? {
        get { (objc_getAssociatedObject(self, &Self._lastKeyHandKey) as? AssocThumbSide)?.v }
        set { objc_setAssociatedObject(self, &Self._lastKeyHandKey, newValue.map { AssocThumbSide($0) }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
    private final class AssocThumbSide {
        let v: CandidatePanel.ThumbSide
        init(_ v: CandidatePanel.ThumbSide) { self.v = v }
    }

    /// 依 keyCode 更新最後一碼手別：左手區 → .right（右手拇指）、
    /// 右手區 → .left（左手拇指）；其餘實體鍵（標點）→ nil。
    /// CIN/注音/拼音共用；聲調鍵、數字選字等不經過此處，保留前一次手別。
    private func updateLastKeyHand(_ keyCode: UInt16) {
        lastKeyHand = leftHandKeyCodes.contains(keyCode) ? .right
                    : rightHandKeyCodes.contains(keyCode) ? .left : nil
    }

    func handleWithNewEngine(_ event: NSEvent, client: NSObjectProtocol & IMKTextInput) -> Bool {
        engineClient = client
        ModeIndicatorController.shared.noteActivity()

        // AFM ghost 跳掉（使用者決策 0.5.3）：任何按鍵活動——字母、shift、數字皆然——
        // 先消滅 ghost 再走正常流程。數字鍵因此回歸內容本義（候選已清、無可選），
        // 不再劫持「打完字接著打 345」為接受；ghost 的接受路徑僅餘滑鼠點。
        // 僅消視覺與計時，不動 afmLastXxx 快取——退格 re-arm 的恢復設計保留。
        if afmGhostVisible { dismissAFMGhost() }

        if event.type == .flagsChanged {
            DebugLog.log("YabomishIM: flagsChanged key=\(event.keyCode) shift=\(event.modifierFlags.contains(.shift)) caps=\(event.modifierFlags.contains(.capsLock)) lastDown=\(newEngineLastShiftDown)")
            return handleNewEngineFlagsChanged(event)
        }

        let keyCode = event.keyCode
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            return false
        }

        // English mode
        if engine.isEnglishMode {
            if flags.contains(.shift) { newEngineShiftUsed = true }
            // capsLockToggles 時 .capsLock flag 是切換鍵的殘留狀態、無大寫語意，遮罩為 false
            let wantShift = flags.contains(.shift) != (capsLockToggles ? false : flags.contains(.capsLock))
            // 英文字典聯想（iOS 版移植）：字母攔截成 marked 組字、候選窗顯示補全；
            // 安全輸入期間不聯想——密碼不進字典/trie 比對（與 iOS inPasswordField 一致）
            if YabomishPrefs.englishSuggest, !IsSecureEventInputEnabled() {
                return handleEnglishSuggest(keyCode: keyCode, wantShift: wantShift, client: client)
            }
            if !engPrefix.isEmpty { resetEnglishSuggest(client: client) }
            if wantShift, let sh = keyCodeToShifted[keyCode] {
                client.insertText(String(sh), replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM(String(sh))
                return true
            }
            if let ch = keyCodeToChar[keyCode] ?? keyCodeToDigit[keyCode] {
                var s = String(ch)
                if wantShift { s = s.uppercased() }
                client.insertText(s, replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM(s)
                return true
            }
            return false
        }

        // Shift held: temporary English / wildcard / full-width space
        if flags.contains(.shift) && !flags.contains(.command) && !flags.contains(.control) && !flags.contains(.option) {
            newEngineShiftUsed = true
            // 萬用碼先於數字分支：組字中 Shift+8 一律萬用碼（不受 shiftDigitOutput 偏好影響）。
            // 原本數字分支在前，會把 Shift+8 攔成「送出第一候選＋插入字面 8」，萬用碼幾乎不可達。
            if keyCode == 28 && !engine.composing.isEmpty {
                engine.handleWildcard()
                return true
            }
            // Shift+digit while candidates showing: symbol (default) or digit per pref
            if let digit = keyCodeToDigit[keyCode], !engine.currentCandidates.isEmpty {
                if !engine.composing.isEmpty {
                    commitOrEscapeComposing()
                } else {
                    engine.clearCandidates()
                    panel.hide()
                }
                let out = YabomishPrefs.shiftDigitOutput == "digit"
                    ? String(digit)
                    : String(keyCodeToShifted[keyCode] ?? digit)
                client.insertText(out, replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM(out)
                return true
            }
            if keyCode == 49 {
                commitOrEscapeComposing()
                client.insertText("\u{3000}", replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM("\u{3000}")
                return true
            }
            commitOrEscapeComposing()
            if let ch = keyCodeToChar[keyCode], ch.isLetter {
                let s = (!capsLockToggles && flags.contains(.capsLock)) ? String(ch).uppercased() : String(ch)
                client.insertText(s, replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM(s)
                return true
            }
            if let sh = keyCodeToShifted[keyCode] {
                client.insertText(String(sh), replacementRange: notFoundRange)
                engine.recordExternalCommitForAFM(String(sh))
                return true
            }
            return false
        }

        // Zhuyin mode
        if engine.isZhuyinMode {
            return handleNewEngineZhuyin(keyCode, client: client)
        }

        // Pinyin mode
        if engine.isPinyinMode {
            return handleNewEnginePinyin(keyCode, client: client)
        }

        // Special keys
        switch keyCode {
        case 49: // Space
            if engine.composing.isEmpty {
                // 純聯想顯示（組字已空）：空白鍵輸出空白，並比照 Enter 收掉提示
                if !engine.currentCandidates.isEmpty {
                    engine.clearCandidates()
                    panel.hide()
                }
                return false
            }
            engine.handleSpace()
            return true
        case 51: // Backspace
            if engine.composing.isEmpty { return false }
            engine.handleBackspace()
            return true
        case 53: // Escape
            if engine.composing.isEmpty {
                // Exit special modes (same-sound, zhuyin, pinyin) even when composing is empty
                if engine.isInSpecialMode {
                    engine.handleEscape()
                    return true
                }
                if !engine.currentCandidates.isEmpty || panel.isVisible_ {
                    engine.clearCandidates()
                    panel.hide()
                    return true
                }
                return false
            }
            engine.handleEscape()
            return true
        case 36: // Enter
            if engine.composing.isEmpty && engine.currentCandidates.isEmpty { return false }
            if engine.composing.isEmpty && !engine.currentCandidates.isEmpty {
                // 純聯想顯示（組字已空）：Enter 不代選第一個聯想詞 —
                // 收掉提示、把換行原樣還給 app。選詞請用數字鍵或空白鍵以外的
                // 導航＋選取；Escape 亦可收掉提示
                engine.clearCandidates()
                panel.hide()
                return false
            }
            engine.handleEnter()
            return true
        default: break
        }

        // Arrow keys
        if panel.isVisible_ && (keyCode >= 123 && keyCode <= 126) {
            // 組字已空(打完字):候選空、或「方向鍵瀏覽聯想」關閉時,
            // 方向鍵穿透給 app(試算表/編輯器移游標),候選窗一併消掉。
            // 數字鍵選字與滑鼠點選不受影響;組字中導航不變。
            if engine.composing.isEmpty {
                if engine.currentCandidates.isEmpty || !YabomishPrefs.arrowNavigateSuggest {
                    engine.clearCandidates()
                    panel.hide()
                    return false
                }
            }
            if navigateCandidates(keyCode) { return true }
        }

        // Tab, PageDown, PageUp
        if keyCode == 48 && panel.isVisible_ { panel.pageDown(); return true }
        if keyCode == 121 && panel.isVisible_ { panel.pageDown(); return true }
        if keyCode == 116 && panel.isVisible_ { panel.pageUp(); return true }


        // VRSF quick-select
        if let ch = keyCodeToChar[keyCode], engine.handleVRSF(String(ch)) {
            return true
        }

        // Digit keys — select candidate (composing or suggestion mode)
        if !engine.currentCandidates.isEmpty, let digit = keyCodeToDigit[keyCode] {
            if let selected = panel.selectByKey(digit) {
                let idx = candidateIndex(of: selected)
                engine.selectCandidate(at: idx)
                return true
            }
        }

        // Non-CIN punctuation passthrough: - = \ ` ' ; /
        let passthroughKeyCodes: Set<UInt16> = [27, 24, 42, 50, 39, 41, 44]
        if passthroughKeyCodes.contains(keyCode) {
            commitOrEscapeComposing()
            if let sh = keyCodeToShifted[keyCode], flags.contains(.shift) {
                client.insertText(String(sh), replacementRange: notFoundRange)
            } else if let ch = keyCodeToChar[keyCode] {
                client.insertText(String(ch), replacementRange: notFoundRange)
            }
            return true
        }

        // Letter/punctuation keys
        if let ch = keyCodeToChar[keyCode] {
            updateLastKeyHand(keyCode)
            engine.handleLetter(String(ch))
            return true
        }

        // Digits when idle (no composing AND no candidates)
        if engine.composing.isEmpty && engine.currentCandidates.isEmpty, let digit = keyCodeToDigit[keyCode] {
            client.insertText(String(digit), replacementRange: notFoundRange)
            return true
        }

        return !engine.composing.isEmpty
    }

    // MARK: - New Engine Helpers

    var notFoundRange: NSRange {
        NSRange(location: NSNotFound, length: NSNotFound)
    }

    /// 於目前候選中查找指定文字的索引；找不到時回退 0（沿用原行為）。
    private func candidateIndex(of text: String) -> Int {
        engine.currentCandidates.firstIndex(of: text) ?? 0
    }

    /// 直出按鍵前清場：有組字內容時，有候選以空白送出首選，否則跳離組字。
    private func commitOrEscapeComposing() {
        if !engine.composing.isEmpty {
            if !engine.currentCandidates.isEmpty { engine.handleSpace() }
            else { engine.handleEscape() }
        }
    }

    // MARK: - 啟用時模式解析（inputModePolicy 四檔）

    /// 啟用時依 inputModePolicy 決定目標模式再推送；取代舊版無條件盲推
    /// （fresh controller 引擎初始中文,盲推會在系統交付前洗掉使用者的選單 English 選擇）。
    /// remember：per-app 記憶表是唯一事實來源,【每次】啟用都按 bundle-id 重查——
    /// 不依賴 controller 實例留存（macOS 對實例生命週期無保證：重建/共用皆可能,
    /// 舊版「引擎態即記憶」在實例未留存時永遠讀不到回程中文記憶,英文持續侵權）。
    /// 無記憶時：系統現行 mode(valueForTag 可讀時) → 回落中文。
    /// reset 兩檔：強制。global(#31)：全域鍵最後切換者贏,無記錄落中文。
    private func resolveInputModeOnActivation(client: NSObjectProtocol & IMKTextInput) {
        let policy = YabomishPrefs.inputModePolicy
        let targetEnglish: Bool
        activationMemoryHit = false
        switch policy {
        case "resetEnglish":
            targetEnglish = true
        case "resetChinese":
            targetEnglish = false
        case "global":
            // 全域共用(issue #31):最後切換者贏。鍵無記錄時落中文,與新機行為一致。
            targetEnglish = YabomishPrefs.readGlobalEnglishMode()
        default: // remember
            if let bid = client.bundleIdentifier(),
               let remembered = YabomishPrefs.rememberedEnglishMode(bundleID: bid) {
                targetEnglish = remembered
                activationMemoryHit = true
                DebugLog.log("YabomishIM: 模式記憶命中 \(bid) english=\(remembered)")
            } else if let systemEnglish = readSystemInputModeEnglish(client: client) {
                targetEnglish = systemEnglish
            } else {
                targetEnglish = false
            }
        }
        if engine.isEnglishMode != targetEnglish {
            engine.setEnglishMode(targetEnglish)
        }
        applyInputModeIcon(client: client)
    }

    /// 讀系統現行 input mode（valueForTag 是 setValue 的對稱讀取器;可讀性未文件化,
    /// 讀到非預期型別或 nil 一律回 nil 走回落,不影響主線）。
    private func readSystemInputModeEnglish(client: NSObjectProtocol & IMKTextInput) -> Bool? {
        guard let modeID = value(forTag: kTextServiceInputModePropertyTag, client: client) as? String else {
            return nil
        }
        return modeID == Self.inputModeIDEnglish
    }

    private func handleNewEngineFlagsChanged(_ event: NSEvent) -> Bool {
        // Caps Lock（keyCode 57，kVK_CapsLock）：每次實體按壓產生一個
        // flagsChanged，.capsLock flag 為 toggle 後的新狀態。
        // 消費事件無法阻止系統鎖定（狀態在派發前已翻轉），因此：
        //   IOHID 可用（正常）→ 只在 →ON 轉換觸發切換，切完 forceOff 把鎖定
        //     壓回 off；force-off 產生的 flag=false 回聲被同一閘門濾掉。
        //     若使用者在別處留下 latched ON，進來的第一下（→OFF）只清鎖不
        //     觸發——再按即正常。
        //   IOHID 不可用 → 退回每按壓切一次（無 force-off 就無回聲）；
        //     殘留狀態由 capsLockToggles 遮罩擋住打字行為。
        if capsLockToggles && event.keyCode == 57 {
            if CapsLockControl.available {
                if event.modifierFlags.contains(.capsLock) {
                    toggleEnglishModeAndIcon()
                    CapsLockControl.forceOff()
                }
            } else {
                toggleEnglishModeAndIcon()
            }
            // forceOff 的狀態不會再走下面非切換鍵路徑；這裡校準，避免之後改回 shift/none 時快取殘留 ON。
            syncCapsLockCaseState()
            return true
        }
        // 英文模式、Caps Lock 作為 uppercase 時：狀態變化顯示 abc／ABC。
        // Shift 暫時大寫與 capsLockToggles 的中英切換不提示；不消費事件。
        if event.keyCode == 57 {
            let capsOn = event.modifierFlags.contains(.capsLock)
            let previous = newEngineLastCapsLockOn
            newEngineLastCapsLockOn = capsOn
            if EnglishCaseHint.shouldEmit(previousCapsLockOn: previous, capsLockOn: capsOn,
                                          isEnglishMode: engine.isEnglishMode,
                                          capsLockToggles: capsLockToggles) {
                showModeHint(EnglishCaseHint.label(capsLockOn: capsOn))
            }
        }
        let shiftDown = event.modifierFlags.contains(.shift)
        guard shiftToggles else { return false }
        if shiftDown {
            newEngineLastShiftDown = event.timestamp
            newEngineShiftUsed = false
        } else if newEngineLastShiftDown > 0 {
            if event.timestamp - newEngineLastShiftDown < 0.3 && !newEngineShiftUsed {
                toggleEnglishModeAndIcon()
            }
            newEngineLastShiftDown = 0
        }
        return false
    }

    private func handleNewEngineZhuyin(_ keyCode: UInt16, client: NSObjectProtocol & IMKTextInput) -> Bool {
        if keyCode == 53 { // Escape
            if !engine.currentCandidates.isEmpty || !engine.composing.isEmpty {
                engine.handleEscape()
            } else {
                engine.exitZhuyinMode()
            }
            return true
        }
        if keyCode == 51 { engine.handleBackspace(); return true }

        // Candidates showing: selection/navigation
        if !engine.currentCandidates.isEmpty {
            // 純聯想態＋方向鍵瀏覽關閉:方向鍵穿透給 app(見主流路同段註)
            if (123...126).contains(Int(keyCode)), engine.composing.isEmpty,
               !YabomishPrefs.arrowNavigateSuggest {
                engine.clearCandidates()
                panel.hide()
                return false
            }
            if let digit = keyCodeToDigit[keyCode], let selected = panel.selectByKey(digit) {
                let idx = candidateIndex(of: selected)
                engine.selectCandidate(at: idx)
                return true
            }
            if keyCode == 49 { panel.pageDown(); return true }
            if navigateCandidates(keyCode) { return true }
            if keyCode == 48 { panel.pageDown(); return true }
            if keyCode == 36 {
                // 無反白（純聯想顯示＋預選關閉）時 Enter 不代選，換行還給 app
                if let sel = panel.selectedCandidate() {
                    let idx = candidateIndex(of: sel)
                    engine.selectCandidate(at: idx)
                } else {
                    engine.clearCandidates()
                    panel.hide()
                    return false
                }
                return true
            }
            return true
        }

        // Tone keys
        if let tone = keyCodeToTone[keyCode] {
            engine.handleZhuyinTone(tone)
            return true
        }
        if keyCode == 49 { engine.handleZhuyinSpace(); return true }

        // Zhuyin symbol
        if let zy = keyCodeToZhuyin[keyCode] {
            updateLastKeyHand(keyCode)
            engine.handleZhuyinSymbol(zy)
            return true
        }

        return true
    }

    private func handleNewEnginePinyin(_ keyCode: UInt16, client: NSObjectProtocol & IMKTextInput) -> Bool {
        if keyCode == 53 { engine.handlePinyinEscape(); return true }
        if keyCode == 51 { engine.handlePinyinBackspace(); return true }

        // Candidates showing: selection/navigation
        if !engine.currentCandidates.isEmpty {
            // 純聯想態＋方向鍵瀏覽關閉:方向鍵穿透給 app(見主流路同段註)
            if (123...126).contains(Int(keyCode)), engine.composing.isEmpty,
               !YabomishPrefs.arrowNavigateSuggest {
                engine.clearCandidates()
                panel.hide()
                return false
            }
            if let digit = keyCodeToDigit[keyCode], let selected = panel.selectByKey(digit) {
                let idx = candidateIndex(of: selected)
                engine.selectPinyinCandidate(at: idx)
                return true
            }
            if keyCode == 49 { panel.pageDown(); return true }
            if navigateCandidates(keyCode) { return true }
            if keyCode == 48 { panel.pageDown(); return true }
            if keyCode == 36 {
                // 無反白（純聯想顯示＋預選關閉）時 Enter 不代選，換行還給 app
                if let sel = panel.selectedCandidate() {
                    let idx = candidateIndex(of: sel)
                    engine.selectPinyinCandidate(at: idx)
                } else {
                    engine.clearCandidates()
                    panel.hide()
                    return false
                }
                return true
            }
            return true
        }

        // Digit 1-5 = tone
        if let digit = keyCodeToDigit[keyCode], let d = digit.wholeNumberValue, (1...5).contains(d) {
            engine.handlePinyinTone(d)
            return true
        }
        if keyCode == 49 { engine.handlePinyinSpace(); return true }

        // Letter keys
        if let ch = keyCodeToChar[keyCode], ch.isLetter {
            updateLastKeyHand(keyCode)
            engine.handlePinyinLetter(String(ch))
            return true
        }

        return true
    }
}

// MARK: - InputEngineDelegate

extension YabomishInputController: InputEngineDelegate {

    func engineDidUpdateComposing(_ text: String) {
        guard let client = engineClient else { return }
        // 組字字碼大小寫只套用在顯示（engine.composing 維持原樣查表）；英文組字不經此路徑。
        let display = ComposingCodeDisplay.display(text, pref: YabomishPrefs.composingCodeCase)
        let attrs: [NSAttributedString.Key: Any] = [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .foregroundColor: NSColor.textColor
        ]
        let marked = NSAttributedString(string: display, attributes: attrs)
        // IMK offset 以 UTF-16 code unit 計算，非 text.count（Character 數）
        client.setMarkedText(marked, selectionRange: NSRange(location: display.utf16.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
    }

    func engineDidUpdateCandidates(_ candidates: [String]) {
        guard let client = engineClient else { return }
        if candidates.isEmpty {
            panel.hide()
        } else {
            showNewEngineCandidatePanel(client: client)
        }
    }

    func engineDidCommit(_ text: String) {
        // 任何 commit(含滑鼠點選 AFM ghost)即消費/取代 ghost——清旗標,
        // 避免殘留 true 讓下次按鍵多跑一次無謂的 dismissAFMGhost。
        afmGhostVisible = false
        guard let client = engineClient else { return }
        let range = client.markedRange()
        let output = text.replacingOccurrences(of: "\\n", with: "\n")
        if !output.isEmpty { _lastOutputUnit = String(output.suffix(1)) }
        if output.utf16.count > range.length && range.length > 0 {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: range)
            client.insertText(output, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        } else {
            client.insertText(output, replacementRange: range)
        }
    }

    func engineDidCommitPair(_ left: String, _ right: String) {
        guard let client = engineClient else { return }
        let range = client.markedRange()
        client.insertText(left + right, replacementRange: range)
        // 游標經 setMarkedText 回退到 right 之前——退格刪的是 left 末字,計量記 left
        if !left.isEmpty { _lastOutputUnit = String(left.suffix(1)) }
        let sel = client.selectedRange()
        if sel.location != NSNotFound && sel.location > 0 {
            // sel.location 為 UTF-16 offset，回退量須以 UTF-16 計算
            client.setMarkedText("", selectionRange: NSRange(location: sel.location - right.utf16.count, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        }
    }

    func engineDidClearComposing() {
        guard let client = engineClient else { return }
        client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        panel.hide()
    }

    /// `,,RP`：固定窗歸位中央——對齊/偏移重置為預設並立即重排。
    /// 重排走偏好寫回後的 repositionFixedNow;游標模式下重置照樣生效但無立即視覺。
    func engineDidRepositionPanel() {
        YabomishPrefs.fixedAlignment = "center"
        YabomishPrefs.fixedYOffset = 8.0
        panel.repositionFixedNow()
    }

    func engineDidShowModeHint(_ text: String) {
        // 模式切換／特殊模式進出：受「模式提示」總開關控制（與切入提示、Caps 大小寫共用）。
        showModeHint(text)
    }

    func engineDidShowToast(_ text: String) {
        // 收編期間（deactivateServer）退出模式流程會觸發 toast，此時焦點已
        // 不在原 client，靜音避免彈到別的 app 畫面上。指令回饋不受模式提示開關影響。
        guard !isDeactivating else { return }
        showModeToast(text)
    }

    func engineDidShowCodeHint(_ text: String, duration: Double) {
        showCodeHintToast(text, duration: duration)
    }

    func engineDidDeleteBack() {
        afmRearmIfNeeded()
        guard let client = engineClient else { return }
        let sel = client.selectedRange()
        // 刪除單位以最後送出字的 UTF-16 長度計算，避免刪除代理對（emoji 等）的一半
        let unit = max(1, _lastOutputUnit.utf16.count)
        if sel.location != NSNotFound && sel.location >= unit {
            client.insertText("", replacementRange: NSRange(location: sel.location - unit, length: unit))
        }
    }

    /// CGRequestPostEventAccess 每個 process 只請求一次，避免每次 ,,V 都彈權限視窗。
    private static var didRequestPostEventAccess = false

    /// 直接透過 IMK client 插入文字（PostEvent 未授權時的 fallback）。
    /// 與 engineDidCommit 相同的 marked range 處理；`\n` 還原成真換行。
    /// 回傳 false 表示目前沒有 active client。
    @discardableResult
    func insertViaClient(_ text: String) -> Bool {
        guard let client = engineClient else { return false }
        let output = text.replacingOccurrences(of: "\\n", with: "\n")
        let range = client.markedRange()
        if output.utf16.count > range.length && range.length > 0 {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: range)
            client.insertText(output, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        } else {
            client.insertText(output, replacementRange: range)
        }
        if !output.isEmpty { _lastOutputUnit = String(output.suffix(1)) }
        return true
    }

    func engineDidPasteText(_ text: String) {
        // 合成 Cmd+V 需要 PostEvent（輔助使用）權限。TCC 未授權——或授權綁在舊版
        // ad-hoc cdhash 上、重裝後失效——時 CGEvent.post 會被靜默丟棄，,,V/VT/VS/VA
        // 看起來完全沒反應。沒有權限就改用 IMK client 直接插入，並一次性請求權限。
        if !CGPreflightPostEventAccess() {
            DebugLog.log("paste: PostEvent 未授權，fallback client.insertText")
            guard insertViaClient(text) else { return }
            if !Self.didRequestPostEventAccess {
                Self.didRequestPostEventAccess = true
                DispatchQueue.main.async { _ = CGRequestPostEventAccess() }
            }
            return
        }
        // Replace clipboard with processed text, then simulate Cmd+V
        // This preserves newlines better than insertText through IMK
        let pb = NSPasteboard.general
        // 覆蓋剪貼簿前先保存使用者原內容：逐 pasteboard item 記下所有型別的
        // 資料；原剪貼簿為空時 savedItems 為空陣列，稍後還原為空。
        var savedItems: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pb.pasteboardItems ?? [] {
            var data: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                // 跳過 promise 型別：data(forType:) 會同步向來源 app 索取資料，
                // 在打字熱路徑上可能卡頓，且還原後亦無法真正復原該能力
                if type.rawValue.contains("promised-") { continue }
                if let d = item.data(forType: type) { data[type] = d }
            }
            savedItems.append(data)
        }
        pb.clearContents()
        pb.setString(text, forType: .string)
        let ourChangeCount = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let src = CGEventSource(stateID: .hidSystemState)
            let vDown = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true)
            let vUp = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
            vDown?.flags = .maskCommand
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)
        }
        // 貼上通常在數十毫秒內完成，留 0.5 秒緩衝後還原原剪貼簿。僅在
        // changeCount 仍為我們寫入的值時還原（期間使用者未複製其他內容，
        // 也不會和 Maccy 一類剪貼簿管理器的寫入互搶）。靜默還原，不顯示提示。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            guard NSPasteboard.general.changeCount == ourChangeCount else { return }
            NSPasteboard.general.clearContents()
            guard !savedItems.isEmpty else { return }
            let items: [NSPasteboardItem] = savedItems.map { saved in
                let it = NSPasteboardItem()
                for (type, data) in saved { it.setData(data, forType: type) }
                return it
            }
            NSPasteboard.general.writeObjects(items)
        }
    }

    func engineDidSuggest(_ suggestions: [String]) {
        guard let client = engineClient else { return }
        DebugLog.log("engineDidSuggest: \(suggestions.count) suggestions")
        if engine.composing.isEmpty && !suggestions.isEmpty {
            engine.setCandidates(suggestions)
            showNewEngineCandidatePanel(client: client)
        }
    }

    private func showNewEngineCandidatePanel(client: NSObjectProtocol & IMKTextInput) {
        let candidates = engine.currentCandidates
        guard !candidates.isEmpty else { panel.hide(); return }

        let markedLen = client.markedRange().length
        let cursorRect = Self.queryCursorRect(client: client, markedLength: markedLen > 0 ? markedLen : 0)

        let hasCursor: Bool = {
            guard cursorRect.minX > 0 || cursorRect.minY > 0
                  || cursorRect.size.height > 0 else { return false }
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            return NSScreen.screens.contains(where: { $0.visibleFrame.contains(pt) })
        }()
        if hasCursor {
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            panel.targetScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) })
        }

        // 英文模式(含 AFM 續寫)吃 englishPanelMode 獨立定位;中文照全局 panelPosition
        let engFixedOverride: Bool? = engine.isEnglishMode ? resolveEnglishPanelFixed() : nil
        let useFixedHere: Bool = engFixedOverride ?? (YabomishPrefs.panelPosition == "fixed")
        let origin: NSPoint
        if useFixedHere {
            panel.fallbackFixed = false; origin = .zero
        } else if hasCursor {
            panel.fallbackFixed = false; origin = NSPoint(x: cursorRect.minX, y: cursorRect.minY)
        } else {
            panel.fallbackFixed = true; origin = .zero
        }
        // 固定窗碰撞迴避用：餵入本輪插入點矩形（無效則 nil,迴避不動作）
        panel.avoidanceCaretRect = hasCursor ? cursorRect : nil

        panel.modeTag = engine.currentModeLabel
        // 中英分色：英文模式下的 AFM 續寫也是英文內容，跟英文聯想同樣式。
        panel.setEnglishContent(engine.isEnglishMode)
        // 拇指提示：左手碼 → .right（右下點）、右手碼 → .left（左下點）；
        // 僅組字中顯示，pref 關時 CandidatePanel 內部自己攔下。
        panel.thumbHintSide = lastKeyHand
        // 純聯想顯示（組字已空）依偏好決定是否預先反白第一個候選；
        // 組字候選一律反白第一個
        let preselect = !engine.composing.isEmpty || YabomishPrefs.suggestPreselect
        panel.show(candidates: candidates, selKeys: engine.selKeys, at: origin, composing: engine.composing,
                   preselectFirst: preselect, fixedOverride: engFixedOverride)
    }

    /// 英文候選窗定位解析:englishPanelMode cursor/fixed/inherit -> 是否固定。
    /// 英文聯想面板與共用候選面板(AFM 續寫等 engine.isEnglishMode 路徑)共用,
    /// 兩者對同一模式必須給同一答案,否則英文窗會在跟隨與固定之間跳。
    /// 呼叫方以 engine.isEnglishMode 決定是否採用(nil 由呼叫方傳給 show,代表走全局 panelPosition)。
    func resolveEnglishPanelFixed() -> Bool? {
        EnglishPanelPosition.fixed(mode: YabomishPrefs.englishPanelMode,
                                   globalFixed: YabomishPrefs.panelPosition == "fixed")
    }

    // MARK: - Cursor rect (OpenVanilla approach, fixes Chrome omnibox)

    static func queryCursorRect(client: IMKTextInput, markedLength: Int) -> NSRect {
        // Primary: attributes(forCharacterIndex:lineHeightRectangle:)
        // Works in Chrome omnibox where firstRect returns garbage.
        var rect = NSRect.zero
        let idx = max(0, markedLength - 1)
        let attrs = client.attributes(forCharacterIndex: idx, lineHeightRectangle: &rect)
        if attrs != nil, !attrs!.isEmpty, rect != .zero {
            return rect
        }
        // Retry with index 0
        rect = .zero
        _ = client.attributes(forCharacterIndex: 0, lineHeightRectangle: &rect)
        if rect != .zero { return rect }
        // Fallback: firstRect (works in most apps)
        let sel = client.selectedRange()
        let range = sel.location != NSNotFound ? sel : NSRange(location: 0, length: 0)
        return client.firstRect(forCharacterRange: range, actualRange: nil)
    }
}
