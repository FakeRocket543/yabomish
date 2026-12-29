#if canImport(FoundationModels)
import FoundationModels
#endif
import Cocoa
import InputMethodKit

// 英文字典聯想模組(移植自 yabomish iOS 版)——自 YabomishInputController.swift 拆出(issue #1 P3)。
// 英文聯想輸入:前綴命中、學習詞庫、候選渲染與學習寫回。狀態留主體,此檔只放方法。

extension YabomishInputController {
    // MARK: - 英文字典聯想（移植自 yabomish iOS 版）

    /// 英文聯想狀態盒：extension 不能存儲存屬性，比照 engine 用 associated object。
    private final class EnglishSuggestState {
        var prefix = ""               // marked 組字中的前綴（保留實際大小寫）
        var candidates: [String] = [] // 目前面板上的候選快照
        var lastCommittedWord = ""    // 最近送出的英文詞——next-word 觸發鍵;Escape/模式切換才清
        lazy var userDict = UserEnglishDict(dir: AppConstants.sharedDir)
    }
    private static var _engStateKey = 0
    private var engState: EnglishSuggestState {
        if let s = objc_getAssociatedObject(self, &Self._engStateKey) as? EnglishSuggestState { return s }
        let s = EnglishSuggestState()
        objc_setAssociatedObject(self, &Self._engStateKey, s, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return s
    }
    var engPrefix: String {
        get { engState.prefix }
        set { engState.prefix = newValue }
    }
    var engCandidates: [String] {
        get { engState.candidates }
        set { engState.candidates = newValue }
    }
    private var engUserDict: UserEnglishDict { engState.userDict }
    private static let englishSelKeys: [Character] = Array("123456789")

    /// 英文模式＋聯想開啟時的按鍵路徑：字母累積為 marked 組字、數字鍵／
    /// 點選送詞、Escape 丟棄、其餘鍵先送出前綴再放行（行為同無聯想）。
    func handleEnglishSuggest(keyCode: UInt16, wantShift: Bool,
                                      client: NSObjectProtocol & IMKTextInput) -> Bool {
        // marked 被外部收編（點選他處未走 deactivate）：前綴作廢重來
        if !engPrefix.isEmpty, client.markedRange().length != engPrefix.count {
            resetEnglishSuggestState()
        }
        if let ch = keyCodeToChar[keyCode], ch.isLetter {
            engPrefix.append(wantShift ? Character(ch.uppercased()) : ch)
            updateEnglishComposing(client: client)
            return true
        }
        if keyCode == 51 { // Backspace
            guard !engPrefix.isEmpty else {
                // 前綴空=退的是觸發空格本身:next-word 預測語境已死,殘影收掉
                if !engCandidates.isEmpty { engCandidates = []; panel.hide() }
                return false
            }
            engPrefix.removeLast()
            updateEnglishComposing(client: client)
            return true
        }
        if let digit = keyCodeToDigit[keyCode], !engCandidates.isEmpty,
           let word = panel.selectByKey(digit) {
            selectEnglishCandidate(word, client: client)
            return true
        }
        if keyCode == 53 { // Escape：丟棄組字不落底文
            guard !engPrefix.isEmpty else {
                // 前綴空但預測在列:Escape=斷鏈意圖,收面板+清前一詞,吞鍵不透傳
                if !engCandidates.isEmpty {
                    engCandidates = []
                    panel.hide()
                    engState.lastCommittedWord = ""
                    return true
                }
                return false
            }
            resetEnglishSuggest(client: client)
            return true
        }
        // 其餘鍵（空白／Enter／Tab／標點／方向）：先落前綴再放行原按鍵
        commitEnglishComposing(client: client)
        // 詞界空白直送不經 IM——補入 AFM 語境,免英文單字在語境中黏連
        if keyCode == 49 {
            engine.recordExternalCommitForAFM(" ")
            showEnglishNextWord(client: client)
        }
        return false
    }

    /// 組字更新：marked 同步 + 候選重算（user dict 在前、字頻 trie 在後，同 iOS）。
    private func updateEnglishComposing(client: NSObjectProtocol & IMKTextInput) {
        if engPrefix.isEmpty {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: notFoundRange)
            engCandidates = []
            panel.hide()
            return
        }
        client.setMarkedText(engPrefix,
                             selectionRange: NSRange(location: engPrefix.count, length: 0),
                             replacementRange: notFoundRange)
        let lower = engPrefix.lowercased()
        var results: [String] = []
        if lower.count >= 2 {
            let trie = EnglishTrie.shared.search(prefix: lower, limit: 6).filter { $0 != lower }
            let user = engUserDict.search(prefix: lower, limit: 4)
                .filter { $0 != lower && !trie.contains($0) }
            results = user + trie
            if results.isEmpty && lower.count >= 3
                && EnglishTrie.shared.search(prefix: lower, limit: 1).first != lower
                && !engUserDict.contains(lower) {
                results.append("+\(lower)")
            }
        }
        engCandidates = results
        showEnglishPanel(client: client)
    }

