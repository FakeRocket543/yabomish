import Cocoa
import InputMethodKit

/// IMK controller surface needed by InputKeyRouter.
protocol InputKeyRoutingHost: AnyObject {
    var engine: InputEngine { get }
    var panel: CandidatePanel { get }
    var engineClient: (NSObjectProtocol & IMKTextInput)? { get set }
    var afmCompletion: AFMCompletionCoordinator { get }
    var engPrefix: String { get }
    var capsLockToggles: Bool { get }
    var shiftToggles: Bool { get }
    var newEngineLastShiftDown: TimeInterval { get set }
    var newEngineShiftUsed: Bool { get set }
    var newEngineLastCapsLockOn: Bool? { get set }
    var fullWidthInputMode: Bool { get set }
    var notFoundRange: NSRange { get }
    func candidateIndex(of text: String) -> Int
    func dismissAFMGhost()
    func handleEnglishSuggest(keyCode: UInt16, wantShift: Bool,
                              client: NSObjectProtocol & IMKTextInput) -> Bool
    func resetEnglishSuggest(client: (NSObjectProtocol & IMKTextInput)?)
    func navigateCandidates(_ keyCode: UInt16) -> Bool
    func toggleEnglishModeAndIcon()
    func syncCapsLockCaseState()
    func showModeHint(_ text: String)
}

/// 按鍵路由（handleWithNewEngine 全流程）：flagsChanged、英文模式、Shift 暫時英文、
/// 注音／拼音、特殊鍵、方向鍵翻頁、VRSF、數字選字、標點直出、字母與閒置數字。
final class InputKeyRouter {
    /// 最後一碼的左右手別（拇指提示用）；非字母鍵或 pref 關閉時為 nil。
    /// 候選窗 show 時才把 side 餵給 CandidatePanel.thumbHintSide。
    private(set) var lastKeyHand: CandidatePanel.ThumbSide?

    /// 依 keyCode 更新最後一碼手別：左手區 → .right（右手拇指）、
    /// 右手區 → .left（左手拇指）；其餘實體鍵（標點）→ nil。
    /// CIN/注音/拼音共用；聲調鍵、數字選字等不經過此處，保留前一次手別。
    private func updateLastKeyHand(_ keyCode: UInt16) {
        lastKeyHand = leftHandKeyCodes.contains(keyCode) ? .right
                    : rightHandKeyCodes.contains(keyCode) ? .left : nil
    }

    /// 直出按鍵前清場：有組字內容時，有候選以空白送出首選，否則跳離組字。
    private func commitOrEscapeComposing(host: InputKeyRoutingHost) {
        if !host.engine.composing.isEmpty {
            if !host.engine.currentCandidates.isEmpty { host.engine.handleSpace() }
            else { host.engine.handleEscape() }
        }
    }

    /// Emit a pending table-specific command-leader character literally to the
    /// client and clear engine pending state; returns true when emitted.
    @discardableResult
    private func flushPendingLeaderLiteral(host: InputKeyRoutingHost,
                                           client: NSObjectProtocol & IMKTextInput) -> Bool {
        guard let lit = host.engine.takePendingCommandLeaderLiteral() else { return false }
        client.insertText(lit, replacementRange: host.notFoundRange)
        host.engine.recordExternalCommitForAFM(lit)
        return true
    }

    func handle(_ event: NSEvent, client: NSObjectProtocol & IMKTextInput, host: InputKeyRoutingHost) -> Bool {
        host.engineClient = client
        ModeIndicatorController.shared.noteActivity()

        // AFM ghost 跳掉（使用者決策 0.5.3）：任何按鍵活動——字母、shift、數字皆然——
        // 先消滅 ghost 再走正常流程。數字鍵因此回歸內容本義（候選已清、無可選），
        // 不再劫持「打完字接著打 345」為接受；ghost 的接受路徑僅餘滑鼠點。
        // 僅消視覺與計時，不動 AFM 快取——退格 re-arm 的恢復設計保留。
        if host.afmCompletion.ghostVisible { host.dismissAFMGhost() }

        if event.type == .flagsChanged {
            DebugLog.log("YabomishIM: flagsChanged key=\(event.keyCode) shift=\(event.modifierFlags.contains(.shift)) caps=\(event.modifierFlags.contains(.capsLock)) lastDown=\(host.newEngineLastShiftDown)")
            return handleFlagsChanged(event, host: host)
        }

        let keyCode = event.keyCode
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            return false
        }

