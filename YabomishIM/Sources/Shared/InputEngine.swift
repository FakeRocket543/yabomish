import Foundation

/// Platform-independent input engine extracted from YabomishInputController.
/// The keyboard view controller calls methods here; the engine calls back via delegate.
protocol InputEngineDelegate: AnyObject {
    func engineDidUpdateComposing(_ text: String)
    func engineDidUpdateCandidates(_ candidates: [String])
    func engineDidCommit(_ text: String)
    func engineDidCommitPair(_ left: String, _ right: String)
    func engineDidClearComposing()
    func engineDidShowToast(_ text: String)
    /// 模式切換／進出特殊模式的 HUD 提示；平台端可另行以「顯示模式提示」開關 gating。
    /// 預設轉呼叫 engineDidShowToast，保持既有平台與測試相容。
    func engineDidShowModeHint(_ text: String)
    func engineDidShowCodeHint(_ text: String, duration: Double)
    func engineDidDeleteBack()
    func engineDidSuggest(_ suggestions: [String])
    /// AFM 背景補全請求（context = 最近送出文字）；platform 端 debounce 1.2s 後呼叫模型，完成時組字仍空才回 engineDidSuggest。預設 no-op。
    func engineDidAFMSuggest(context: String)
    /// `,,AFM<文字>` / `,,AFMR`：設定/清除會話級 AFM 語境（空字串 = 回預設）；platform 記憶體保存，deactivate 失效。預設 no-op。
    func engineDidAFMSetStyle(_ text: String)
    func engineDidPasteText(_ text: String)
    /// `,,AI <prompt>`：請平台非同步呼叫本機 LLM（macOS: /usr/bin/fm respond）。
    /// engine 不等待；完成後平台自行 commit 或 fallback 到剪貼簿。
    /// 預設實作為 no-op（iOS/Android 未支援時安全忽略）。
    func engineDidRequestLLM(_ prompt: String)
    /// `,,AI` 裸指令：請平台開獨立 prompt 輸入窗（inline 組字只能收 ASCII，
    /// 中文 prompt 需要真正的 text field）。`prefill` 為預填內容（preset 樣板；
    /// 平台端負責 {clip} 剪貼簿取代）。`ai` 為該 preset 的 AI 來源覆寫（可 nil）。
    /// 預設 no-op。
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?)
    /// `,,TR`：請平台用系統翻譯把剪貼簿文字翻成 target 語言（macOS 26+）。
    func engineDidRequestTranslation(target: String)
    /// `,,VA`：剪貼簿無文字但有圖片時，請平台以 Vision OCR 辨識後沿用貼上流程。
    func engineDidRequestClipboardOCR()
    /// `,,PR` 裸指令：請平台開 preset 選擇器（非互動預設 no-op）。
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)])
    /// `,,RP`：固定窗歸位——重置水平對齊為中央、垂直偏移回預設,並立即重排。
    /// 預設 no-op（無固定窗的平台安全忽略）。
    func engineDidRepositionPanel()
    /// `,,P`：請平台開自己的偏好設定 app（stable↔dev 由平台依 bundle ID 判斷）。
    func engineDidOpenPrefs()
}
extension InputEngineDelegate {
    func engineDidShowModeHint(_ text: String) { engineDidShowToast(text) }
    func engineDidAFMSuggest(context: String) {}
    func engineDidAFMSetStyle(_ text: String) {}
    func engineDidRequestLLM(_ prompt: String) {}
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?) {}
    func engineDidRequestTranslation(target: String) {}
    func engineDidRequestClipboardOCR() {}
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)]) {}
    func engineDidRepositionPanel() {}
    func engineDidOpenPrefs() {}
}

final class InputEngine {
    weak var delegate: InputEngineDelegate?

    let cinTable: CINTable
    let freqTracker: FreqTracker
    private let ranker: CandidateRanker
    private let zhuyinLookup: ZhuyinLookup
    private let suggestionEngine: SuggestionEngine
    private let prefs: IMEPreferences
    private let lock = NSRecursiveLock()

    private func sync<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    init(cinTable: CINTable? = nil,
         freqTracker: FreqTracker? = nil,
         zhuyinLookup: ZhuyinLookup = .shared,
         suggestionEngine: SuggestionEngine = .shared,
         wikiCorpus: WikiCorpus = .shared,
         prefs: IMEPreferences = DefaultPreferences.shared) {
        self.cinTable = cinTable ?? CINTable()
        self.freqTracker = freqTracker ?? FreqTracker()
        self.zhuyinLookup = zhuyinLookup
        self.suggestionEngine = suggestionEngine
        self.prefs = prefs
        self.ranker = CandidateRanker(wikiCorpus: wikiCorpus, prefs: prefs)
        DebugLog.log("YabomishKB: InputEngine init homophoneAutoExit=\(prefs.homophoneAutoExit)")
        CommaCommandRunner.reload()
        #if !MINIMAL
        UserSnippets.shared.reload()
        #endif
    }

    // MARK: - State

    private var _composing = ""
    private var _currentCandidates: [String] = []
    private var _currentSnippet: String?
    private var _isWildcard = false
    private var _isEnglishMode = false
    private var _lastCommitted = ""
    var _lastCommittedText: String { _lastCommitted }
    private var _prevCommitted = ""
    private var _recentCommitted = ""
    /// AFM 專用語境：保留最近 2 句（最多 64 字），句號不清、換行才清（與 trigram 的 _recentCommitted 分離）。
    private var _afmContext = ""

    // Same-sound
    private var _isSameSoundMode = false
    private var _sameSoundBase = ""

    // Zhuyin reverse lookup
    private var _isZhuyinMode = false
    private var _zhuyin = ZhuyinComposer()
    private var _lastZhuyinQuery = ""

    // Pinyin reverse lookup
    private var _isPinyinMode = false
    private var _pinyinSimplified = true
    private var _pinyinBuffer = ""

    // Pin mode: user picks candidates to fix their order
    private var _isPinMode = false
    private var _pinCode = ""
    private var _pinPicked: [String] = []

    // ,, command
    private var _commaCommandBuffer = ""
    private var _isInCommaCommand = false

    // Input mode
    enum InputMode: String { case t, s, sp, sl, ts, st, j }
    private var _inputMode: InputMode = .t
    static let modeLabels: [InputMode: String] = [
        .t: "繁中", .s: "簡中", .sp: "速", .sl: "慢",
        .ts: "繁→簡", .st: "簡→繁", .j: "日"
    ]

    // MARK: - Thread-safe public accessors

    var composing: String { sync { _composing } }
    /// AFM 只讀語境尾段（供 controller re-arm 精確比對；與 afmLastContext 同為 64 字上限）
    var afmContextText: String { sync { _afmContext } }
    var currentCandidates: [String] { sync { _currentCandidates } }
    var isEnglishMode: Bool { sync { _isEnglishMode } }
    var isZhuyinMode: Bool { sync { _isZhuyinMode } }
    var isPinyinMode: Bool { sync { _isPinyinMode } }
    var isSameSoundMode: Bool { sync { _isSameSoundMode } }
    var isInSpecialMode: Bool { sync { _isZhuyinMode || _isPinyinMode || _isSameSoundMode } }
    var inputMode: InputMode { sync { _inputMode } }
    var selKeys: [Character] { cinTable.selKeys }
    var currentModeLabel: String { sync { _modeLabel(for: _inputMode) } }
    var currentModeName: String { sync { _currentModeName } }

