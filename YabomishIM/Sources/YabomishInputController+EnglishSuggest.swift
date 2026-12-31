import Cocoa
import InputMethodKit

// 英文聯想／模式切換的 controller adapter：實際狀態與候選流程在 EnglishSuggestionCoordinator。
extension YabomishInputController: EnglishSuggestionHost {
    var engPrefix: String {
        get { englishSuggestion.prefix }
        set { englishSuggestion.prefix = newValue }
    }
    var engCandidates: [String] {
        get { englishSuggestion.candidates }
        set { englishSuggestion.candidates = newValue }
    }

    func englishCursorRect(for client: NSObjectProtocol & IMKTextInput, markedLength: Int) -> NSRect {
        InputCursorLocator.queryCursorRect(client: client, markedLength: markedLength)
    }

    func handleEnglishSuggest(keyCode: UInt16, wantShift: Bool,
                              client: NSObjectProtocol & IMKTextInput) -> Bool {
        englishSuggestion.handle(keyCode: keyCode, wantShift: wantShift, client: client, host: self)
    }

    func selectEnglishCandidate(_ word: String, client: NSObjectProtocol & IMKTextInput) {
        englishSuggestion.selectCandidate(word, client: client, host: self)
    }

    func resetEnglishSuggest(client: (NSObjectProtocol & IMKTextInput)?) {
        englishSuggestion.reset(client: client, host: self)
    }

    func resetEnglishSuggestState() {
        englishSuggestion.resetState()
    }

    /// 方向鍵導候選。固定模式（或游標水平跟隨）：左右移動、上下翻頁；
    /// 直式（游標跟隨）：上下移動、左右翻頁。回傳是否已由導向處理。
    @discardableResult
    func navigateCandidates(_ keyCode: UInt16) -> Bool {
        if panel.isFixedMode || YabomishPrefs.cursorHorizontal {
            switch keyCode {
            case 123: panel.movePrev(); return true
            case 124: panel.moveNext(); return true
            case 126: panel.pageUp(); return true
            case 125: panel.pageDown(); return true
            default: return false
            }
        } else {
            switch keyCode {
            case 126: panel.moveUp(); return true
            case 125: panel.moveDown(); return true
            case 123: panel.pageUp(); return true
            case 124: panel.pageDown(); return true
            default: return false
            }
        }
    }

    private static var _shiftDownKey = 0
    var newEngineLastShiftDown: TimeInterval {
        get { (objc_getAssociatedObject(self, &Self._shiftDownKey) as? NSNumber)?.doubleValue ?? 0 }
        set { objc_setAssociatedObject(self, &Self._shiftDownKey, NSNumber(value: newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// 每行程只提示一次「密碼欄位暫停」toast（避免每個按鍵都彈窗）。
    static var didNotifySecureInput = false

    private static var _shiftUsedKey = 0
    var newEngineShiftUsed: Bool {
        get { (objc_getAssociatedObject(self, &Self._shiftUsedKey) as? NSNumber)?.boolValue ?? false }
        set { objc_setAssociatedObject(self, &Self._shiftUsedKey, NSNumber(value: newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    private static var _capsLockKey = 0
    /// 最後一次 Caps Lock flagsChanged 的狀態（nil＝尚未收到）；用於去重與判斷狀態變化。
    var newEngineLastCapsLockOn: Bool? {
        get { (objc_getAssociatedObject(self, &Self._capsLockKey) as? NSNumber)?.boolValue }
        set { objc_setAssociatedObject(self, &Self._capsLockKey, newValue.map { NSNumber(value: $0) }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// 中英切換鍵（issue #18）：englishToggleKey ∈ {shift, capslock, both, none}。
    /// capslock/both → Caps Lock 變專用切換鍵，.capsLock flag 不再有「大寫」語意，
    /// 系統 caps 狀態/LED 是否翻轉皆不影響打字行為（由呼叫端遮罩）。
    /// capslock → Shift 快按不觸發切換，但 Shift 當修飾鍵（暫時英文/萬用碼/符號）照常用。
    /// none → 兩鍵皆不切（英文僅從輸入法選單選），.capsLock 恢復大寫語意。
    var capsLockToggles: Bool {
        let k = YabomishPrefs.englishToggleKey
        return k == "capslock" || k == "both"
    }
    var shiftToggles: Bool {
        let k = YabomishPrefs.englishToggleKey
        return k == "shift" || k == "both"
    }

    /// 切換鍵的顯示名（首次使用提示等文案用）。
    var toggleKeyDisplay: String {
        switch YabomishPrefs.englishToggleKey {
        case "capslock": return "⇪"
        case "both": return "⇪/Shift"
        case "none": return "選單"
        default: return "Shift"
        }
    }

    func toggleEnglishModeAndIcon() {
        let target = !engine.isEnglishMode
        _ = transitionEnglishMode(to: target, client: engineClient ?? client())
        syncCapsLockCaseState()
        if let client = engineClient ?? client() {
            applyInputModeIcon(client: client)
            if let bid = client.bundleIdentifier() {
                YabomishPrefs.recordEnglishMode(bundleID: bid, english: engine.isEnglishMode)
            }
        }
    }

    /// 中英模式切換的共同路徑（Shift/Caps 與輸入選單 steady setValue 共用）。
    ///
    /// 切換前把尚未送出的 marked 緩衝交接給新模式：
    /// - 中文 → 英文：一般 CIN 字根（純 ASCII 字母、非特殊模式）直接送成英文字面；
    ///   `,,` 指令、`PIN:`、萬用碼、注音／拼音／同音字維持清除，不把指令字串送進文件。
    /// - 英文 → 中文：英文聯想的 `engPrefix` 回填 CIN 組字（小寫、不超過字表最大碼長）；
    ///   超長或不合格時保留為英文字面，不默默丟失。
    ///
    /// 回傳是否有實際切換模式。
    @discardableResult
    func transitionEnglishMode(to targetEnglish: Bool, client: (NSObjectProtocol & IMKTextInput)?) -> Bool {
        let wasEnglish = engine.isEnglishMode
        guard wasEnglish != targetEnglish else { return false }
        let targetClient = client ?? engineClient ?? self.client()
        if let targetClient { engineClient = targetClient }

        if targetEnglish {
            let literal = ModeSwitchHandoff.literalForEnglish(
                composing: engine.composing,
                isSpecialMode: engine.isInSpecialMode
            )
            let hadComposing = !engine.composing.isEmpty
            if hadComposing { engine.handleEscape() }
            resetEnglishSuggest(client: targetClient)
            engine.setEnglishMode(true)
            if hadComposing, let targetClient {
                // 保險：engineClient 可能未同步（選單切換路徑）時仍清掉舊 marked 再送字面。
                targetClient.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                           replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
            if let literal, let targetClient {
                targetClient.insertText(literal, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                englishSuggestion.lastCommittedWord = literal
                engine.recordExternalCommitForAFM(literal)
            }
        } else {
            let prefix = engPrefix
            resetEnglishSuggest(client: targetClient)
            engine.setEnglishMode(false)
            if !prefix.isEmpty, let targetClient {
                if !engine.adoptComposingCode(prefix) {
                    // 超長或含非字母（正常 engPrefix 只有字母）：保留已顯示的英文字面。
                    targetClient.insertText(prefix, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                    engine.recordExternalCommitForAFM(prefix)
                }
            }
        }
        handleInputModeChangedForAFM()
        ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode, fullWidthMode: fullWidthInputMode)
        return true
    }
}
