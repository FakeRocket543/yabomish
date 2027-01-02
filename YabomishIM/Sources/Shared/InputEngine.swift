import Foundation
import Carbon

final class InputEngine {
    weak var delegate: InputEngineDelegate?

    let cinTable: CINTable
    let freqTracker: FreqTracker
    private let ranker: CandidateRanker
    private let zhuyinLookup: ZhuyinLookup
    private let suggestionEngine: SuggestionEngine
    let prefs: IMEPreferences
    private let lock = NSRecursiveLock()

    func sync<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    /// Reverse-lookup mode flags/buffers live in a focused helper; shared
    /// composing/candidates remain in `InputEngine` (public API + selection pipeline).
    lazy var reverseModes = ReverseLookupModes(host: self, lookup: zhuyinLookup)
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

    var _composing = ""
    var _currentCandidates: [String] = []
    var _currentSnippet: String?
    var _isWildcard = false
    var _isEnglishMode = false
    /// Experimental word-abbreviation mode (opt-in via setWordQuickMode).
    /// State and lookup helpers live in WordQuickRuntime; callers hold `sync` lock.
    let _wordQuick = WordQuickRuntime()
    private var _lastCommitted = ""
    var _lastCommittedText: String { _lastCommitted }
    var _prevCommitted = ""
    private var _recentCommitted = ""
    /// AFM 專用語境：保留最近 2 句（最多 64 字），句號不清、換行才清（與 trigram 的 _recentCommitted 分離）。
    private var _afmContext = ""

    // Reverse-lookup mode flags/buffers (zhuyin/pinyin/same-sound) live in
    // `ReverseLookupModes`. Shared composing/candidates/commit-history state and
    // pin/comma collection state stay here because they back public accessors,
    // key collection, and the common selection/commit pipeline.

    // Pin mode: user picks candidates to fix their order
    var _isPinMode = false
    var _pinCode = ""
    var _pinPicked: [String] = []

    // ,, command
    private var _commaCommandBuffer = ""
    var _isInCommaCommand = false

    // Input mode
    enum InputMode: String { case t, s, sp, sl, ts, st, j }
    var _inputMode: InputMode = .t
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
    var isWordQuickMode: Bool { sync { _wordQuick.isActive } }
    var wordQuickCodeLength: Int { sync { _wordQuick.codeLength } }

    /// Active CIN table profile (tableID set by CINTable.reload/load(profile:)).
    var activeProfile: CINTableProfile { sync { _activeProfileLocked() } }
    var composeKeys: Set<Character> { sync { _activeProfileLocked().composeKeys } }
    var commandLeader: String { sync { _commandLeaderLocked() } }

    private func _activeProfileLocked() -> CINTableProfile {
        let id = cinTable.tableID ?? CINTableProfile.defaultID
        return CINTableProfile.profile(id: id) ?? .boshiamy
    }

    private func _commandLeaderLocked() -> String {
        if let override = cinTable.commandLeaderOverride, override.count == 2 {
            return override
        }
        let leader = _activeProfileLocked().commandLeader
        return leader.count == 2 ? leader : ",,"
    }

    /// Array30-style w+digit extension: allow a digit as a code letter only when
    /// the active table actually has a continuing code for that digit, so normal
    /// digit candidate selection is not swallowed.
    func shouldComposeDigit(_ digit: String) -> Bool { sync {
        guard !_isEnglishMode, !_isInCommaCommand, !_isPinMode, !_composing.isEmpty else { return false }
        guard _activeProfileLocked().allowsDigitCompose else { return false }
        guard let ch = digit.lowercased().first else { return false }
        return cinTable.validNextKeys(after: _composing).contains(ch)
    } }

    /// Digit routing for tables that use digits as roots (Dayi):
    /// - compose keys (0–9 for Dayi) are roots when idle/prefix or when they continue a code;
    /// - when candidates are showing and the digit is also a %selkey, selection wins unless
    ///   it is a valid continuation (digits-first-as-roots with selection context).
    /// Falls back to Array30 w+digit semantics for profiles where digits are not compose keys.
    func shouldComposeDigitKey(_ digit: Character) -> Bool { sync {
        guard !_isEnglishMode, !_isInCommaCommand, !_isPinMode else { return false }
        let profile = _activeProfileLocked()
        if profile.composeKeys.contains(digit) {
            if !_currentCandidates.isEmpty, !_composing.isEmpty, selKeys.contains(digit),
               !cinTable.validNextKeys(after: _composing).contains(digit) {
                return false
            }
            return true
        }
        guard profile.allowsDigitCompose, !_composing.isEmpty else { return false }
        return cinTable.validNextKeys(after: _composing).contains(digit)
    } }

