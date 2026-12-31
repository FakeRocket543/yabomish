import Cocoa
import InputMethodKit

/// Minimal interface from the English suggestion feature to the IMK controller.
protocol EnglishSuggestionHost: AnyObject {
    var engine: InputEngine { get }
    var panel: CandidatePanel { get }
    var fullWidthInputMode: Bool { get }
    func showCodeHintToast(_ text: String, duration: Double)
    func resolveEnglishPanelFixed() -> Bool?
    func englishCursorRect(for client: NSObjectProtocol & IMKTextInput, markedLength: Int) -> NSRect
    func suggestionPanelDidShow(composing: Bool)
}

/// 英文字典聯想／next-word 的狀態與流程（移植自 iOS 版，抽出成獨立協調器）。
final class EnglishSuggestionCoordinator {
    var prefix = ""                 // marked 組字中的前綴（保留實際大小寫）
    var candidates: [String] = []   // 目前面板上的候選快照
    var lastCommittedWord = ""      // 最近送出的英文詞——next-word 觸發鍵；Escape／模式切換才清
    private lazy var userDict = UserEnglishDict(dir: AppConstants.sharedDir)
    private static let selKeys: [Character] = Array("123456789")

    /// 英文模式＋聯想開啟時的按鍵路徑：字母累積為 marked 組字、數字鍵／
    /// 點選送詞、Escape 丟棄、其餘鍵先送出前綴再放行（行為同無聯想）。
    func handle(keyCode: UInt16, wantShift: Bool,
                client: NSObjectProtocol & IMKTextInput,
                host: EnglishSuggestionHost) -> Bool {
        // marked 被外部收編（點選他處未走 deactivate）：前綴作廢重來
        if !prefix.isEmpty, client.markedRange().length != prefix.count {
            resetState()
        }
        if host.fullWidthInputMode, let ch = keyCodeToChar[keyCode], ch.isLetter {
            commitComposing(client: client, host: host)
            let out = String(FullWidthInput.fullWidthLetter(ch, upper: wantShift))
            client.insertText(out, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            host.engine.recordExternalCommitForAFM(out)
            return true
        }
        if let ch = keyCodeToChar[keyCode], ch.isLetter {
            prefix.append(wantShift ? Character(ch.uppercased()) : ch)
            updateComposing(client: client, host: host)
            return true
        }
        if keyCode == 51 { // Backspace
            guard !prefix.isEmpty else {
                // 前綴空=退的是觸發空格本身：next-word 預測語境已死，殘影收掉
                if !candidates.isEmpty { candidates = []; host.panel.hide() }
                return false
            }
            prefix.removeLast()
            updateComposing(client: client, host: host)
            return true
        }
        if let digit = keyCodeToDigit[keyCode], !candidates.isEmpty,
           let word = host.panel.selectByKey(digit) {
            selectCandidate(word, client: client, host: host)
            return true
        }
        if keyCode == 53 { // Escape：丟棄組字不落底文
            guard !prefix.isEmpty else {
                // 前綴空但預測在列：Escape=斷鏈意圖，收面板+清前一詞，吞鍵不透傳
                if !candidates.isEmpty {
                    candidates = []
                    host.panel.hide()
                    lastCommittedWord = ""
                    return true
                }
                return false
            }
            reset(client: client, host: host)
            return true
        }
        // 全型模式：空白與閒置數字直接由輸入法輸出全型字元
        if host.fullWidthInputMode {
            if let digit = keyCodeToDigit[keyCode], !wantShift {
                commitComposing(client: client, host: host)
                let out = FullWidthInput.digitOutput(digit, fullWidth: true)
                client.insertText(out, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                host.engine.recordExternalCommitForAFM(out)
                return true
            }
            if keyCode == 49 {
                commitComposing(client: client, host: host)
                let out = FullWidthInput.fullWidthSpace
                client.insertText(out, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                host.engine.recordExternalCommitForAFM(out)
                showNextWord(client: client, host: host)
                return true
            }
        }
        // 其餘鍵（空白／Enter／Tab／標點／方向）：先落前綴再放行原按鍵
        commitComposing(client: client, host: host)
        // 詞界空白直送不經 IM——補入 AFM 語境，免英文單字在語境中黏連
        if keyCode == 49 {
            host.engine.recordExternalCommitForAFM(" ")
            showNextWord(client: client, host: host)
        }
        return false
    }

    /// 組字更新：marked 同步 + 候選重算（user dict 在前、字頻 trie 在後，同 iOS）。
    private func updateComposing(client: NSObjectProtocol & IMKTextInput, host: EnglishSuggestionHost) {
        if prefix.isEmpty {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            candidates = []
            host.panel.hide()
            return
        }
        client.setMarkedText(prefix,
                             selectionRange: NSRange(location: prefix.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        let lower = prefix.lowercased()
        var results: [String] = []
        if lower.count >= 2 {
            let trie = EnglishTrie.shared.search(prefix: lower, limit: 6).filter { $0 != lower }
            let user = userDict.search(prefix: lower, limit: 4)
                .filter { $0 != lower && !trie.contains($0) }
            results = user + trie
            if results.isEmpty && lower.count >= 3
                && EnglishTrie.shared.search(prefix: lower, limit: 1).first != lower
                && !userDict.contains(lower) {
                results.append("+\(lower)")
            }
        }
        candidates = results
        showPanel(client: client, host: host)
    }

    /// 送出前綴字面並清場（空白／Enter／標點等放行前呼叫）。
    private func commitComposing(client: NSObjectProtocol & IMKTextInput, host: EnglishSuggestionHost) {
        guard !prefix.isEmpty else { return }
        let committed = prefix  // reset 前先留副本：AFM 語境記帳用
        client.insertText(committed, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        lastCommittedWord = committed
        resetState()
        host.panel.hide()
        host.engine.recordExternalCommitForAFM(committed)
    }

    /// 空白落詞後的 next-word 預測：前一詞有 bigram 命中即出候選，
    /// 使用者按數字選（鏈式：選中詞成為新的前一詞）或繼續打字自然取代。
    private func showNextWord(client: NSObjectProtocol & IMKTextInput, host: EnglishSuggestionHost) {
        guard YabomishPrefs.englishNextWord else { return }
        let last = lastCommittedWord.lowercased()
        guard !last.isEmpty else { return }
        let preds = EnglishBigram.shared.nextWords(after: last, limit: 6)
        guard !preds.isEmpty else { return }
        candidates = preds
        showPanel(client: client, host: host)
    }

    /// 選候選：insertText 會以送出的詞取代 marked 組字。
    func selectCandidate(_ word: String, client: NSObjectProtocol & IMKTextInput, host: EnglishSuggestionHost) {
        var w = word
        var addToDict = false
        if w.hasPrefix("+") {
            // "+word" 虛候選：把生詞收進使用者字典再送出
            w = String(w.dropFirst())
            addToDict = true
        }
        // 大小寫跟隨已打前綴（字典內永遠存小寫；送出時才轉）
        let letters = prefix.filter(\.isLetter)
        if !letters.isEmpty, letters.allSatisfy(\.isUppercase), letters.count > 1 {
            w = w.uppercased()
        } else if prefix.first?.isUppercase == true {
            w = w.capitalized
        }
        if addToDict {
            userDict.add(w)
            host.showCodeHintToast("已加入字典：\(w.lowercased())", duration: 1.2)
        }
        client.insertText(w, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        lastCommittedWord = w
        resetState()
        host.panel.hide()
        host.engine.recordExternalCommitForAFM(w)
    }

    /// 清 marked 與面板（Escape／模式切換／聯想關閉時的殘留收拾）。
    func reset(client: (NSObjectProtocol & IMKTextInput)?, host: EnglishSuggestionHost) {
        if let client, !prefix.isEmpty {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        }
        lastCommittedWord = ""   // Escape／模式切換才清——commit 鏈不斷
        resetState()
        host.panel.hide()
    }

    func resetState() {
        prefix = ""
        candidates = []
    }

    /// 英文候選面板：與中文候選共用游標定位／固定模式邏輯。
    private func showPanel(client: NSObjectProtocol & IMKTextInput, host: EnglishSuggestionHost) {
        guard !candidates.isEmpty else { host.panel.hide(); return }
        let cursorRect = host.englishCursorRect(for: client,
                                                markedLength: max(0, client.markedRange().length))
        let hasCursor: Bool = {
            guard cursorRect.minX > 0 || cursorRect.minY > 0
                  || cursorRect.size.height > 0 else { return false }
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            return NSScreen.screens.contains(where: { $0.visibleFrame.contains(pt) })
        }()
        if hasCursor {
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            host.panel.targetScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) })
        }
        // 英文獨立定位——與共用面板路徑同一 resolver，杜絕兩窗跳位
        let useFixed = host.resolveEnglishPanelFixed() ?? false
        let origin: NSPoint
        if useFixed {
            host.panel.fallbackFixed = false; origin = .zero
        } else if hasCursor {
            host.panel.fallbackFixed = false; origin = NSPoint(x: cursorRect.minX, y: cursorRect.minY)
        } else {
            host.panel.fallbackFixed = true; origin = .zero
        }
        // 固定窗碰撞迴避用：餵入本輪插入點矩形（無效則 nil，迴避不動作）
        host.panel.avoidanceCaretRect = hasCursor ? cursorRect : nil
        host.panel.modeTag = host.engine.currentModeLabel
        host.panel.thumbHintSide = nil   // 英文聯想非組字碼，不顯示拇指提示
        host.panel.setEnglishContent(true)
        host.panel.show(candidates: candidates, selKeys: Self.selKeys,
                        at: origin, composing: prefix, preselectFirst: false,
                        fixedOverride: useFixed)
        host.suggestionPanelDidShow(composing: !prefix.isEmpty)
    }
}