    func clearCandidates() { sync { _currentCandidates = [] } }
    func setCandidates(_ c: [String]) { sync { _currentCandidates = c } }

    /// 語料下載完成後重載聯想資料（網路版首次啟用）。
    /// 於引擎鎖內執行，避免與 suggest() 查詢競態；重讀耗時與啟動相當。
    func reloadSuggestionCorpus() { sync { suggestionEngine.reloadCorpus() } }

    /// Internal computed (called from within queue)
    private var _currentModeName: String {
        if _isZhuyinMode { return "zh" }
        if _isSameSoundMode { return "to" }
        return _inputMode.rawValue
    }

    private var _currentModeLabel: String {
        _modeLabel(for: _inputMode)
    }

    private func _modeLabel(for mode: InputMode) -> String {
        if _isEnglishMode { return "A" }
        if mode == .t { return "Yabo" }  // 與輸入法註冊名（loctable）一致
        return Self.modeLabels[mode] ?? "繁中"
    }

    // MARK: - Init

    func loadTable() {
        cinTable.reload()
    }

    // MARK: - Public API (called by KeyboardViewController)

    func handleLetter(_ char: String) { sync {
        _lastWasEmptySpace = false

        // Pin mode: letters build the code to pin
        if _isPinMode {
            _pinCode += char; _composing = "PIN:" + _pinCode
            let raw = cinTable.lookup(_pinCode)
            _currentCandidates = raw
            _notifyComposing(); _notifyCandidates(); return
        }

        // Same-sound mode: direct code input (no ' prefix)
        if _isSameSoundMode && _composing.isEmpty && _sameSoundBase.isEmpty {
            if char == "," {
                // Don't intercept comma — let ,, command system handle it
            } else if char >= "a" && char <= "z" || char == "*" {
                _composing = String(char)
                _refreshCandidates()
                _notifyComposing(); _notifyCandidates(); return
            }
        }

        if _composing == "," && char == "," {
            _isInCommaCommand = true; _commaCommandBuffer = ""; _composing = ",,"
            _notifyComposing(); return
        }

        // ,, command: collecting
        if _isInCommaCommand {
            _commaCommandBuffer += char; _composing = ",," + _commaCommandBuffer
            _notifyComposing(); return
        }

        let newComposing = _composing + char
        let maxLen = cinTable.maxCodeLength

        if newComposing.count > maxLen {
            // If the new (longer) code is itself a snippet or a snippet prefix,
            // keep typing instead of committing or resetting.
            #if !MINIMAL
            let isSnippetOrPrefix = UserSnippets.shared.expansion(for: newComposing) != nil || UserSnippets.shared.hasPrefix(newComposing)
            if isSnippetOrPrefix {
                _composing = newComposing
            } else if !_currentCandidates.isEmpty {
                _commitFirstCandidate()
                _composing = char; _isWildcard = false
            } else {
                _resetComposing(); return
            }
            #else
            if !_currentCandidates.isEmpty {
                _commitFirstCandidate()
                _composing = char; _isWildcard = false
            } else {
                _resetComposing(); return
            }
            #endif
        } else {
            _composing = newComposing
        }

        _refreshCandidates()

        if _currentCandidates.isEmpty && _composing.count >= cinTable.maxCodeLength && !_isWildcard {
            #if !MINIMAL
            if !UserSnippets.shared.hasPrefix(_composing) {
                _resetComposing(); return
            }
            #else
            _resetComposing(); return
            #endif
        }

        if prefs.autoCommit &&
           _currentCandidates.count == 1 && _composing.count >= 2 && !_canExtendCode(_composing) {
            _commitFirstCandidate(); return
        }

        _notifyComposing(); _notifyCandidates()
    } }

    private var _lastWasEmptySpace = false

    func handleSpace() { sync {
        if _composing.isEmpty { return }
        // Pin mode: space confirms the pinned order
        if _isPinMode {
            if !_pinCode.isEmpty && !_pinPicked.isEmpty {
                freqTracker.pin(code: _pinCode, chars: _pinPicked)
                delegate?.engineDidShowToast("已固定 \(_pinCode) → \(_pinPicked.joined())")
            } else if !_pinCode.isEmpty && _pinPicked.isEmpty {
                // No picks yet — treat as "show candidates"
                _notifyCandidates(); return
            }
            _isPinMode = false; _pinCode = ""; _pinPicked = []
            _resetComposing(); _currentCandidates = []; _notifyCandidates()
            delegate?.engineDidClearComposing(); return
        }
        // Double-space = escape (clear composing)
        if _lastWasEmptySpace && _currentCandidates.isEmpty {
            _lastWasEmptySpace = false
            _resetComposing(); delegate?.engineDidClearComposing(); return
        }
        _lastWasEmptySpace = _currentCandidates.isEmpty
        if _isInCommaCommand {
            if _commaCommandBuffer.isEmpty {
                _isInCommaCommand = false; _resetComposing()
                delegate?.engineDidCommit("\u{3000}"); return
            }
            _dispatchCommaCommand(); return
        }
        if _currentCandidates.isEmpty {
            _resetComposing(); delegate?.engineDidClearComposing(); return
        }
        _commitFirstCandidate()
    } }

    func handleBackspace() { sync {
        // Pin mode: backspace removes last picked char, or last code char, or exits
        if _isPinMode {
            if !_pinPicked.isEmpty {
                _pinPicked.removeLast()
                _composing = "PIN:" + _pinCode + (_pinPicked.isEmpty ? "" : " → " + _pinPicked.joined())
                _notifyComposing()
            } else if !_pinCode.isEmpty {
                _pinCode = String(_pinCode.dropLast())
                if _pinCode.isEmpty {
                    _isPinMode = false; _resetComposing()
                    delegate?.engineDidClearComposing()
                } else {
                    _composing = "PIN:" + _pinCode
                    _currentCandidates = cinTable.lookup(_pinCode)
                    _notifyComposing(); _notifyCandidates()
                }
            } else {
                _isPinMode = false; _resetComposing()
                delegate?.engineDidClearComposing()
            }
            return
        }
        if _isInCommaCommand {
            if _commaCommandBuffer.isEmpty {
                _isInCommaCommand = false; _composing = ","
                _notifyComposing()
            } else {
                _commaCommandBuffer = String(_commaCommandBuffer.dropLast())
                _composing = ",," + _commaCommandBuffer; _notifyComposing()
            }
            return
        }
        if _isZhuyinMode {
            if _currentCandidates.isEmpty && !_zhuyin.isEmpty {
                _backspaceZhuyin()
                if _zhuyin.isEmpty { delegate?.engineDidClearComposing() }
                else { delegate?.engineDidUpdateComposing(_zhuyin.buffer) }
            } else if !_currentCandidates.isEmpty {
                _currentCandidates = []; _notifyCandidates()
                delegate?.engineDidUpdateComposing(_zhuyin.buffer)
            }
            return
        }
        if _composing.isEmpty {
            if !_recentCommitted.isEmpty { _recentCommitted = String(_recentCommitted.dropLast()) }
            if !_afmContext.isEmpty { _afmContext = String(_afmContext.dropLast()) }
            if !_currentCandidates.isEmpty { _currentCandidates = []; _notifyCandidates() }
            delegate?.engineDidDeleteBack()
            return
        }
        _composing = String(_composing.dropLast())
        if _composing.isEmpty { _resetComposing() }
        else {
            _isWildcard = _composing.contains("*")
            _refreshCandidates(); _notifyComposing(); _notifyCandidates()
        }
    } }

