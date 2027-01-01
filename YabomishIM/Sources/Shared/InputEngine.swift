import Foundation
import Carbon

/// Platform-independent input engine extracted from YabomishInputController.
/// The keyboard view controller calls methods here; the engine calls back via delegate.
protocol InputEngineDelegate: AnyObject {
    func engineDidUpdateComposing(_ text: String)
    func engineDidUpdateCandidates(_ candidates: [String])
    func engineDidCommit(_ text: String)
    func engineDidCommitPair(_ left: String, _ right: String)
    func engineDidClearComposing()
    func engineDidShowToast(_ text: String)
    /// 明確失敗提示：與 engineDidShowToast 相同文字，平台可額外播放可選錯誤音效。
    /// 預設轉呼叫 engineDidShowToast，保持 mock／其他平台相容。
    func engineDidShowErrorToast(_ text: String)
    /// 模式切換／進出特殊模式的 HUD 提示；平台端可另行以「顯示模式提示」開關 gating。
    /// 預設轉呼叫 engineDidShowToast，保持既有平台與測試相容。
    func engineDidShowModeHint(_ text: String)
    func engineDidShowCodeHint(_ text: String, duration: Double)
    /// 本機 deterministic 輸入校訂提示（#89）；預設沿用 code hint 平台路徑。
    func engineDidShowProofHint(_ text: String, duration: Double)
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
    func engineDidShowErrorToast(_ text: String) { engineDidShowToast(text) }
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
    func engineDidShowProofHint(_ text: String, duration: Double) { engineDidShowCodeHint(text, duration: duration) }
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

    /// Reverse-lookup mode flags/buffers live in a focused helper; shared
    /// composing/candidates remain in `InputEngine` (public API + selection pipeline).
    private lazy var reverseModes = ReverseLookupModes(host: self, lookup: zhuyinLookup)
    /// Comma-command precedence/branch logic lives in a focused dispatcher.
    private lazy var commaDispatcher = CommaCommandDispatcher(host: self)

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
    /// Experimental word-abbreviation mode (opt-in via setWordQuickMode).
    private var _wordQuickTable: WordQuickTable?
    private var _wordQuickEnabled = false
    private var _wordQuickSignature: String?
    private var _lastCommitted = ""
    var _lastCommittedText: String { _lastCommitted }
    private var _prevCommitted = ""
    private var _recentCommitted = ""
    /// AFM 專用語境：保留最近 2 句（最多 64 字），句號不清、換行才清（與 trigram 的 _recentCommitted 分離）。
    private var _afmContext = ""

    // Reverse-lookup mode flags/buffers (zhuyin/pinyin/same-sound) live in
    // `ReverseLookupModes`. Shared composing/candidates/commit-history state and
    // pin/comma collection state stay here because they back public accessors,
    // key collection, and the common selection/commit pipeline.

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
    var isWordQuickMode: Bool { sync { _wordQuickEnabled && _wordQuickTable != nil } }
    var wordQuickCodeLength: Int { sync { _wordQuickTable?.codeLength ?? 0 } }
    /// Enable/disable the experimental word-quick mode. Normal CIN behavior is
    /// unchanged when disabled; tables are loaded from user-generated data.
    func setWordQuickMode(enabled: Bool, table: WordQuickTable? = nil) { sync {
        if let table { _wordQuickTable = table; _wordQuickSignature = nil }
        _wordQuickEnabled = enabled && _wordQuickTable != nil
        resetWordQuickComposingLocked()
    } }

    private func resetWordQuickComposingLocked() {
        _isWildcard = false
        _currentSnippet = nil
        _currentCandidates = []
        _resetComposing()
    }

    private static func wordQuickFileSignature(_ path: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else { return nil }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(size)|\(mtime)"
    }

    /// Reload the word-quick table from the fixed sharedDir path according to prefs.
    /// Returns whether word-quick is active after the reload. Table parse is cached by
    /// path signature so activation/prefs notifications do not re-read a 2.4 MB TSV.
    @discardableResult
    func reloadWordQuickFromPrefs() -> Bool {
        reloadWordQuick(enabled: prefs.wordQuickEnabled, tablePath: AppConstants.wordQuickPath)
    }