        // Classic Boshiamy: Shift+Space toggles half/full-width direct input.
        // While enabled, idle digit keys output ０-９ and Space outputs U+3000.
        // (CIN composition and digit candidate selection are unchanged.)
        if keyCode == 49 && flags.contains(.shift) {
            host.newEngineShiftUsed = true
            if !event.isARepeat {
                host.fullWidthInputMode.toggle()
                host.showModeHint(host.fullWidthInputMode ? "全型模式（空白／數字／字母）" : "半形模式")
                ModeIndicatorController.shared.update(englishMode: host.engine.isEnglishMode,
                                                      fullWidthMode: host.fullWidthInputMode)
            }
            return true
        }

        // English mode
        if host.engine.isEnglishMode {
            if flags.contains(.shift) { host.newEngineShiftUsed = true }
            // capsLockToggles 時 .capsLock flag 是切換鍵的殘留狀態、無大寫語意，遮罩為 false
            let wantShift = flags.contains(.shift) != (host.capsLockToggles ? false : flags.contains(.capsLock))
            // 英文字典聯想（iOS 版移植）：字母攔截成 marked 組字、候選窗顯示補全；
            // 安全輸入期間不聯想——密碼不進字典/trie 比對（與 iOS inPasswordField 一致）
            if YabomishPrefs.englishSuggest, !IsSecureEventInputEnabled() {
                return host.handleEnglishSuggest(keyCode: keyCode, wantShift: wantShift, client: client)
            }
            if !host.engPrefix.isEmpty { host.resetEnglishSuggest(client: client) }
            if wantShift, let sh = keyCodeToShifted[keyCode] {
                client.insertText(String(sh), replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(String(sh))
                return true
            }
            if host.fullWidthInputMode && !wantShift, keyCode == 49 {
                let out = FullWidthInput.fullWidthSpace
                client.insertText(out, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(out)
                return true
            }
            if host.fullWidthInputMode && !wantShift, let digit = keyCodeToDigit[keyCode] {
                let out = FullWidthInput.digitOutput(digit, fullWidth: true)
                client.insertText(out, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(out)
                return true
            }
            if host.fullWidthInputMode, let ch = keyCodeToChar[keyCode], ch.isLetter {
                let out = String(FullWidthInput.fullWidthLetter(ch, upper: wantShift))
                client.insertText(out, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(out)
                return true
            }
            if let ch = keyCodeToChar[keyCode] ?? keyCodeToDigit[keyCode] {
                var s = String(ch)
                if wantShift { s = s.uppercased() }
                client.insertText(s, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(s)
                return true
            }
            return false
        }

        // Shift held: temporary English / wildcard / full-width space
        if flags.contains(.shift) && !flags.contains(.command) && !flags.contains(.control) && !flags.contains(.option) {
            host.newEngineShiftUsed = true
            // Shifted command leader (Dayi `~~`): route to the engine as a leader
            // character before pending-literal flushing/literal symbol output.
            if let sh = keyCodeToShifted[keyCode],
               host.engine.isCommandLeaderFirstChar(String(sh)) {
                host.engine.handleLetter(String(sh))
                return true
            }
            flushPendingLeaderLiteral(host: host, client: client)
            // 萬用碼先於數字分支：組字中 Shift+8 一律萬用碼（不受 shiftDigitOutput 偏好影響）。
            // 原本數字分支在前，會把 Shift+8 攔成「送出第一候選＋插入字面 8」，萬用碼幾乎不可達。
            if keyCode == 28 && !host.engine.composing.isEmpty {
                host.engine.handleWildcard()
                return true
            }
            // Shift+digit while candidates showing: symbol (default) or digit per pref
            if let digit = keyCodeToDigit[keyCode], !host.engine.currentCandidates.isEmpty {
                if !host.engine.composing.isEmpty {
                    commitOrEscapeComposing(host: host)
                } else {
                    host.engine.clearCandidates()
                    host.panel.hide()
                }
                let out = YabomishPrefs.shiftDigitOutput == "digit"
                    ? String(digit)
                    : String(keyCodeToShifted[keyCode] ?? digit)
                client.insertText(out, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(out)
                return true
            }
            commitOrEscapeComposing(host: host)
            if let ch = keyCodeToChar[keyCode], ch.isLetter {
                let s = (!host.capsLockToggles && flags.contains(.capsLock)) ? String(ch).uppercased() : String(ch)
                client.insertText(s, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(s)
                return true
            }
            if let sh = keyCodeToShifted[keyCode] {
                client.insertText(String(sh), replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(String(sh))
                return true
            }
            return false
        }

        // Zhuyin mode
        if host.engine.isZhuyinMode {
            return handleZhuyin(keyCode, client: client, host: host)
        }

        // Pinyin mode
        if host.engine.isPinyinMode {
            return handlePinyin(keyCode, client: client, host: host)
        }

        // Special keys
        switch keyCode {
        case 49: // Space
            if let lit = host.engine.takePendingCommandLeaderLiteral() {
                // Pending first command-leader + non-leader key: emit it literally,
                // then let Space act as normal idle space.
                client.insertText(lit, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(lit)
                if host.fullWidthInputMode {
                    let out = FullWidthInput.fullWidthSpace
                    client.insertText(out, replacementRange: host.notFoundRange)
                    host.engine.recordExternalCommitForAFM(out)
                    return true
                }
                return false
            }
            if host.engine.composing.isEmpty {
                // 純聯想顯示（組字已空）：空白鍵輸出空白，並比照 Enter 收掉提示
                if !host.engine.currentCandidates.isEmpty {
                    host.engine.clearCandidates()
                    host.panel.hide()
                }
                if host.fullWidthInputMode {
                    let out = FullWidthInput.fullWidthSpace
                    client.insertText(out, replacementRange: host.notFoundRange)
                    host.engine.recordExternalCommitForAFM(out)
                    return true
                }
                return false
            }
            host.engine.handleSpace()
            return true
        case 51: // Backspace
            if host.engine.takePendingCommandLeaderLiteral() != nil { return true }
            if host.engine.composing.isEmpty { return false }
            host.engine.handleBackspace()
            return true
        case 53: // Escape
            if host.engine.takePendingCommandLeaderLiteral() != nil { return true }
            if host.engine.composing.isEmpty {
                // Exit special modes (same-sound, zhuyin, pinyin) even when composing is empty
                if host.engine.isInSpecialMode {
                    host.engine.handleEscape()
                    return true
                }
                if !host.engine.currentCandidates.isEmpty || host.panel.isVisible_ {
                    host.engine.clearCandidates()
                    host.panel.hide()
                    return true
                }
                return false
            }
            host.engine.handleEscape()
            return true
        case 36: // Enter
            if let lit = host.engine.takePendingCommandLeaderLiteral() {
                client.insertText(lit, replacementRange: host.notFoundRange)
                host.engine.recordExternalCommitForAFM(lit)
                return false
            }
            if host.engine.composing.isEmpty && host.engine.currentCandidates.isEmpty { return false }
            if host.engine.composing.isEmpty && !host.engine.currentCandidates.isEmpty {
                // 純聯想顯示（組字已空）：Enter 不代選第一個聯想詞 —
                // 收掉提示、把換行原樣還給 app。選詞請用數字鍵或空白鍵以外的
                // 導航＋選取；Escape 亦可收掉提示
                host.engine.clearCandidates()
                host.panel.hide()
                return false
            }
            host.engine.handleEnter()
            return true
        default: break
        }

        // Non-letter navigation keys with a pending command-leader: emit literal first.
        if (keyCode >= 123 && keyCode <= 126) || keyCode == 48 || keyCode == 121 || keyCode == 116 {
            flushPendingLeaderLiteral(host: host, client: client)
        }

        // Arrow keys
        if host.panel.isVisible_ && (keyCode >= 123 && keyCode <= 126) {
            // 組字已空(打完字):候選空、或「方向鍵瀏覽聯想」關閉時,
            // 方向鍵穿透給 app(試算表/編輯器移游標),候選窗一併消掉。
            // 數字鍵選字與滑鼠點選不受影響;組字中導航不變。
            if host.engine.composing.isEmpty {
                if host.engine.currentCandidates.isEmpty || !YabomishPrefs.arrowNavigateSuggest {
                    host.engine.clearCandidates()
                    host.panel.hide()
                    return false
                }
            }
            if host.navigateCandidates(keyCode) { return true }
        }

        // Tab, PageDown, PageUp
        if keyCode == 48 && host.panel.isVisible_ { host.panel.pageDown(); return true }
        if keyCode == 121 && host.panel.isVisible_ { host.panel.pageDown(); return true }
        if keyCode == 116 && host.panel.isVisible_ { host.panel.pageUp(); return true }


        // Array30 w+digit: a digit that continues a valid table code is a
        // compose key and must run before VRSF / digit selection / idle digits.
        // For non-continuing digits, flush a pending table command leader first.
        if !flags.contains(.shift), let digit = keyCodeToDigit[keyCode] {
            if host.engine.shouldComposeDigitKey(digit) {
                host.engine.handleLetter(String(digit))
                return true
            }
            flushPendingLeaderLiteral(host: host, client: client)
        }

        // VRSF quick-select
        if let ch = keyCodeToChar[keyCode], host.engine.handleVRSF(String(ch)) {
            return true
        }

        // Selection keys — profile %selkey may be non-digit (Dayi `'[]-\6789`).
        if let selChar = keyCodeToDigit[keyCode] ?? keyCodeToChar[keyCode],
           host.engine.shouldSelectCandidateKey(selChar) {
            if let selected = host.panel.selectByKey(selChar) {
                let idx = host.candidateIndex(of: selected)
                host.engine.selectCandidate(at: idx)
                return true
            }
        }

        // Non-CIN punctuation passthrough: - = \ ` ' ; /
        // Table compose keys (Array30 , . ; /) take precedence over passthrough.
        let passthroughKeyCodes: Set<UInt16> = [27, 24, 42, 50, 39, 41, 44]
        // Brackets are literal passthrough unless they are the active table's
        // first command-leader character (Array30 [[) or a compose key.
        let isBracketKey = keyCode == 33 || keyCode == 30
        let bracketCh = keyCodeToChar[keyCode]
        let isLeaderFirst = bracketCh.map { String($0) == String(host.engine.commandLeader.prefix(1)) } ?? false
        let isBracketLiteral = isBracketKey && !isLeaderFirst
            && !(bracketCh.map { host.engine.composeKeys.contains($0) } ?? false)
        if passthroughKeyCodes.contains(keyCode) || isBracketLiteral {
            let ch = keyCodeToChar[keyCode]
            let isComposeKey = ch.map { host.engine.composeKeys.contains($0) } ?? false
            if !isComposeKey {
                flushPendingLeaderLiteral(host: host, client: client)
                commitOrEscapeComposing(host: host)
                if let sh = keyCodeToShifted[keyCode], flags.contains(.shift) {
                    client.insertText(String(sh), replacementRange: host.notFoundRange)
                } else if let ch = keyCodeToChar[keyCode] {
                    client.insertText(String(ch), replacementRange: host.notFoundRange)
                }
                return true
            }
        }

        // Letter/punctuation keys
        if let ch = keyCodeToChar[keyCode] {
            updateLastKeyHand(keyCode)
            host.engine.handleLetter(String(ch))
            return true
        }

        // Digits when idle (no composing AND no candidates)
        if host.engine.composing.isEmpty && host.engine.currentCandidates.isEmpty, let digit = keyCodeToDigit[keyCode] {
            client.insertText(FullWidthInput.digitOutput(digit, fullWidth: host.fullWidthInputMode),
                              replacementRange: host.notFoundRange)
            return true
        }

        return !host.engine.composing.isEmpty
    }

    // MARK: - Flags changed (Caps Lock / Shift toggle)

    private func handleFlagsChanged(_ event: NSEvent, host: InputKeyRoutingHost) -> Bool {
        // Caps Lock（keyCode 57，kVK_CapsLock）：每次實體按壓產生一個
        // flagsChanged，.capsLock flag 為 toggle 後的新狀態。
        // 消費事件無法阻止系統鎖定（狀態在派發前已翻轉），因此：
        //   IOHID 可用（正常）→ 只在 →ON 轉換觸發切換，切完 forceOff 把鎖定
        //     壓回 off；force-off 產生的 flag=false 回聲被同一閘門濾掉。
        //     若使用者在別處留下 latched ON，進來的第一下（→OFF）只清鎖不
        //     觸發——再按即正常。
        //   IOHID 不可用 → 退回每按壓切一次（無 force-off 就無回聲）；
        //     殘留狀態由 capsLockToggles 遮罩擋住打字行為。
        if host.capsLockToggles && event.keyCode == 57 {
            if CapsLockControl.available {
                if event.modifierFlags.contains(.capsLock) {
                    host.toggleEnglishModeAndIcon()
                    CapsLockControl.forceOff()
                }
            } else {
                host.toggleEnglishModeAndIcon()
            }
            // forceOff 的狀態不會再走下面非切換鍵路徑；這裡校準，避免之後改回 shift/none 時快取殘留 ON。
            host.syncCapsLockCaseState()
            return true
        }
        // 英文模式、Caps Lock 作為 uppercase 時：狀態變化顯示 abc／ABC。
        // Shift 暫時大寫與 capsLockToggles 的中英切換不提示；不消費事件。
        if event.keyCode == 57 {
            let capsOn = event.modifierFlags.contains(.capsLock)
            let previous = host.newEngineLastCapsLockOn
            host.newEngineLastCapsLockOn = capsOn
            if EnglishCaseHint.shouldEmit(previousCapsLockOn: previous, capsLockOn: capsOn,
                                          isEnglishMode: host.engine.isEnglishMode,
                                          capsLockToggles: host.capsLockToggles) {
                host.showModeHint(EnglishCaseHint.label(capsLockOn: capsOn))
            }
        }
        let shiftDown = event.modifierFlags.contains(.shift)
        guard host.shiftToggles else { return false }
        if shiftDown {
            host.newEngineLastShiftDown = event.timestamp
            host.newEngineShiftUsed = false
        } else if host.newEngineLastShiftDown > 0 {
            if event.timestamp - host.newEngineLastShiftDown < 0.3 && !host.newEngineShiftUsed {
                host.toggleEnglishModeAndIcon()
            }
            host.newEngineLastShiftDown = 0
        }
        return false
    }

    // MARK: - Zhuyin / Pinyin

    private func handleZhuyin(_ keyCode: UInt16, client: NSObjectProtocol & IMKTextInput, host: InputKeyRoutingHost) -> Bool {
        if keyCode == 53 { // Escape
            if !host.engine.currentCandidates.isEmpty || !host.engine.composing.isEmpty {
                host.engine.handleEscape()
            } else {
                host.engine.exitZhuyinMode()
            }
            return true
        }
        if keyCode == 51 { host.engine.handleBackspace(); return true }

        // Candidates showing: selection/navigation
        if !host.engine.currentCandidates.isEmpty {
            // 純聯想態＋方向鍵瀏覽關閉:方向鍵穿透給 app(見主流路同段註)
            if (123...126).contains(Int(keyCode)), host.engine.composing.isEmpty,
               !YabomishPrefs.arrowNavigateSuggest {
                host.engine.clearCandidates()
                host.panel.hide()
                return false
            }
            if let digit = keyCodeToDigit[keyCode], let selected = host.panel.selectByKey(digit) {
                let idx = host.candidateIndex(of: selected)
                host.engine.selectCandidate(at: idx)
                return true
            }
            if keyCode == 49 { host.panel.pageDown(); return true }
            if host.navigateCandidates(keyCode) { return true }
            if keyCode == 48 { host.panel.pageDown(); return true }
            if keyCode == 36 {
                // 無反白（純聯想顯示＋預選關閉）時 Enter 不代選，換行還給 app
                if let sel = host.panel.selectedCandidate() {
                    let idx = host.candidateIndex(of: sel)
                    host.engine.selectCandidate(at: idx)
                } else {
                    host.engine.clearCandidates()
                    host.panel.hide()
                    return false
                }
                return true
            }
            return true
        }

        // Tone keys
        if let tone = keyCodeToTone[keyCode] {
            host.engine.handleZhuyinTone(tone)
            return true
        }
        if keyCode == 49 { host.engine.handleZhuyinSpace(); return true }

        // Zhuyin symbol
        if let zy = keyCodeToZhuyin[keyCode] {
            updateLastKeyHand(keyCode)
            host.engine.handleZhuyinSymbol(zy)
            return true
        }

        return true
    }

    private func handlePinyin(_ keyCode: UInt16, client: NSObjectProtocol & IMKTextInput, host: InputKeyRoutingHost) -> Bool {
        if keyCode == 53 { host.engine.handlePinyinEscape(); return true }
        if keyCode == 51 { host.engine.handlePinyinBackspace(); return true }

        // Candidates showing: selection/navigation
        if !host.engine.currentCandidates.isEmpty {
            // 純聯想態＋方向鍵瀏覽關閉:方向鍵穿透給 app(見主流路同段註)
            if (123...126).contains(Int(keyCode)), host.engine.composing.isEmpty,
               !YabomishPrefs.arrowNavigateSuggest {
                host.engine.clearCandidates()
                host.panel.hide()
                return false
            }
            if let digit = keyCodeToDigit[keyCode], let selected = host.panel.selectByKey(digit) {
                let idx = host.candidateIndex(of: selected)
                host.engine.selectPinyinCandidate(at: idx)
                return true
            }
            if keyCode == 49 { host.panel.pageDown(); return true }
            if host.navigateCandidates(keyCode) { return true }
            if keyCode == 48 { host.panel.pageDown(); return true }
            if keyCode == 36 {
                // 無反白（純聯想顯示＋預選關閉）時 Enter 不代選，換行還給 app
                if let sel = host.panel.selectedCandidate() {
                    let idx = host.candidateIndex(of: sel)
                    host.engine.selectPinyinCandidate(at: idx)
                } else {
                    host.engine.clearCandidates()
                    host.panel.hide()
                    return false
                }
                return true
            }
            return true
        }

        // Digit 1-5 = tone
        if let digit = keyCodeToDigit[keyCode], let d = digit.wholeNumberValue, (1...5).contains(d) {
            host.engine.handlePinyinTone(d)
            return true
        }
        if keyCode == 49 { host.engine.handlePinyinSpace(); return true }

        // Letter keys
        if let ch = keyCodeToChar[keyCode], ch.isLetter {
            updateLastKeyHand(keyCode)
            host.engine.handlePinyinLetter(String(ch))
            return true
        }

        return true
    }
}