    func handleEnter() { sync {
        if _isInCommaCommand { _dispatchCommaCommand(); return }
        if _isSameSoundMode && !_sameSoundBase.isEmpty {
            // Same-sound: Enter dismisses homophone candidates, stay in mode
            _sameSoundBase = ""; _composing = ""; _currentCandidates = []
            delegate?.engineDidClearComposing(); _notifyCandidates()
            return
        }
        // Pin mode: Enter dismisses without committing the PIN: label
        if _isPinMode {
            _isPinMode = false; _pinCode = ""; _pinPicked = []
            _resetComposing()
            return
        }
        if _composing.isEmpty { return }
        _commitText(_composing)
    } }

    func handleEscape() { sync {
        let wasSpecial = _isZhuyinMode || _isPinyinMode || _isSameSoundMode
        if _isPinMode { _isPinMode = false; _pinCode = ""; _pinPicked = [] }
        if _isInCommaCommand { _isInCommaCommand = false; _commaCommandBuffer = "" }
        if _isZhuyinMode { _isZhuyinMode = false; _clearZhuyinSlots() }
        if _isPinyinMode { _isPinyinMode = false; _pinyinBuffer = "" }
        _isSameSoundMode = false
        _currentCandidates = []; _notifyCandidates()
        _resetComposing()
        if wasSpecial { delegate?.engineDidShowModeHint(_currentModeLabel) }
    } }

    func handleWildcard() { sync {
        guard !_composing.isEmpty else { return }
        _composing += "*"; _isWildcard = true
        _currentCandidates = cinTable.wildcardLookup(_composing)
        _notifyComposing(); _notifyCandidates()
    } }

    func selectCandidate(at index: Int) { sync {
        DebugLog.log("YabomishKB: selectCandidate idx=\(index) count=\(_currentCandidates.count) composing='\(_composing)' zhuyin=\(_isZhuyinMode ? 1 : 0)")
        guard index < _currentCandidates.count else { return }
        // Pin mode: pick candidate into pinned list
        if _isPinMode && !_pinCode.isEmpty {
            let ch = _currentCandidates[index]
            if !_pinPicked.contains(ch) {
                _pinPicked.append(ch)
                _composing = "PIN:" + _pinCode + " → " + _pinPicked.joined()
                _notifyComposing()
            }
            return
        }
        if _isZhuyinMode {
            let full = _currentCandidates[index]
            let char = String(full.prefix(1))
            let codes = cinTable.reverseLookup(char)
            _recordLookup(mode: "zh", query: _lastZhuyinQuery, char: char, codes: codes)
            _commitText(char)
            if !codes.isEmpty { delegate?.engineDidShowCodeHint("\(char) → \(codes.joined(separator: " / "))", duration: 3.0) }
            _clearZhuyinSlots(); _currentCandidates = []; _notifyCandidates()
            // Auto-exit zhuyin after committing
            _exitZhuyinModeImpl()
        } else if _isSameSoundMode && !_sameSoundBase.isEmpty {
            // Same-sound step 2: user picked a homophone
            let char = _currentCandidates[index]
            let codes = cinTable.reverseLookup(char)
            _recordLookup(mode: "to", query: _sameSoundBase, char: char, codes: codes)
            DebugLog.log("YabomishKB: sameSound selectCandidate autoExit=\(prefs.homophoneAutoExit) base='\(_sameSoundBase)' char='\(char)'")
            delegate?.engineDidCommit(_outputText(char))
            // 同音 step 2 只更新 AFM 語境、不觸發 AFM：同音候選是反查結果而非連續組字，
            // 以其續寫會汙染語境（且 _commitText 路徑同樣以 !_isSameSoundMode 排除觸發）。
            recordCommitForAFM(char)
            if !codes.isEmpty { delegate?.engineDidShowCodeHint("\(char) → \(codes.joined(separator: " / "))", duration: 3.0) }
            _sameSoundBase = ""; _composing = ""; _currentCandidates = []
            if prefs.homophoneAutoExit {
                _isSameSoundMode = false
                delegate?.engineDidShowModeHint(_currentModeLabel)
            }
            DebugLog.log("YabomishKB: sameSound after select isSameSound=\(_isSameSoundMode)")
            delegate?.engineDidClearComposing(); _notifyCandidates()
        } else if _composing.isEmpty {
            // Bigram suggestion — commit directly
            _commitText(_currentCandidates[index])
        } else {
            #if !MINIMAL
            if index == 0, let snippet = _currentSnippet {
                _commitSnippet(snippet)
            } else {
                _commitText(_currentCandidates[index])
            }
            #else
            _commitText(_currentCandidates[index])
            #endif
        }
    } }
    func handleVRSF(_ char: String) -> Bool { sync {
        guard !_isPinMode else { return false }
        let map: [(String, Int)] = [("v", 1), ("r", 2), ("s", 3), ("f", 4)]
        for (letter, idx) in map {
            if char == letter && _currentCandidates.count > idx && !cinTable.hasPrefix(_composing + letter) {
                _commitText(_currentCandidates[idx]); return true
            }
        }
        return false
    } }

    func toggleEnglishMode() { sync {
        _isEnglishMode.toggle()
        if !_isEnglishMode { /* switching back to Chinese */ }
        _resetComposing()
        delegate?.engineDidShowModeHint(_currentModeLabel)
    } }

    /// 設定英文模式（idempotent）。`setValue(_:forTag:)` 收到 menu bar
    /// input mode 選擇時呼叫；Shift 快按仍走 toggleEnglishMode()。
    func setEnglishMode(_ on: Bool) { sync {
        guard _isEnglishMode != on else { return }
        _isEnglishMode = on
        _resetComposing()
        delegate?.engineDidShowModeHint(_currentModeLabel)
    } }