    /// Testable reload entry: loads `tablePath` when enabled and falls back to normal
    /// CIN mode when disabled or when the table is missing/invalid.
    @discardableResult
    func reloadWordQuick(enabled: Bool, tablePath: String) -> Bool {
        if !enabled {
            sync {
                if _wordQuickEnabled {
                    _wordQuickEnabled = false
                    _wordQuickSignature = nil
                    resetWordQuickComposingLocked()
                }
            }
            return false
        }

        guard let signature = Self.wordQuickFileSignature(tablePath) else {
            sync {
                _wordQuickTable = nil
                _wordQuickSignature = nil
                if _wordQuickEnabled {
                    _wordQuickEnabled = false
                    resetWordQuickComposingLocked()
                }
            }
            return false
        }

        var cachedTable: WordQuickTable?
        sync {
            if _wordQuickSignature == signature, let table = _wordQuickTable {
                cachedTable = table
            }
        }
        if let table = cachedTable {
            sync {
                if !_wordQuickEnabled {
                    setWordQuickMode(enabled: true, table: table)
                    _wordQuickSignature = signature
                }
            }
            return true
        }

        guard let table = WordQuickTable(contentsOf: tablePath), !table.isEmpty else {
            sync {
                _wordQuickTable = nil
                _wordQuickSignature = nil
                if _wordQuickEnabled {
                    _wordQuickEnabled = false
                    resetWordQuickComposingLocked()
                }
            }
            return false
        }
        sync {
            setWordQuickMode(enabled: true, table: table)
            _wordQuickSignature = signature
        }
        return true
    }
    var isZhuyinMode: Bool { sync { reverseModes.isZhuyinMode } }
    var isPinyinMode: Bool { sync { reverseModes.isPinyinMode } }
    var isSameSoundMode: Bool { sync { reverseModes.isSameSoundMode } }
    var isInSpecialMode: Bool { sync { reverseModes.isInSpecialMode } }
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
        if reverseModes.isZhuyinMode { return "zh" }
        if reverseModes.isSameSoundMode { return "to" }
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
        reloadWordQuickFromPrefs()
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
        if reverseModes.handleSameSoundDirectLetter(char) { return }

        if _composing == "," && char == "," {
            _isInCommaCommand = true; _commaCommandBuffer = ""; _composing = ",,"
            _notifyComposing(); return
        }

        // ,, command: collecting
        if _isInCommaCommand {
            _commaCommandBuffer += char; _composing = ",," + _commaCommandBuffer
            _notifyComposing(); return
        }

        let previousComposing = _composing
        let previousCandidates = _currentCandidates
        let previousSnippet = _currentSnippet
        let previousWasWildcard = _isWildcard
        let previousHadExactCandidate = _hasExactCandidatesLocked(for: previousComposing)
        let newComposing = _composing + char
        let maxLen = max(cinTable.maxCodeLength,
                         _wordQuickEnabled && !_isEnglishMode ? (_wordQuickTable?.codeLength ?? 0) : 0)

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

        // A completed exact code followed by a non-matching extra letter (e.g. a 4-code
        // CIN/word code + 5th letter in a 5-code table, or 3-code + invalid 4th letter)
        // must keep the old behavior: commit the previous top candidate and start a new
        // composition with the new letter instead of dropping both at maxLen.
        if _currentCandidates.isEmpty && !_isWildcard && _composing == newComposing,
           !_canExtendCode(_composing), !_wordQuickHasPrefix(_composing),
           !_isSnippetPrefixOrExpansion(_composing),
           previousHadExactCandidate, !previousCandidates.isEmpty, !previousWasWildcard {
            // Restore the prior exact code/candidates so _commitFirstCandidate commits it
            // (the failed longer composition already overwrote _currentCandidates).
            _composing = previousComposing
            _currentCandidates = previousCandidates
            _currentSnippet = previousSnippet
            _isWildcard = previousWasWildcard
            _commitFirstCandidate()
            _composing = char
            _isWildcard = false
            _currentSnippet = nil
            _refreshCandidates()
        }