    /// Whether a pressed character is %selkey for the active table while candidates
    /// are showing (supports Dayi's non-digit selection keys `'[]-\6789`).
    /// A compose key that continues the current code stays a compose key.
    func shouldSelectCandidateKey(_ char: Character) -> Bool { sync {
        guard !_isEnglishMode, !_currentCandidates.isEmpty else { return false }
        // %selkey 以及 %endkey（含非數字 endkey）都可作為候選選擇鍵；
        // 若字元同時是目前碼的有效 compose 延伸，仍優先組字。
        guard selKeys.contains(char) || cinTable.endKeys.contains(char) else { return false }
        if !_composing.isEmpty, _activeProfileLocked().composeKeys.contains(char),
           cinTable.validNextKeys(after: _composing).contains(char) {
            return false
        }
        return true
    } }

    /// True when `char` is the first character of the active table's command leader
    /// (used by the router to route shifted leaders such as Dayi `~~` to the engine).
    func isCommandLeaderFirstChar(_ char: String) -> Bool { sync {
        guard char.count == 1 else { return false }
        return _commandLeaderLocked().first.map(String.init) == char
    } }

    /// If a first command-leader character is pending and the caller decided to
    /// emit it literally (non-compose key/digit/passthrough), clear state and
    /// return that literal for insertion; nil when nothing is pending.
    func takePendingCommandLeaderLiteral() -> String? { sync {
        let leader = _commandLeaderLocked()
        let leadChars = Array(leader)
        guard leadChars.count == 2, !_isInCommaCommand,
              _composing == String(leadChars[0]) else { return nil }
        let lit = String(leadChars[0])
        _resetComposing()
        return lit
    } }
    /// Enable/disable the experimental word-quick mode. Normal CIN behavior is
    /// unchanged when disabled; tables are loaded from user-generated data.
    func setWordQuickMode(enabled: Bool, table: WordQuickTable? = nil) { sync {
        _wordQuick.setMode(enabled: enabled, table: table)
        resetWordQuickComposingLocked()
    } }