    /// 英文聯想 marked 前綴切回中文時回填 CIN 組字（模式切換緩衝交接）。
    /// 只接受一般中文模式（非特殊模式）、ASCII 字母且不超過字表最大碼長；
    /// 不自動送字，只顯示 marked 字碼與候選窗，讓使用者接續選字。
    @discardableResult
    func adoptComposingCode(_ raw: String) -> Bool { sync {
        guard !_isEnglishMode, !_isZhuyinMode, !_isPinyinMode, !_isSameSoundMode,
              !_isPinMode, !_isInCommaCommand else { return false }
        guard let code = ModeSwitchHandoff.chineseCode(fromEnglishPrefix: raw,
                                                       maxLength: cinTable.maxCodeLength) else {
            return false
        }
        _composing = code
        _isWildcard = false
        _currentSnippet = nil
        _lastWasEmptySpace = false
        _refreshCandidates()
        _notifyComposing()
        _notifyCandidates()
        return true
    } }

    func exitZhuyinMode() { sync {
        _exitZhuyinModeImpl()
    } }

    private func _exitZhuyinModeImpl() {
        guard _isZhuyinMode else { return }
        _isZhuyinMode = false
        _clearZhuyinSlots(); _currentCandidates = []; _notifyCandidates()
        delegate?.engineDidShowModeHint(_currentModeLabel)
    }

    // MARK: - Pinyin lookup

    func exitPinyinMode() { sync {
        _isPinyinMode = false; _pinyinBuffer = ""
        _currentCandidates = []; _notifyCandidates()
        delegate?.engineDidClearComposing()
    } }

    func handlePinyinLetter(_ ch: String) { sync {
        guard _isPinyinMode else { return }
        _pinyinBuffer += ch
        _composing = _pinyinBuffer
        _notifyComposing()
    } }

    func handlePinyinTone(_ tone: Int) { sync {
        _handlePinyinToneImpl(tone)
    } }

    func handlePinyinSpace() { sync {
        guard _isPinyinMode else { return }
        if !_pinyinBuffer.isEmpty { _handlePinyinToneImpl(1) }
    } }

    func handlePinyinBackspace() { sync {
        guard _isPinyinMode else { return }
        if !_currentCandidates.isEmpty {
            _currentCandidates = []; _notifyCandidates()
            _composing = _pinyinBuffer; _notifyComposing()
        } else if !_pinyinBuffer.isEmpty {
            _pinyinBuffer = String(_pinyinBuffer.dropLast())
            _composing = _pinyinBuffer; _notifyComposing()
            if _pinyinBuffer.isEmpty { delegate?.engineDidClearComposing() }
        }
    } }

    func handlePinyinEscape() { sync {
        guard _isPinyinMode else { return }
        if !_pinyinBuffer.isEmpty || !_currentCandidates.isEmpty {
            _pinyinBuffer = ""; _currentCandidates = []; _notifyCandidates()
            delegate?.engineDidClearComposing()
        } else {
            _isPinyinMode = false; _pinyinBuffer = ""
            _currentCandidates = []; _notifyCandidates()
            delegate?.engineDidClearComposing()
            delegate?.engineDidShowModeHint(_currentModeLabel)
        }
    } }

    func selectPinyinCandidate(at index: Int) { sync {
        guard _isPinyinMode, index < _currentCandidates.count else { return }
        let entry = _currentCandidates[index]
        let char = String(entry.prefix(1))
        delegate?.engineDidCommit(_outputText(char))
        // 拼音反查選字只更新 AFM 語境、不觸發 AFM（理由同同音 step 2：反查字非連續組字結果）。
        recordCommitForAFM(char)
        let codes = cinTable.reverseLookup(char)
        _recordLookup(mode: _pinyinSimplified ? "pys" : "pyt", query: _composing, char: char, codes: codes)
        if !codes.isEmpty { delegate?.engineDidShowToast("\(char) → \(codes.joined(separator: " / "))") }
        _pinyinBuffer = ""; _currentCandidates = []; _notifyCandidates()
        delegate?.engineDidClearComposing()
    } }

    // MARK: - Zhuyin

    func handleZhuyinSymbol(_ zy: String) { sync {
        guard _zhuyin.input(zy) else { return }
        delegate?.engineDidUpdateComposing(_zhuyin.buffer)
    } }

    func handleZhuyinTone(_ tone: String) { sync {
        guard !_zhuyin.isEmpty else { return }
        let zhuyin = tone == "˙" ? "˙" + _zhuyin.buffer : _zhuyin.buffer + tone
        _zhuyinLookup(zhuyin)
    } }

    func handleZhuyinSpace() { sync {
        guard !_zhuyin.isEmpty else { return }
        _zhuyinLookup(_zhuyin.buffer)  // tone 1
    } }

    private func _zhuyinLookup(_ zhuyin: String) {
        _lastZhuyinQuery = zhuyin
        let raw = zhuyinLookup.charsForZhuyin(zhuyin)
        guard !raw.isEmpty else { return }
        let chars = zhuyinLookup.sortByFreq(raw, prevChar: _prevCommitted, curZhuyin: zhuyin)
        _currentCandidates = chars.map { char in
            let codes = cinTable.reverseLookup(char)
            return codes.isEmpty ? char : "\(char) \(codes.joined(separator: "/"))"
        }
        delegate?.engineDidUpdateComposing(zhuyin)
        _notifyCandidates()
    }

    private func _clearZhuyinSlots() {
        _zhuyin.clear(); _lastZhuyinQuery = ""
    }

    private func _backspaceZhuyin() {
        _zhuyin.backspace()
    }
    // MARK: - Same-Sound

    private func _handleSameSound() {
        let results = zhuyinLookup.lookup(_sameSoundBase)
        DebugLog.log("YabomishKB: handleSameSound base=\(_sameSoundBase) results=\(results.count)")
        guard let first = results.first else { _resetComposing(); return }
        _currentCandidates = zhuyinLookup.sortByFreq(first.chars)
        _composing = _sameSoundBase
        delegate?.engineDidUpdateComposing("\(_sameSoundBase)[\(first.zhuyin)]")
        _notifyCandidates()
    }

    /// 輸出層轉換:文件空間(送出文字)套 outputSimplified。
    /// 所有「直接 engineDidCommit」的路徑(同音 step2/拼音反查/,,LH 傾倒)
    /// 必須經此——繞過會造成輸出繁簡混雜(review F1)。
    private func _outputText(_ text: String) -> String {
        guard prefs.outputSimplified else { return text }
        let t2s = cinTable.t2s
        return text.map { t2s[String($0)] ?? String($0) }.joined()
    }

    // MARK: - ,, Command