        if _currentCandidates.isEmpty && _composing.count >= maxLen && !_isWildcard {
            #if !MINIMAL
            if !UserSnippets.shared.hasPrefix(_composing) {
                _resetComposing(); return
            }
            #else
            _resetComposing(); return
            #endif
        }

        if prefs.autoCommit &&
           _currentCandidates.count == 1 && _composing.count >= 2 &&
           !_canExtendCode(_composing) && !_wordQuickHasPrefix(_composing) {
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
        if reverseModes.handleZhuyinBackspaceIfActive() { return }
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
        if reverseModes.handleSameSoundEnterIfActive() { return }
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
        let wasSpecial = reverseModes.isInSpecialMode
        if _isPinMode { _isPinMode = false; _pinCode = ""; _pinPicked = [] }
        if _isInCommaCommand { _isInCommaCommand = false; _commaCommandBuffer = "" }
        reverseModes.resetForEscape()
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
        DebugLog.log("YabomishKB: selectCandidate idx=\(index) count=\(_currentCandidates.count) composing='\(_composing)' zhuyin=\(reverseModes.isZhuyinMode ? 1 : 0)")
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
        if reverseModes.handleCandidateSelection(at: index) { return }
        if _composing.isEmpty {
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
            if char == letter && _currentCandidates.count > idx &&
                !cinTable.hasPrefix(_composing + letter) &&
                (_composing.isEmpty || !_wordQuickExtendsOrCompletes(_composing + letter)) {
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
        guard !_isEnglishMode, !reverseModes.isInSpecialMode,
              !_isPinMode, !_isInCommaCommand else { return false }
        let wordQuickMax = _wordQuickEnabled ? (_wordQuickTable?.codeLength ?? 0) : 0
        let effectiveMax = max(cinTable.maxCodeLength, wordQuickMax)
        guard let code = ModeSwitchHandoff.chineseCode(fromEnglishPrefix: raw,
                                                       maxLength: effectiveMax) else {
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
        reverseModes.exitZhuyinMode()
    } }

    // MARK: - Pinyin lookup

    func exitPinyinMode() { sync {
        reverseModes.exitPinyinMode()
    } }

    func handlePinyinLetter(_ ch: String) { sync {
        reverseModes.handlePinyinLetter(ch)
    } }

    func handlePinyinTone(_ tone: Int) { sync {
        reverseModes.handlePinyinTone(tone)
    } }

    func handlePinyinSpace() { sync {
        reverseModes.handlePinyinSpace()
    } }

    func handlePinyinBackspace() { sync {
        reverseModes.handlePinyinBackspace()
    } }

    func handlePinyinEscape() { sync {
        reverseModes.handlePinyinEscape()
    } }

    func selectPinyinCandidate(at index: Int) { sync {
        reverseModes.selectPinyinCandidate(at: index)
    } }

    // MARK: - Zhuyin

    func handleZhuyinSymbol(_ zy: String) { sync {
        reverseModes.handleZhuyinSymbol(zy)
    } }

    func handleZhuyinTone(_ tone: String) { sync {
        reverseModes.handleZhuyinTone(tone)
    } }

    func handleZhuyinSpace() { sync {
        reverseModes.handleZhuyinSpace()
    } }

    /// 輸出層轉換:文件空間(送出文字)套 outputSimplified。
    /// 所有「直接 engineDidCommit」的路徑(同音 step2/拼音反查/,,LH 傾倒)
    /// 必須經此——繞過會造成輸出繁簡混雜(review F1)。
    private func _outputText(_ text: String) -> String {
        guard prefs.outputSimplified else { return text }
        let t2s = cinTable.t2s
        return text.map { t2s[String($0)] ?? String($0) }.joined()
    }

    // MARK: - ,, Command

    /// Thin wrapper: captures the raw `,,` buffer, clears collecting state,
    /// resets composing, then hands branch ordering to `CommaCommandDispatcher`.
    private func _dispatchCommaCommand() {
        let raw = _commaCommandBuffer
        _isInCommaCommand = false
        _commaCommandBuffer = ""
        _resetComposing()
        commaDispatcher.dispatch(raw: raw)
    }

    /// Switch to a named mode (used by space-swipe cycle). Returns the display label.
    @discardableResult
    func switchToMode(_ name: String) -> String { sync {
        let modeMap = CommaCommandHelp.modeMap
        #if !MINIMAL
        if name == "zh" {
            reverseModes.switchToZhuyinMode()
            delegate?.engineDidShowModeHint("注")
            return "注"
        }
        if name == "to" {
            let newlyEntered = reverseModes.switchToSameSoundMode()
            if newlyEntered {
                delegate?.engineDidClearComposing()
            }
            if reverseModes.isZhuyinMode { reverseModes.exitZhuyinMode() }
            delegate?.engineDidShowModeHint("同音字模式")
            return "同"
        }
        #endif
        // Regular input mode
        reverseModes.resetForRegularInputModeSwitch()
        if let mode = modeMap[name] {
            _inputMode = mode
            let label = _modeLabel(for: mode)
            delegate?.engineDidShowModeHint(label)
            return label
        }
        return ""
    } }

    // MARK: - Internal

    private func _canExtendCode(_ code: String) -> Bool {
        #if !MINIMAL
        return !cinTable.validNextKeys(after: code).isEmpty || UserSnippets.shared.hasPrefix(code)
        #else
        return !cinTable.validNextKeys(after: code).isEmpty
        #endif
    }

    private func _isSnippetPrefixOrExpansion(_ code: String) -> Bool {
        #if !MINIMAL
        return UserSnippets.shared.expansion(for: code) != nil || UserSnippets.shared.hasPrefix(code)
        #else
        return false
        #endif
    }

    /// Whether `code` has exact (non-fuzzy, non-wildcard) candidates in the current engine modes.
    private func _hasExactCandidatesLocked(for code: String) -> Bool {
        guard !code.isEmpty, !_isWildcard else { return false }
        if !cinTable.lookup(code).isEmpty { return true }
        if _wordQuickEnabled && !_isEnglishMode && !_wordQuickCandidates(code).isEmpty { return true }
        #if !MINIMAL
        if UserSnippets.shared.expansion(for: code) != nil { return true }
        #endif
        return false
    }

    private func _wordQuickHasPrefix(_ code: String) -> Bool {
        guard _wordQuickEnabled, !_isEnglishMode, let table = _wordQuickTable else { return false }
        return table.hasPrefix(code)
    }

    /// Whether `code` is a strict word-quick prefix OR a complete accepted word-quick code.
    /// Used for VRSF so a letter like v/r/s/f can finish a code instead of selecting a candidate.
    private func _wordQuickExtendsOrCompletes(_ code: String) -> Bool {
        guard _wordQuickEnabled, !_isEnglishMode, let table = _wordQuickTable else { return false }
        return table.hasPrefix(code) || (table.acceptsCodeLength(code.count) && !table.lookup(code).isEmpty)
    }

    /// Matching word-quick words at an accepted exact code length (3–5 codes).
    private func _wordQuickCandidates(_ code: String) -> [String] {
        guard _wordQuickEnabled, !_isEnglishMode, let table = _wordQuickTable,
              table.acceptsCodeLength(code.count), !code.contains("*") else { return [] }
        return table.lookup(code)
    }

    /// Append words not already visible, preserving ordinary CIN candidates ahead of them.
    private func _appendWordQuick(_ words: [String]) {
        guard !words.isEmpty else { return }
        var seen = Set(_currentCandidates)
        for word in words where seen.insert(word).inserted {
            _currentCandidates.append(word)
        }
    }

    private func _refreshCandidates() {
        _currentSnippet = nil
        let code = _composing
        let wordQuick = _wordQuickCandidates(code)
        if _inputMode == .j {
            _currentCandidates = cinTable.lookup(code + ",") + cinTable.lookup(code + ".")
            #if !MINIMAL
            _appendSnippetIfNeeded()
            #endif
            _appendWordQuick(wordQuick)
            return
        }
        let raw = _isWildcard ? cinTable.wildcardLookup(code) : cinTable.lookup(code)
        _currentCandidates = ranker.rank(raw: raw, code: code, prev: _lastCommitted,
                                         mode: _inputMode, cinTable: cinTable, freqTracker: freqTracker)

        // If there is no exact CIN candidate but a word-quick word matches, prefer the
        // word over fuzzy CIN approximations (word codes are exact lookups).
        if _currentCandidates.isEmpty && !wordQuick.isEmpty {
            _currentCandidates = wordQuick
            #if !MINIMAL
            _appendSnippetIfNeeded()
            #endif
            return
        }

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
        _appendWordQuick(wordQuick)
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
        let pass = prefs.afmSuggest && !reverseModes.isSameSoundMode && !reverseModes.isZhuyinMode && (!_isEnglishMode || prefs.afmInEnglishMode)
        DebugLog.log("AFM trig pass=\(pass) afm=\(prefs.afmSuggest) eng=\(_isEnglishMode) engOK=\(prefs.afmInEnglishMode) zhuyin=\(reverseModes.isZhuyinMode) ss=\(reverseModes.isSameSoundMode) ctx='\(_afmContext.suffix(30))'")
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
        DebugLog.log("YabomishKB: commitText='\(text)' composing='\(_composing)' sameSound=\(reverseModes.isSameSoundMode ? 1 : 0)")
        // Same-sound step 2 via Space/VRSF — 這條路不經過 selectCandidate 分支，補記查字歷史
        reverseModes.preCommitRecordSameSoundIfNeeded(text: text)
        // Same-sound step 1 → step 2
        if reverseModes.beginSameSoundStepIfNeeded(text: text) { return }

        // 輸出簡體（variant-matrix output-conversion）：只轉送出層,
        // 內部候選/頻率/語境追蹤一律留在原字空間——學習與字表一致。
        let outText = _outputText(text)
        // Punctuation pairing: iOS default on, macOS default off
        if prefs.punctuationPairing, text.count == 1, let right = Self.punctuationPairs[text] {
            delegate?.engineDidCommitPair(outText, right)
        } else {
            delegate?.engineDidCommit(outText)
        }
        if !_composing.isEmpty && !reverseModes.isSameSoundMode {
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
        maybeShowProofHint()

        _composing = ""; _currentCandidates = []
        _isWildcard = false
        if reverseModes.finishCommitSameSound() {
            delegate?.engineDidClearComposing()
        }
        _notifyCandidates()

        if text.count == 1 && prefs.showCodeHint && MemoryBudget.canAfford(MemoryBudget.reverseTable) {
            let codes = cinTable.reverseLookup(text)
            if !codes.isEmpty {
                let hint = "\(text) → \(codes.joined(separator: " / "))"
                let dur = (reverseModes.isSameSoundMode || reverseModes.isZhuyinMode) ? 3.0 : 1.5
                delegate?.engineDidShowCodeHint(hint, duration: dur)
            }
        }

    // 聯想
    #if !MINIMAL
    if prefs.suggestEnabled && !reverseModes.isSameSoundMode && !reverseModes.isZhuyinMode {
        let results = suggestionEngine.suggest(recentCommitted: _recentCommitted, lastText: text)
            if !results.isEmpty {
                delegate?.engineDidSuggest(results)
            }
        }
        // AFM 背景補全（預設關）：platform 端 debounce 後呼叫，組字仍空才顯示。
        maybeTriggerAFM()
        #endif
    }

    /// 本機 deterministic 輸入校訂（#89）：僅在獨立偏好開啟且非安全輸入時提示；
    /// 不自動改字、不阻塞輸入。詞庫未載入時只做重複偵測。
    private func maybeShowProofHint() {
        guard prefs.proofreadEnabled, !IsSecureEventInputEnabled() else { return }
        let window = InputProofreader.recentWindow(_recentCommitted)
        guard !window.isEmpty else { return }
        let contains: ((String) -> Bool?)? = { word in
            WikiCorpus.shared.containsWord(word)
        }
        let issues = InputProofreader.analyze(window, tokenize: nil, containsWord: contains)
        guard let first = issues.first else { return }
        delegate?.engineDidShowProofHint(first.message, duration: 1.8)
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
        _isWildcard = false; reverseModes.clearSameSoundBase()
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
        reverseModes.clearSameSoundBase()
        _isInCommaCommand = false; _commaCommandBuffer = ""
        reverseModes.clearZhuyinSlots()
        delegate?.engineDidClearComposing()
        _notifyCandidates()
    }

    private func _notifyComposing() { delegate?.engineDidUpdateComposing(_composing) }
    private func _notifyCandidates() { delegate?.engineDidUpdateCandidates(_currentCandidates) }
}

// MARK: - ReverseLookupModeHost

extension InputEngine: ReverseLookupModeHost {
    var prevCommitted: String { _prevCommitted }
    var homophoneAutoExit: Bool { prefs.homophoneAutoExit }

    func setComposing(_ text: String) { _composing = text }
    func notifyComposing() { _notifyComposing() }
    func notifyCandidates() { _notifyCandidates() }
    func refreshCandidates() { _refreshCandidates() }
    func commitText(_ text: String) { _commitText(text) }
    func outputText(_ text: String) -> String { _outputText(text) }
    func recordLookup(mode: String, query: String, char: String, codes: [String]) {
        _recordLookup(mode: mode, query: query, char: char, codes: codes)
    }
    func recordAFMCommit(_ text: String) { recordCommitForAFM(text) }
    func resetComposing() { _resetComposing() }
}

// MARK: - CommaCommandHost

extension InputEngine: CommaCommandHost {
    var commaAFMSuggestEnabled: Bool { prefs.afmSuggest }
    func commaOutputText(_ text: String) -> String { _outputText(text) }
    func commaRecordCommitForAFM(_ text: String) { recordCommitForAFM(text) }
    func commaMaybeTriggerAFM() { maybeTriggerAFM() }
    func commaSetInputMode(_ mode: InputEngine.InputMode) { _inputMode = mode }
    func commaApplyInputMode(_ mode: InputEngine.InputMode) -> String {
        reverseModes.resetSpecialModesForModeCommand()
        _isPinMode = false; _pinCode = ""; _pinPicked = []
        _currentCandidates = []; _notifyCandidates()
        _inputMode = mode
        return _modeLabel(for: mode)
    }
    func commaEnterPinMode() {
        reverseModes.resetAllForPinCommand()
        _isPinMode = true; _pinCode = ""; _pinPicked = []
        _composing = "PIN:"; _currentCandidates = []
        _notifyComposing(); _notifyCandidates()
    }
    func commaToggleZhuyinMode() -> Bool {
        reverseModes.toggleZhuyinForCommand()
    }
    func commaFinishDisablingZhuyin() {
        reverseModes.clearZhuyinSlots()
        _currentCandidates = []
        _notifyCandidates()
    }
    var commaIsPinyinMode: Bool { reverseModes.isPinyinMode }
    var commaIsPinyinSimplified: Bool { reverseModes.isPinyinSimplified }
    func commaEnterPinyinMode(simplified: Bool) {
        reverseModes.beginPinyinModeForCommand(simplified: simplified)
    }
    func commaExitPinyinMode() {
        reverseModes.endPinyinModeForCommand()
    }
    func commaNotifyCandidates() { _notifyCandidates() }
    func commaClearCandidatesAndNotify() {
        _currentCandidates = []
        _notifyCandidates()
    }
    func commaToggleSameSoundMode() -> Bool {
        reverseModes.toggleSameSoundForCommand()
    }
}