    /// 送出前綴字面並清場（空白／Enter／標點等放行前呼叫）。
    private func commitEnglishComposing(client: NSObjectProtocol & IMKTextInput) {
        guard !engPrefix.isEmpty else { return }
        let committed = engPrefix  // reset 前先留副本：AFM 語境記帳用
        client.insertText(committed, replacementRange: notFoundRange)
        engState.lastCommittedWord = committed
        resetEnglishSuggestState()
        panel.hide()
        engine.recordExternalCommitForAFM(committed)
    }

    /// 空白落詞後的 next-word 預測:前一詞有 bigram 命中即出候選,
    /// 使用者按數字選(鏈式:選中詞成為新的前一詞)或繼續打字自然取代。
    private func showEnglishNextWord(client: NSObjectProtocol & IMKTextInput) {
        guard YabomishPrefs.englishNextWord else { return }
        let last = engState.lastCommittedWord.lowercased()
        guard !last.isEmpty else { return }
        let preds = EnglishBigram.shared.nextWords(after: last, limit: 6)
        guard !preds.isEmpty else { return }
        engCandidates = preds
        showEnglishPanel(client: client)
    }

    /// 選候選：insertText 會以送出的詞取代 marked 組字。
    func selectEnglishCandidate(_ word: String, client: NSObjectProtocol & IMKTextInput) {
        var w = word
        var addToDict = false
        if w.hasPrefix("+") {
            // "+word" 虛候選：把生詞收進使用者字典再送出
            w = String(w.dropFirst())
            addToDict = true
        }
        // 大小寫跟隨已打前綴（字典內永遠存小寫；送出時才轉）
        let letters = engPrefix.filter(\.isLetter)
        if !letters.isEmpty, letters.allSatisfy(\.isUppercase), letters.count > 1 {
            w = w.uppercased()
        } else if engPrefix.first?.isUppercase == true {
            w = w.capitalized
        }
        if addToDict {
            engUserDict.add(w)
            showCodeHintToast("已加入字典：\(w.lowercased())")
        }
        client.insertText(w, replacementRange: notFoundRange)
        engState.lastCommittedWord = w
        resetEnglishSuggestState()
        panel.hide()
        engine.recordExternalCommitForAFM(w)
    }

    /// 清 marked 與面板（Escape／模式切換／聯想關閉時的殘留收拾）。
    func resetEnglishSuggest(client: (NSObjectProtocol & IMKTextInput)?) {
        if let client, !engPrefix.isEmpty {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: notFoundRange)
        }
        engState.lastCommittedWord = ""   // Escape/模式切換才清——commit 鏈不斷
        resetEnglishSuggestState()
        panel.hide()
    }

    func resetEnglishSuggestState() {
        engPrefix = ""
        engCandidates = []
    }

    /// 英文候選面板：與中文候選共用游標定位／固定模式邏輯。
    private func showEnglishPanel(client: NSObjectProtocol & IMKTextInput) {
        guard !engCandidates.isEmpty else { panel.hide(); return }
        let cursorRect = Self.queryCursorRect(client: client,
                                              markedLength: max(0, client.markedRange().length))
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
        // 英文獨立定位--與共用面板路徑同一 resolver,杜絕兩窗跳位
        let useFixed = resolveEnglishPanelFixed() ?? false
        let origin: NSPoint
        if useFixed {
            panel.fallbackFixed = false; origin = .zero
        } else if hasCursor {
            panel.fallbackFixed = false; origin = NSPoint(x: cursorRect.minX, y: cursorRect.minY)
        } else {
            panel.fallbackFixed = true; origin = .zero
        }
        // 固定窗碰撞迴避用：餵入本輪插入點矩形（無效則 nil,迴避不動作）
        panel.avoidanceCaretRect = hasCursor ? cursorRect : nil
        panel.modeTag = engine.currentModeLabel
        panel.thumbHintSide = nil   // 英文聯想非組字碼，不顯示拇指提示
        panel.setEnglishContent(true)
        panel.show(candidates: engCandidates, selKeys: Self.englishSelKeys,
                   at: origin, composing: engPrefix, preselectFirst: false,
                   fixedOverride: useFixed)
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
                                           replacementRange: notFoundRange)
            }
            if let literal, let targetClient {
                targetClient.insertText(literal, replacementRange: notFoundRange)
                engState.lastCommittedWord = literal
                engine.recordExternalCommitForAFM(literal)
            }
        } else {
            let prefix = engPrefix
            resetEnglishSuggest(client: targetClient)
            engine.setEnglishMode(false)
            if !prefix.isEmpty, let targetClient {
                if !engine.adoptComposingCode(prefix) {
                    // 超長或含非字母（正常 engPrefix 只有字母）：保留已顯示的英文字面。
                    targetClient.insertText(prefix, replacementRange: notFoundRange)
                    engine.recordExternalCommitForAFM(prefix)
                }
            }
        }
        handleInputModeChangedForAFM()
        ModeIndicatorController.shared.update(englishMode: engine.isEnglishMode)
        return true
    }
}