    private func _dispatchCommaCommand() {
        let raw = _commaCommandBuffer
        let cmd = raw.lowercased()
        _isInCommaCommand = false; _commaCommandBuffer = ""
        _resetComposing()
        // `,,TR` 家族先於自訂條目與其他分支：`,,TR` 用設定值，`,,TR<lang>` 用本次指定語言。
        if cmd == "tr" || cmd.hasPrefix("tr") {
            if cmd == "tr" {
                delegate?.engineDidRequestTranslation(target: YabomishPrefs.translationTargetLanguage)
            } else {
                let suffix = String(raw.dropFirst(2))
                if let target = TranslationSupport.commandTarget(for: suffix,
                                                                 customCommands: YabomishPrefs.translationCustomCommands) {
                    delegate?.engineDidRequestTranslation(target: target)
                } else {
                    delegate?.engineDidShowToast("未知翻譯目標：,,\(raw.uppercased())（內建：\(TranslationSupport.commandTargetHint)；自定義別名請到 設定 → 輸入）")
                }
            }
            return
        }
        // 完整自訂名優先（只對 pr、ai 前綴）：commands.json 精確命中 text／shell／open／hermes 條目時，
        // 先於下面的 pr、ai 分支派送（例如 text 條目 prod）。內建碼、模式碼與 x、unpin 家族仍先於自訂條目，
        // 判斷見 CommaCommandRunner.customOverridesBuiltin。
        if CommaCommandRunner.customOverridesBuiltin(cmd) {
            if !_dispatchExecutableEntry(cmd) {
                delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤")
            }
            return
        }
        #if !MINIMAL
        // ,,PR → prompt preset 選擇器；,,PR<key><input> 直接解析 preset。
        // 注意要先於 ,,AI 判斷（"pr…" 不含 "ai" 前綴，但順序可讀性為重），
        // 也先於 ,,P（cmd=="p" 是精確比對，不衝突）。
        // variant-matrix llm-commands: nano 離線承諾,LLM/preset/AFM 語境家族編譯期剔除。
        if cmd.hasPrefix("pr") {
            let sub = String(raw.dropFirst(2))
            if sub.isEmpty {
                delegate?.engineDidOpenPresetPicker(CommaCommandRunner.presets)
            } else if let hit = CommaCommandRunner.resolvePreset(sub),
                      let template = hit.command.prompt {
                let filled = template.replacingOccurrences(of: "{input}",
                                                         with: hit.rest.trimmingCharacters(in: .whitespaces))
                delegate?.engineDidOpenLLMPrompt(prefill: filled, ai: hit.command.ai)
            } else {
                // 未知碼 → 開選單當 fallback（比吐一行錯誤有用——清單本身就是答案）
                delegate?.engineDidShowToast("無此 preset：\(sub)")
                delegate?.engineDidOpenPresetPicker(CommaCommandRunner.presets)
            }
            return
        }
        // ,,AFMR / ,,AFM<文字>：會話級 AFM 語境（platform 記憶體保存，deactivate 失效）。
        // inline 組字只能收 ASCII，中文語境需以 ,,AFM 開窗輸入（見 engineDidOpenLLMPrompt 路徑之外的專用提示）。
        if cmd == "afmr" {
            // AFM 未開啟時明確提示（不靜默重置——,,AFMR 在未啟用時本無效果，toast 讓使用者知道要先去設定開啟）
            guard prefs.afmSuggest else {
                delegate?.engineDidShowToast("AFM 未開啟（設定 → 聯想）"); return
            }
            delegate?.engineDidAFMSetStyle("")
            delegate?.engineDidShowToast("AFM 語境已回預設")
            return
        }
        if cmd.hasPrefix("afm") {
            guard prefs.afmSuggest else {
                delegate?.engineDidShowToast("AFM 未開啟（設定 → 聯想）"); return
            }
            let inline = String(raw.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            if !inline.isEmpty {
                delegate?.engineDidAFMSetStyle(inline)
                delegate?.engineDidShowToast("AFM 語境：\(String(inline.prefix(20)))")
            } else {
                delegate?.engineDidShowToast("AFM 語境：打 ,,AFM<文字> 設定（中文請用浮動窗 ,,AI 路徑輸入後貼上），,,AFMR 回預設")
            }
            return
        }
        // ,,AI → 開獨立 prompt 浮動窗（可打中文，inline 組字只能收 ASCII）；
        // ,,AI<prompt> 保留直寫：有內容直接送、空內容開窗。
        if cmd.hasPrefix("ai") {
            let inline = String(raw.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if !inline.isEmpty {
                // 生成中 toast 由 controller 端 showModeToast 發（mode-aware 文案），
                // 這裡不重複——會兩連閃。
                delegate?.engineDidRequestLLM(inline)
            } else {
                delegate?.engineDidOpenLLMPrompt(prefill: "", ai: nil)
            }
            return
        }
        #endif
        #if !MINIMAL
        let modeMap = CommaCommandHelp.modeMap
        #endif
        if cmd == "rs" { freqTracker.reset(); delegate?.engineDidShowToast("字頻已重置"); return }
        if cmd == "rp" {
            // 固定窗歸位中央:重置對齊/偏移偏好並立即重排（controller 端實作）
            delegate?.engineDidRepositionPanel()
            delegate?.engineDidShowToast("候選窗已歸位（中央）")
            return
        }
        if cmd == "lh" {
            let entries = freqTracker.recentLookups(limit: 20)
            guard !entries.isEmpty else {
                delegate?.engineDidShowToast("查字歷史：空白"); return
            }
            var lines = ["查字歷史（最近 \(entries.count) 筆，新→舊；,,RH 清除）"]
            for (i, e) in entries.enumerated() {
                lines.append("\(i + 1). \(e.char) \(e.code)" + (e.query.isEmpty ? "" : " ←\(e.query)"))
            }
            let dumpText = lines.joined(separator: "\n")
            delegate?.engineDidCommit(_outputText(dumpText))
            recordCommitForAFM(dumpText)  // 多行傾倒含換行 → AFM 語境依規則清空
            return
        }
        if cmd == "rh" { freqTracker.clearLookups(); delegate?.engineDidShowToast("查字歷史已清除"); return }
        if cmd == "rl" {
            // 說明文字自始宣稱 ,,RL 可用；與 AppDelegate 的 reloadTables
            // 觀察者執行同一組重載（reload 已把編譯移到鎖外，不阻塞打字）
            cinTable.reload()
            CommaCommandRunner.reload()
            #if !MINIMAL
            UserSnippets.shared.reload()
            #endif
            delegate?.engineDidShowToast("已重載字表與自訂指令")
            return
        }
        if cmd == "pin" {
            _isZhuyinMode = false; _clearZhuyinSlots()
            _isSameSoundMode = false; _sameSoundBase = ""
            _isPinyinMode = false; _pinyinBuffer = ""
            _isPinMode = true; _pinCode = ""; _pinPicked = []
            _composing = "PIN:"; _currentCandidates = []
            _notifyComposing(); _notifyCandidates()
            delegate?.engineDidShowToast("固定排序：輸入碼→選字→空白確認")
            return
        }
        if cmd.hasPrefix("unpin") {
            let arg = String(cmd.dropFirst(5))  // e.g. "unpina" → "a"
            if arg.isEmpty {
                delegate?.engineDidShowToast("用法：,,UNPIN + 碼（如 ,,UNPINa）")
            } else if freqTracker.pinnedChars(forCode: arg) != nil {
                freqTracker.unpin(code: arg)
                delegate?.engineDidShowToast("已解除 \(arg) 的固定排序")
            } else {
                delegate?.engineDidShowToast("\(arg) 無固定排序")
            }
            return
        }
        #if !MINIMAL
        if cmd == "sg" {
            let on = !YabomishPrefs.suggestEnabled
            YabomishPrefs.suggestEnabled = on
            delegate?.engineDidShowToast(on ? "聯想 ON" : "聯想 OFF"); return
        }
        if cmd == "fm" {
            let on = !YabomishPrefs.afmSuggest
            YabomishPrefs.afmSuggest = on
            YabomishPrefs.postPrefsChanged()
            delegate?.engineDidShowToast(on ? "AFM 補句 ON" : "AFM 補句 OFF")
            if on { maybeTriggerAFM() }
            return
        }
        if cmd.hasPrefix("x") {
            let sub = String(cmd.dropFirst())
            if let result = ContextProfileCommands.dispatch(sub: sub) {
                if let mode = result.inputMode { _inputMode = mode }
                delegate?.engineDidShowToast(result.toast)
                return
            }
        }
        #endif
        // ── 剪貼簿處理 ,,v 系列 ──
        if cmd == "v" || cmd == "vt" || cmd == "vs" || cmd == "va" {
            guard let text = ClipboardProcessor.plainText(), !text.isEmpty else {
                #if os(macOS)
                if cmd == "va" && ClipboardProcessor.hasImage() {
                    delegate?.engineDidRequestClipboardOCR()
                    return
                }
                #endif
                delegate?.engineDidShowToast("剪貼簿為空"); return
            }
            let result: String
            switch cmd {
            case "vt":  result = ClipboardProcessor.toTraditional(text)
            case "vs":  result = ClipboardProcessor.toSimplifiedWithTaiwanTerms(text)
            case "va":
                let auto = ClipboardProcessor.autoConvert(text)
                result = auto.text
                delegate?.engineDidShowToast(auto.action.toast)
            default:    result = text
            }
            delegate?.engineDidPasteText(result); return
        }
        if cmd == "c" { delegate?.engineDidShowToast(_currentModeLabel); return }
        #if os(macOS)
        // ,,B/,,F：app 啟動歷史的前進後退（自有 MRU，比 Cmd+Tab 點按強，零權限）
        if cmd == "b" {
            let name = AppSwitchTracker.shared.back()
            delegate?.engineDidShowToast(name != nil ? "→ \(name!)" : "無更早的 app 記錄")
            return
        }
        if cmd == "f" {
            let name = AppSwitchTracker.shared.forward()
            delegate?.engineDidShowToast(name != nil ? "→ \(name!)" : "已是最近切換的 app")
            return
        }
        #endif
        if cmd == "p" {
            // 偏好程式路徑由平台解析（macOS: stable↔dev prefs app）；
            // 集中走 delegate，跟選單「偏好設定⋯」共用同一條路。
            delegate?.engineDidOpenPrefs()
            return
        }
        #if !MINIMAL
        // variant-matrix zhuyin-input: nano 單一嘸蝦米焦點,注音模式編譯期剔除。
        if cmd == "zh" {
            _isZhuyinMode.toggle()
            if _isZhuyinMode {
                _isSameSoundMode = false; _sameSoundBase = ""
                _isPinyinMode = false; _pinyinBuffer = ""
            }
            delegate?.engineDidShowModeHint(_isZhuyinMode ? "注" : _currentModeLabel)
            if !_isZhuyinMode { _clearZhuyinSlots(); _currentCandidates = []; _notifyCandidates() }
            return
        }
        #endif
        if cmd == "h" {
            #if MINIMAL
            let suggestCommands = false
            #else
            let suggestCommands = true
            #endif
            let helpText = CommaCommandHelp.helpText(suggestCommands: suggestCommands)
            delegate?.engineDidCommit(helpText)
            recordCommitForAFM(helpText)  // 多行說明含換行 → AFM 語境依規則清空
            return
        }
        #if !MINIMAL
        // variant-matrix pinyin-input: 拼音模式編譯期剔除。
        if cmd == "pys" || cmd == "pyt" {
            let entering = !_isPinyinMode || (cmd == "pys") != _pinyinSimplified
            if entering {
                _isPinyinMode = true; _pinyinSimplified = (cmd == "pys")
                _isZhuyinMode = false; _clearZhuyinSlots()
                _isSameSoundMode = false; _sameSoundBase = ""
                _pinyinBuffer = ""; _currentCandidates = []; _notifyCandidates()
                delegate?.engineDidShowModeHint(cmd == "pys" ? "拼簡" : "拼繁")
            } else {
                _isPinyinMode = false; _pinyinBuffer = ""
                _currentCandidates = []; _notifyCandidates()
                delegate?.engineDidClearComposing()
                delegate?.engineDidShowModeHint(_currentModeLabel)
            }
            return
        }
        #endif
        #if !MINIMAL
        // variant-matrix same-sound: 同音字模式(依賴 ZhuyinLookup)編譯期剔除。
        if cmd == "to" {
            _isSameSoundMode.toggle()
            if _isSameSoundMode {
                _isZhuyinMode = false; _clearZhuyinSlots()
                _isPinyinMode = false; _pinyinBuffer = ""
                _sameSoundBase = ""; _composing = ""
                delegate?.engineDidClearComposing()
                delegate?.engineDidShowModeHint("同音字模式：打碼送字後列同音字")
            } else {
                _sameSoundBase = ""; _composing = ""
                delegate?.engineDidClearComposing()
                _currentCandidates = []; _notifyCandidates()
                delegate?.engineDidShowModeHint(_currentModeLabel)
            }
            return
        }
        #endif
        // ── 模式碼 t/s/sp/sl/ts/st/j：先於 commands.json 與 preset。
        // 自訂條目無法覆蓋：text 條目 t 不會蓋掉 ,,T，preset s 不會吃掉 ,,SP。
        #if !MINIMAL
        // variant-matrix input-modes-7: 七模式切換編譯期剔除(nano 單一模式)。
        if let mode = modeMap[cmd] {
            // 清除所有查詢模式旗標
            _isZhuyinMode = false; _clearZhuyinSlots()
            _isSameSoundMode = false; _sameSoundBase = ""
            _isPinyinMode = false; _pinyinBuffer = ""
            _isPinMode = false; _pinCode = ""; _pinPicked = []
            _currentCandidates = []; _notifyCandidates()
            _inputMode = mode
            delegate?.engineDidShowModeHint(_modeLabel(for: mode))
            return
        }
        #endif
        // ── 外部指令 commands.json 的 text／shell／open／hermes：不以 x、unpin 開頭的非保留名稱已在早期分派處理。
        // MINIMAL 編譯沒有 x 家族內建，x 開頭的同名條目在這裡派送（完整版的 x 分支一律先回傳，走不到這裡）。
        if !CommaCommandRunner.isReservedToken(cmd), CommaCommandRunner.isExecutableEntry(cmd) {
            if !_dispatchExecutableEntry(cmd) {
                delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤")
            }
            return
        }
        #if !MINIMAL
        // ── 這裡只剩 preset 型別：,,IG 或 ,,IG〈補打〉，最長 key 前綴比對、殘餘代入 {input}。
        // 保留字不做前綴比對，preset "s" 不會吃掉 ,,SP。
        // variant-matrix llm-commands: preset fallback 亦屬 LLM 家族,編譯期剔除。
        if !CommaCommandRunner.isReservedToken(cmd),
           let hit = CommaCommandRunner.resolvePreset(cmd),
           let template = hit.command.prompt {
            let filled = template.replacingOccurrences(
                of: "{input}", with: hit.rest.trimmingCharacters(in: .whitespaces))
            delegate?.engineDidOpenLLMPrompt(prefill: filled, ai: hit.command.ai)
            return
        }
        #endif
        // 指令存在但殘缺（preset 缺 prompt、未知型別）→ 報錯
        if !CommaCommandRunner.isReservedToken(cmd), CommaCommandRunner.commands[cmd] != nil {
            delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤"); return
        }
        delegate?.engineDidShowToast("未知命令 ,,\(cmd.uppercased())\n輸入 ,,H 查看說明")
    }

    /// commands.json 的 text／shell／open／hermes 條目派送。回傳 false 表示條目殘缺，由呼叫端報錯。
    private func _dispatchExecutableEntry(_ cmd: String) -> Bool {
        if let expanded = CommaCommandRunner.expandText(cmd) {
            delegate?.engineDidCommit(expanded)
            return true
        }
        return CommaCommandRunner.tryExecute(cmd, toast: { [weak self] msg in
            DispatchQueue.main.async { self?.delegate?.engineDidShowToast(msg) }
        }, deliver: { [weak self] text in
            DispatchQueue.main.async { self?.delegate?.engineDidPasteText(text) }
        })
    }

    /// Switch to a named mode (used by space-swipe cycle). Returns the display label.
    @discardableResult
    func switchToMode(_ name: String) -> String { sync {
        let modeMap = CommaCommandHelp.modeMap
        if name == "zh" {
            if !_isZhuyinMode { _isZhuyinMode = true; _clearZhuyinSlots() }
            _isSameSoundMode = false; _sameSoundBase = ""; _composing = ""
            delegate?.engineDidShowModeHint("注")
            return "注"
        }
        if name == "to" {
            if !_isSameSoundMode {
                _isSameSoundMode = true; _sameSoundBase = ""; _composing = ""
                delegate?.engineDidClearComposing()
            }
            if _isZhuyinMode { _exitZhuyinModeImpl() }
            delegate?.engineDidShowModeHint("同音字模式")
            return "同"
        }
        // Regular input mode
        if _isZhuyinMode { _isZhuyinMode = false; _clearZhuyinSlots(); _currentCandidates = []; _notifyCandidates() }
        if _isSameSoundMode { _isSameSoundMode = false; _sameSoundBase = ""; _composing = "" }
        if let mode = modeMap[name] {
            _inputMode = mode
            let label = _modeLabel(for: mode)
            delegate?.engineDidShowModeHint(label)
            return label
        }
        return ""
    } }

    // MARK: - Internal impl (called from within queue, no locking)

    private func _handlePinyinToneImpl(_ tone: Int) {
        guard _isPinyinMode, !_pinyinBuffer.isEmpty else { return }
        let pinyin = _pinyinBuffer + "\(tone)"
        let chars = zhuyinLookup.charsForPinyin(pinyin)
        guard !chars.isEmpty else { return }
        let display: [String]
        if _pinyinSimplified {
            let t2s = cinTable.t2s
            var seen = Set<String>()
            display = chars.compactMap { c in
                let s = t2s[c] ?? c; return seen.insert(s).inserted ? s : nil
            }
        } else { display = chars }
        _currentCandidates = display.map { c in
            let codes = cinTable.reverseLookup(c)
            return codes.isEmpty ? c : "\(c) \(codes.joined(separator: "/"))"
        }
        _composing = pinyin; _notifyComposing(); _notifyCandidates()
    }

    // MARK: - Internal

    private func _canExtendCode(_ code: String) -> Bool {
        #if !MINIMAL
        return !cinTable.validNextKeys(after: code).isEmpty || UserSnippets.shared.hasPrefix(code)
        #else
        return !cinTable.validNextKeys(after: code).isEmpty
        #endif
    }

    private func _refreshCandidates() {
        _currentSnippet = nil
        let code = _composing
        if _inputMode == .j {
            _currentCandidates = cinTable.lookup(code + ",") + cinTable.lookup(code + ".")
            #if !MINIMAL
            _appendSnippetIfNeeded()
            #endif
            return
        }
        let raw = _isWildcard ? cinTable.wildcardLookup(code) : cinTable.lookup(code)
        _currentCandidates = ranker.rank(raw: raw, code: code, prev: _lastCommitted,
                                         mode: _inputMode, cinTable: cinTable, freqTracker: freqTracker)

        // Fuzzy match: if no candidates, try adjacent-key substitution
        if _currentCandidates.isEmpty && !_isWildcard && code.count >= 2 && prefs.fuzzyMatch {
            let fuzzyRaw = ranker.fuzzyLookup(code, cinTable: cinTable)
            _currentCandidates = ranker.rank(raw: fuzzyRaw, code: code, prev: _lastCommitted,
                                             mode: _inputMode, cinTable: cinTable, freqTracker: freqTracker,
                                             fuzzy: true)
        }

        #if !MINIMAL
        _appendSnippetIfNeeded()
        #endif
    }

    #if !MINIMAL
    private func _appendSnippetIfNeeded() {
        let code = _composing
        guard !code.isEmpty, let display = UserSnippets.shared.display(for: code) else { return }
        _currentSnippet = UserSnippets.shared.expansion(for: code)
        _currentCandidates.insert(display, at: 0)
    }
    #endif

    private static let punctuationPairs: [String: String] = [
        "「": "」", "（": "）", "『": "』", "【": "】", "《": "》", "〈": "〉",
    ]

    /// 查字歷史：反查模式（注音/同音/拼音）選字送出時記錄——這些字就是「不會拆碼的字」。
    private func _recordLookup(mode: String, query: String, char: String, codes: [String]) {
        freqTracker.recordLookup(mode: mode, query: query, char: char, code: codes.joined(separator: "/"))
        DebugLog.log("YabomishKB: lookupHistory \(mode) '\(query)' → \(char) \(codes.joined(separator: "/"))")
    }

    /// AFM 語境記帳（所有送字路徑共用同一規則）：跨句保留（句號不清），僅換行清空，上限 64 字。
    private func recordCommitForAFM(_ text: String) {
        if text.contains("\n") { _afmContext = "" } else { _afmContext += text }
        if _afmContext.count > 64 { _afmContext = String(_afmContext.suffix(64)) }
    }

    /// AFM 觸發閘門：與 _commitText 原有條件一致；英數模式預設排除,
    /// afmInEnglishMode(POC opt-in)開啟時放行。必須在引擎鎖內呼叫。
    private func maybeTriggerAFM() {
        #if !MINIMAL
        let pass = prefs.afmSuggest && !_isSameSoundMode && !_isZhuyinMode && (!_isEnglishMode || prefs.afmInEnglishMode)
        DebugLog.log("AFM trig pass=\(pass) afm=\(prefs.afmSuggest) eng=\(_isEnglishMode) engOK=\(prefs.afmInEnglishMode) zhuyin=\(_isZhuyinMode) ss=\(_isSameSoundMode) ctx='\(_afmContext.suffix(30))'")
        if pass {
            delegate?.engineDidAFMSuggest(context: _afmContext)
        }
        #endif
    }

    /// 外部直送記帳（controller 不經引擎的 insertText 路徑：英數模式/暫時英文）。
    /// 文件一致性修正：混打英文後中文 AFM 語境不再缺字；觸發派送仍由內部閘決定。
    /// MINIMAL 無 AFM,記帳退化为無效但無害的字串 append(maybeTriggerAFM 自閘)。
    func recordExternalCommitForAFM(_ text: String) { sync {
        guard !text.isEmpty else { return }
        recordCommitForAFM(text)
        maybeTriggerAFM()
    } }

    private func _commitText(_ text: String) {
        DebugLog.log("YabomishKB: commitText='\(text)' composing='\(_composing)' sameSound=\(_isSameSoundMode ? 1 : 0)")
        // Same-sound step 2 via Space/VRSF — 這條路不經過 selectCandidate 分支，補記查字歷史
        if _isSameSoundMode && !_sameSoundBase.isEmpty,
           text.count == 1, _currentCandidates.contains(text) {
            _recordLookup(mode: "to", query: _sameSoundBase, char: text,
                          codes: cinTable.reverseLookup(text))
        }
        // Same-sound step 1 → step 2
        if _isSameSoundMode && _sameSoundBase.isEmpty && text.count == 1 {
            let results = zhuyinLookup.lookup(text)
            DebugLog.log("YabomishKB: sameSound lookup char=\(text) results=\(results.count)")
            if !results.isEmpty {
                _sameSoundBase = text
                DebugLog.log("YabomishKB: sameSound base=\(text) zhuyin=\(results.first?.zhuyin ?? "?") chars=\(results.first?.chars.count ?? 0)")
                _handleSameSound(); return
            }
        }

        // 輸出簡體（variant-matrix output-conversion）：只轉送出層,
        // 內部候選/頻率/語境追蹤一律留在原字空間——學習與字表一致。
        let outText = _outputText(text)
        // Punctuation pairing: iOS default on, macOS default off
        if prefs.punctuationPairing, text.count == 1, let right = Self.punctuationPairs[text] {
            delegate?.engineDidCommitPair(outText, right)
        } else {
            delegate?.engineDidCommit(outText)
        }
        if !_composing.isEmpty && !_isSameSoundMode {
            freqTracker.record(code: _composing, char: text)
            freqTracker.recordBigram(prev: _lastCommitted, char: text)
            if !_prevCommitted.isEmpty {
                freqTracker.recordTrigram(prev2: _prevCommitted, prev1: _lastCommitted, char: text)
            }
            freqTracker.saveIfNeeded()
        }
        // Domain context tracking
        ranker.updateDomainContext(text)

        _prevCommitted = _lastCommitted
        _lastCommitted = text.count == 1 ? text : String(text.suffix(1))

        // Track recent committed text (for trigram + NER)
        _recentCommitted += text
        if _recentCommitted.count > 10 { _recentCommitted = String(_recentCommitted.suffix(10)) }
        let sentenceEnders: Set<Character> = ["。", "！", "？", ".", "!", "?", "\n", "；", ";"]
        if let last = text.last, sentenceEnders.contains(last) { _recentCommitted = "" }
        recordCommitForAFM(text)

        _composing = ""; _currentCandidates = []
        _isWildcard = false
        if _isSameSoundMode {
            // Stay in same-sound mode — reset for next character
            _sameSoundBase = ""; _composing = ""
            if prefs.homophoneAutoExit {
                _isSameSoundMode = false
                delegate?.engineDidShowModeHint(_currentModeLabel)
            }
            DebugLog.log("YabomishKB: commitText sameSound after isSameSound=\(_isSameSoundMode) autoExit=\(prefs.homophoneAutoExit)")
            delegate?.engineDidClearComposing()
        } else {
            _sameSoundBase = ""
        }
        _notifyCandidates()

        if text.count == 1 && prefs.showCodeHint && MemoryBudget.canAfford(MemoryBudget.reverseTable) {
            let codes = cinTable.reverseLookup(text)
            if !codes.isEmpty {
                let hint = "\(text) → \(codes.joined(separator: " / "))"
                let dur = (_isSameSoundMode || _isZhuyinMode) ? 3.0 : 1.5
                delegate?.engineDidShowCodeHint(hint, duration: dur)
            }
        }

    // 聯想
    #if !MINIMAL
    if prefs.suggestEnabled && !_isSameSoundMode && !_isZhuyinMode {
        let results = suggestionEngine.suggest(recentCommitted: _recentCommitted, lastText: text)
            if !results.isEmpty {
                delegate?.engineDidSuggest(results)
            }
        }
        // AFM 背景補全（預設關）：platform 端 debounce 後呼叫，組字仍空才顯示。
        maybeTriggerAFM()
        #endif
    }

    /// Commit candidates[0]：有 snippet 時送出展開文字（MINIMAL build 無 snippet 來源，恆走 _commitText）。
    private func _commitFirstCandidate() {
        #if !MINIMAL
        if let snippet = _currentSnippet {
            _commitSnippet(snippet)
        } else {
            _commitText(_currentCandidates[0])
        }
        #else
        _commitText(_currentCandidates[0])
        #endif
    }

    #if !MINIMAL
    private func _commitSnippet(_ text: String) {
        DebugLog.log("YabomishKB: commitSnippet='\(text)' composing='\(_composing)'")
        delegate?.engineDidCommit(text)
        _composing = ""; _currentCandidates = []; _currentSnippet = nil
        _isWildcard = false; _sameSoundBase = ""
        _notifyCandidates(); delegate?.engineDidClearComposing()
        _prevCommitted = _lastCommitted
        _lastCommitted = text.isEmpty ? "" : String(text.suffix(1))
        _recentCommitted += text
        if _recentCommitted.count > 10 { _recentCommitted = String(_recentCommitted.suffix(10)) }
        // Snippet 送字與一般送字同一 AFM 記帳：更新語境並觸發（觸發會 bump gen，
        // 使前一筆送字排程的 AFM 以新語境重排，不以舊語境誤觸發）。
        recordCommitForAFM(text)
        maybeTriggerAFM()
    }
    #endif

    private func _resetComposing() {
        _composing = ""; _currentCandidates = []; _isWildcard = false
        _sameSoundBase = ""
        _isInCommaCommand = false; _commaCommandBuffer = ""
        _clearZhuyinSlots()
        delegate?.engineDidClearComposing()
        _notifyCandidates()
    }

    private func _notifyComposing() { delegate?.engineDidUpdateComposing(_composing) }
    private func _notifyCandidates() { delegate?.engineDidUpdateCandidates(_currentCandidates) }
}