    private func resetWordQuickComposingLocked() {
        _isWildcard = false
        _currentSnippet = nil
        _currentCandidates = []
        _resetComposing()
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
                if _wordQuick.disableIfActiveClearingSignature() {
                    resetWordQuickComposingLocked()
                }
            }
            return false
        }

        guard let signature = WordQuickRuntime.fileSignature(tablePath) else {
            sync {
                if _wordQuick.clearTable() { resetWordQuickComposingLocked() }
            }
            return false
        }

        var cachedTable: WordQuickTable?
        sync { cachedTable = _wordQuick.cachedTable(for: signature) }
        if let table = cachedTable {
            sync {
                if _wordQuick.activateCached(table: table, signature: signature) {
                    resetWordQuickComposingLocked()
                }
            }
            return true
        }

        guard let table = WordQuickTable(contentsOf: tablePath), !table.isEmpty else {
            sync {
                if _wordQuick.clearTable() { resetWordQuickComposingLocked() }
            }
            return false
        }
        sync {
            _wordQuick.installLoaded(table: table, signature: signature)
            resetWordQuickComposingLocked()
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

    func _modeLabel(for mode: InputMode) -> String {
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

        // Table-specific command prefix (`,,` for Boshiamy/Cangjie, `[[` for Array30).
        let leader = _commandLeaderLocked()
        let leadChars = Array(leader)
        // Command collecting: keep the buffer free of the two leader characters.
        if _isInCommaCommand {
            _commaCommandBuffer += char; _composing = leader + _commaCommandBuffer
            _notifyComposing(); return
        }
        if leadChars.count == 2 {
            let first = String(leadChars[0])
            if _composing == first {
                if char == first {
                    _isInCommaCommand = true; _commaCommandBuffer = ""
                    _composing = leader
                    _notifyComposing(); return
                }
                // Pending leader followed by any other key: emit the leader
                // character literally, then process this key as a fresh input.
                _commitText(first)
            } else if _composing.isEmpty && char == first {
                // Command prefix entry must not depend on the table's max code length.
                _composing = first
                _notifyComposing()
                return
            }
        }

        let previousComposing = _composing
        let previousCandidates = _currentCandidates
        let previousSnippet = _currentSnippet
        let previousWasWildcard = _isWildcard
        let previousHadExactCandidate = _hasExactCandidatesLocked(for: previousComposing)

        let newComposing = _composing + char
        let maxLen = max(cinTable.maxCodeLength,
                         _wordQuick.isActive && !_isEnglishMode ? _wordQuick.codeLength : 0)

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

        // Array30 %space_style 2: a full-length unique match is sent immediately
        // (collisions still wait; Space selects the first candidate).
        if cinTable.spaceStyle == 2, !_isWildcard,
           _composing.count >= cinTable.maxCodeLength,
           _currentCandidates.count == 1, !_wordQuickHasPrefix(_composing) {
            _commitFirstCandidate()
            return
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

    var _lastWasEmptySpace = false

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
            let leader = _commandLeaderLocked()
            let first = String(leader.prefix(1))
            if _commaCommandBuffer.isEmpty {
                _isInCommaCommand = false; _composing = first
                _notifyComposing()
            } else {
                _commaCommandBuffer = String(_commaCommandBuffer.dropLast())
                _composing = leader + _commaCommandBuffer; _notifyComposing()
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
        guard !_isPinMode, _activeProfileLocked().allowsVRSFSelection else { return false }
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

    /// 輸出層轉換:文件空間(送出文字)套 outputSimplified。
    /// 所有「直接 engineDidCommit」的路徑(同音 step2/拼音反查/,,LH 傾倒)
    /// 必須經此——繞過會造成輸出繁簡混雜(review F1)。
    func _outputText(_ text: String) -> String {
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
        if !_wordQuickCandidates(code).isEmpty { return true }
        #if !MINIMAL
        if UserSnippets.shared.expansion(for: code) != nil { return true }
        #endif
        return false
    }

    private func _wordQuickHasPrefix(_ code: String) -> Bool {
        _wordQuick.hasPrefix(code, isEnglishMode: _isEnglishMode)
    }

    /// Whether `code` is a strict word-quick prefix OR a complete accepted word-quick code.
    /// Used for VRSF so a letter like v/r/s/f can finish a code instead of selecting a candidate.
    private func _wordQuickExtendsOrCompletes(_ code: String) -> Bool {
        _wordQuick.extendsOrCompletes(code, isEnglishMode: _isEnglishMode)
    }

    /// Matching word-quick words at an accepted exact code length (3–5 codes).
    private func _wordQuickCandidates(_ code: String) -> [String] {
        _wordQuick.candidates(for: code, isEnglishMode: _isEnglishMode)
    }

    /// Append words not already visible, preserving ordinary CIN candidates ahead of them.
    private func _appendWordQuick(_ words: [String]) {
        guard !words.isEmpty else { return }
        var seen = Set(_currentCandidates)
        for word in words where seen.insert(word).inserted {
            _currentCandidates.append(word)
        }
    }

    func _refreshCandidates() {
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
    func _recordLookup(mode: String, query: String, char: String, codes: [String]) {
        freqTracker.recordLookup(mode: mode, query: query, char: char, code: codes.joined(separator: "/"))
        DebugLog.log("YabomishKB: lookupHistory \(mode) '\(query)' → \(char) \(codes.joined(separator: "/"))")
    }

    /// AFM 語境記帳（所有送字路徑共用同一規則）：跨句保留（句號不清），僅換行清空，上限 64 字。
    func recordCommitForAFM(_ text: String) {
        if text.contains("\n") { _afmContext = "" } else { _afmContext += text }
        if _afmContext.count > 64 { _afmContext = String(_afmContext.suffix(64)) }
    }

    /// AFM 觸發閘門：與 _commitText 原有條件一致；英數模式預設排除,
    /// afmInEnglishMode(POC opt-in)開啟時放行。必須在引擎鎖內呼叫。
    func maybeTriggerAFM() {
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

    func _commitText(_ text: String) {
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

    func _resetComposing() {
        _composing = ""; _currentCandidates = []; _isWildcard = false
        reverseModes.clearSameSoundBase()
        _isInCommaCommand = false; _commaCommandBuffer = ""
        reverseModes.clearZhuyinSlots()
        delegate?.engineDidClearComposing()
        _notifyCandidates()
    }

    func _notifyComposing() { delegate?.engineDidUpdateComposing(_composing) }
    func _notifyCandidates() { delegate?.engineDidUpdateCandidates(_currentCandidates) }
}
