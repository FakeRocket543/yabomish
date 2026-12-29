import Foundation

/// Host context for `ReverseLookupModes`.
///
/// The helper owns zhuyin/pinyin/same-sound mode flags and query buffers, while
/// `InputEngine` keeps shared composing/candidate state because it backs public
/// accessors and the common selection/commit pipeline.
protocol ReverseLookupModeHost: AnyObject {
    var delegate: InputEngineDelegate? { get }
    var cinTable: CINTable { get }
    var composing: String { get }
    var currentCandidates: [String] { get }
    var currentModeLabel: String { get }
    var prevCommitted: String { get }
    var homophoneAutoExit: Bool { get }
    func setComposing(_ text: String)
    func setCandidates(_ candidates: [String])
    func clearCandidates()
    func notifyComposing()
    func notifyCandidates()
    func refreshCandidates()
    func commitText(_ text: String)
    func outputText(_ text: String) -> String
    func recordLookup(mode: String, query: String, char: String, codes: [String])
    func recordAFMCommit(_ text: String)
    func resetComposing()
}

#if !MINIMAL
/// Owns zhuyin / pinyin / same-sound mode state and reverse-lookup buffering.
/// Shared composing/candidate state stays in `InputEngine` (public API and common
/// selection/commit pipeline), so the helper calls back through `host` for those.
/// All methods run synchronously inside `InputEngine`'s recursive lock.
final class ReverseLookupModes {
    private unowned let host: ReverseLookupModeHost
    private let lookup: ZhuyinLookup

    // Same-sound (zhuyin homophone lookup)
    private var sameSoundActive = false
    private var sameSoundBase = ""

    // Zhuyin reverse lookup
    private var zhuyinActive = false
    private var zhuyinComposer = ZhuyinComposer()
    private var lastZhuyinQuery = ""

    // Pinyin reverse lookup
    private var pinyinActive = false
    private var pinyinSimplified = true
    private var pinyinBuffer = ""

    init(host: ReverseLookupModeHost, lookup: ZhuyinLookup) {
        self.host = host
        self.lookup = lookup
    }

    var isZhuyinMode: Bool { zhuyinActive }
    var isPinyinMode: Bool { pinyinActive }
    var isSameSoundMode: Bool { sameSoundActive }
    var isInSpecialMode: Bool { zhuyinActive || pinyinActive || sameSoundActive }
    var isPinyinSimplified: Bool { pinyinSimplified }

    // MARK: - Zhuyin

    func handleZhuyinSymbol(_ zy: String) {
        guard zhuyinComposer.input(zy) else { return }
        host.delegate?.engineDidUpdateComposing(zhuyinComposer.buffer)
    }

    func handleZhuyinTone(_ tone: String) {
        guard !zhuyinComposer.isEmpty else { return }
        let zhuyin = tone == "˙" ? "˙" + zhuyinComposer.buffer : zhuyinComposer.buffer + tone
        lookupZhuyin(zhuyin)
    }

    func handleZhuyinSpace() {
        guard !zhuyinComposer.isEmpty else { return }
        lookupZhuyin(zhuyinComposer.buffer)  // tone 1
    }

    private func lookupZhuyin(_ zhuyin: String) {
        lastZhuyinQuery = zhuyin
        let raw = lookup.charsForZhuyin(zhuyin)
        guard !raw.isEmpty else { return }
        let chars = lookup.sortByFreq(raw, prevChar: host.prevCommitted, curZhuyin: zhuyin)
        let candidates = chars.map { char in
            let codes = host.cinTable.reverseLookup(char)
            return codes.isEmpty ? char : "\(char) \(codes.joined(separator: "/"))"
        }
        host.setCandidates(candidates)
        host.delegate?.engineDidUpdateComposing(zhuyin)
        host.notifyCandidates()
    }

    func exitZhuyinMode() {
        guard zhuyinActive else { return }
        zhuyinActive = false
        clearZhuyinSlots()
        host.clearCandidates()
        host.notifyCandidates()
        host.delegate?.engineDidShowModeHint(host.currentModeLabel)
    }

    /// Handles the zhuyin backspace branch; returns false when zhuyin mode is inactive.
    func handleZhuyinBackspaceIfActive() -> Bool {
        guard zhuyinActive else { return false }
        if host.currentCandidates.isEmpty && !zhuyinComposer.isEmpty {
            zhuyinComposer.backspace()
            if zhuyinComposer.isEmpty { host.delegate?.engineDidClearComposing() }
            else { host.delegate?.engineDidUpdateComposing(zhuyinComposer.buffer) }
        } else if !host.currentCandidates.isEmpty {
            host.clearCandidates()
            host.notifyCandidates()
            host.delegate?.engineDidUpdateComposing(zhuyinComposer.buffer)
        }
        return true
    }

    private func selectZhuyinCandidate(at index: Int) {
        let full = host.currentCandidates[index]
        let char = String(full.prefix(1))
        let codes = host.cinTable.reverseLookup(char)
        host.recordLookup(mode: "zh", query: lastZhuyinQuery, char: char, codes: codes)
        host.commitText(char)
        if !codes.isEmpty {
            host.delegate?.engineDidShowCodeHint("\(char) → \(codes.joined(separator: " / "))", duration: 3.0)
        }
        clearZhuyinSlots()
        host.clearCandidates()
        host.notifyCandidates()
        // Auto-exit zhuyin after committing
        exitZhuyinMode()
    }

    func clearZhuyinSlots() {
        zhuyinComposer.clear()
        lastZhuyinQuery = ""
    }

    // MARK: - Pinyin lookup

    func exitPinyinMode() {
        pinyinActive = false
        pinyinBuffer = ""
        host.clearCandidates()
        host.notifyCandidates()
        host.delegate?.engineDidClearComposing()
    }

    func handlePinyinLetter(_ ch: String) {
        guard pinyinActive else { return }
        pinyinBuffer += ch
        host.setComposing(pinyinBuffer)
        host.notifyComposing()
    }

    func handlePinyinTone(_ tone: Int) {
        handlePinyinToneImpl(tone)
    }

    func handlePinyinSpace() {
        guard pinyinActive else { return }
        if !pinyinBuffer.isEmpty { handlePinyinToneImpl(1) }
    }

    private func handlePinyinToneImpl(_ tone: Int) {
        guard pinyinActive, !pinyinBuffer.isEmpty else { return }
        let pinyin = pinyinBuffer + "\(tone)"
        let chars = lookup.charsForPinyin(pinyin)
        guard !chars.isEmpty else { return }
        let display: [String]
        if pinyinSimplified {
            let t2s = host.cinTable.t2s
            var seen = Set<String>()
            display = chars.compactMap { c in
                let s = t2s[c] ?? c; return seen.insert(s).inserted ? s : nil
            }
        } else { display = chars }
        let candidates = display.map { c in
            let codes = host.cinTable.reverseLookup(c)
            return codes.isEmpty ? c : "\(c) \(codes.joined(separator: "/"))"
        }
        host.setCandidates(candidates)
        host.setComposing(pinyin)
        host.notifyComposing()
        host.notifyCandidates()
    }

    func handlePinyinBackspace() {
        guard pinyinActive else { return }
        if !host.currentCandidates.isEmpty {
            host.clearCandidates()
            host.notifyCandidates()
            host.setComposing(pinyinBuffer)
            host.notifyComposing()
        } else if !pinyinBuffer.isEmpty {
            pinyinBuffer = String(pinyinBuffer.dropLast())
            host.setComposing(pinyinBuffer)
            host.notifyComposing()
            if pinyinBuffer.isEmpty { host.delegate?.engineDidClearComposing() }
        }
    }

    func handlePinyinEscape() {
        guard pinyinActive else { return }
        if !pinyinBuffer.isEmpty || !host.currentCandidates.isEmpty {
            pinyinBuffer = ""
            host.clearCandidates()
            host.notifyCandidates()
            host.delegate?.engineDidClearComposing()
        } else {
            pinyinActive = false
            pinyinBuffer = ""
            host.clearCandidates()
            host.notifyCandidates()
            host.delegate?.engineDidClearComposing()
            host.delegate?.engineDidShowModeHint(host.currentModeLabel)
        }
    }

    func selectPinyinCandidate(at index: Int) {
        guard pinyinActive, index < host.currentCandidates.count else { return }
        let entry = host.currentCandidates[index]
        let char = String(entry.prefix(1))
        host.delegate?.engineDidCommit(host.outputText(char))
        // 拼音反查選字只更新 AFM 語境、不觸發 AFM（理由同同音 step 2：反查字非連續組字結果）。
        host.recordAFMCommit(char)
        let codes = host.cinTable.reverseLookup(char)
        host.recordLookup(mode: pinyinSimplified ? "pys" : "pyt", query: host.composing, char: char, codes: codes)
        if !codes.isEmpty {
            host.delegate?.engineDidShowToast("\(char) → \(codes.joined(separator: " / "))")
        }
        pinyinBuffer = ""
        host.clearCandidates()
        host.notifyCandidates()
        host.delegate?.engineDidClearComposing()
    }

    // MARK: - Same-sound lookup

    /// Handles same-sound direct code input; returns false to let normal CIN/command input continue.
    func handleSameSoundDirectLetter(_ char: String) -> Bool {
        guard sameSoundActive, host.composing.isEmpty, sameSoundBase.isEmpty else { return false }
        if char == "," {
            // Don't intercept comma — let ,, command system handle it
        } else if char >= "a" && char <= "z" || char == "*" {
            host.setComposing(String(char))
            host.refreshCandidates()
            host.notifyComposing()
            host.notifyCandidates()
            return true
        }
        return false
    }

    /// Same-sound step 2 via Space/VRSF — 這條路不經過 selectCandidate 分支，補記查字歷史。
    func preCommitRecordSameSoundIfNeeded(text: String) {
        guard sameSoundActive, !sameSoundBase.isEmpty,
              text.count == 1, host.currentCandidates.contains(text) else { return }
        host.recordLookup(mode: "to", query: sameSoundBase, char: text,
                          codes: host.cinTable.reverseLookup(text))
    }

    /// Same-sound step 1: converts a committed single character into its homophone base.
    /// Returns true when the normal commit pipeline must stop (step 2 candidates displayed).
    func beginSameSoundStepIfNeeded(text: String) -> Bool {
        guard sameSoundActive, sameSoundBase.isEmpty, text.count == 1 else { return false }
        let results = lookup.lookup(text)
        DebugLog.log("YabomishKB: sameSound lookup char=\(text) results=\(results.count)")
        guard !results.isEmpty else { return false }
        sameSoundBase = text
        DebugLog.log("YabomishKB: sameSound base=\(text) zhuyin=\(results.first?.zhuyin ?? "?") chars=\(results.first?.chars.count ?? 0)")
        handleSameSound()
        return true
    }

    private func handleSameSound() {
        let results = lookup.lookup(sameSoundBase)
        DebugLog.log("YabomishKB: handleSameSound base=\(sameSoundBase) results=\(results.count)")
        guard let first = results.first else { host.resetComposing(); return }
        host.setCandidates(lookup.sortByFreq(first.chars))
        host.setComposing(sameSoundBase)
        host.delegate?.engineDidUpdateComposing("\(sameSoundBase)[\(first.zhuyin)]")
        host.notifyCandidates()
    }

    /// Completes the same-sound branch of `_commitText`; returns true if same-sound mode
    /// was active so the engine emits `engineDidClearComposing()` in the original order.
    func finishCommitSameSound() -> Bool {
        if sameSoundActive {
            // Stay in same-sound mode — reset for next character
            sameSoundBase = ""
            host.setComposing("")
            if host.homophoneAutoExit {
                sameSoundActive = false
                host.delegate?.engineDidShowModeHint(host.currentModeLabel)
            }
            DebugLog.log("YabomishKB: commitText sameSound after isSameSound=\(sameSoundActive) autoExit=\(host.homophoneAutoExit)")
            return true
        }
        sameSoundBase = ""
        return false
    }

    func handleSameSoundEnterIfActive() -> Bool {
        guard sameSoundActive, !sameSoundBase.isEmpty else { return false }
        // Same-sound: Enter dismisses homophone candidates, stay in mode
        sameSoundBase = ""
        host.setComposing("")
        host.clearCandidates()
        host.delegate?.engineDidClearComposing()
        host.notifyCandidates()
        return true
    }

    func clearSameSoundBase() {
        sameSoundBase = ""
    }

    private func selectSameSoundCandidate(at index: Int) {
        // Same-sound step 2: user picked a homophone
        let char = host.currentCandidates[index]
        let codes = host.cinTable.reverseLookup(char)
        host.recordLookup(mode: "to", query: sameSoundBase, char: char, codes: codes)
        DebugLog.log("YabomishKB: sameSound selectCandidate autoExit=\(host.homophoneAutoExit) base='\(sameSoundBase)' char='\(char)'")
        host.delegate?.engineDidCommit(host.outputText(char))
        // 同音 step 2 只更新 AFM 語境、不觸發 AFM：同音候選是反查結果而非連續組字，
        // 以其續寫會汙染語境（且 _commitText 路徑同樣以 !_isSameSoundMode 排除觸發）。
        host.recordAFMCommit(char)
        if !codes.isEmpty {
            host.delegate?.engineDidShowCodeHint("\(char) → \(codes.joined(separator: " / "))", duration: 3.0)
        }
        sameSoundBase = ""
        host.setComposing("")
        host.clearCandidates()
        if host.homophoneAutoExit {
            sameSoundActive = false
            host.delegate?.engineDidShowModeHint(host.currentModeLabel)
        }
        DebugLog.log("YabomishKB: sameSound after select isSameSound=\(sameSoundActive)")
        host.delegate?.engineDidClearComposing()
        host.notifyCandidates()
    }

    /// Dispatches candidate selection for active reverse-lookup modes.
    /// Returns false when normal CIN/suggestion selection should handle the index.
    func handleCandidateSelection(at index: Int) -> Bool {
        if zhuyinActive {
            selectZhuyinCandidate(at: index)
            return true
        }
        if sameSoundActive && !sameSoundBase.isEmpty {
            selectSameSoundCandidate(at: index)
            return true
        }
        return false
    }

    // MARK: - Engine state transitions

    func resetForEscape() {
        if zhuyinActive { zhuyinActive = false; clearZhuyinSlots() }
        if pinyinActive { pinyinActive = false; pinyinBuffer = "" }
        sameSoundActive = false
    }

    func switchToZhuyinMode() {
        if !zhuyinActive { zhuyinActive = true; clearZhuyinSlots() }
        sameSoundActive = false
        sameSoundBase = ""
        host.setComposing("")
    }

    func switchToSameSoundMode() -> Bool {
        guard !sameSoundActive else { return false }
        sameSoundActive = true
        sameSoundBase = ""
        host.setComposing("")
        return true
    }

    func resetForRegularInputModeSwitch() {
        if zhuyinActive {
            zhuyinActive = false
            clearZhuyinSlots()
            host.clearCandidates()
            host.notifyCandidates()
        }
        if sameSoundActive {
            sameSoundActive = false
            sameSoundBase = ""
            host.setComposing("")
        }
    }

    func toggleZhuyinForCommand() -> Bool {
        zhuyinActive.toggle()
        if zhuyinActive {
            sameSoundActive = false; sameSoundBase = ""
            pinyinActive = false; pinyinBuffer = ""
        }
        return zhuyinActive
    }

    func beginPinyinModeForCommand(simplified: Bool) {
        pinyinActive = true
        pinyinSimplified = simplified
        zhuyinActive = false
        clearZhuyinSlots()
        sameSoundActive = false
        sameSoundBase = ""
        pinyinBuffer = ""
        host.clearCandidates()
    }

    func endPinyinModeForCommand() {
        pinyinActive = false
        pinyinBuffer = ""
        host.clearCandidates()
    }

    func toggleSameSoundForCommand() -> Bool {
        sameSoundActive.toggle()
        if sameSoundActive {
            zhuyinActive = false; clearZhuyinSlots()
            pinyinActive = false; pinyinBuffer = ""
            sameSoundBase = ""; host.setComposing("")
        } else {
            sameSoundBase = ""; host.setComposing("")
        }
        return sameSoundActive
    }

    func resetAllForPinCommand() {
        zhuyinActive = false; clearZhuyinSlots()
        sameSoundActive = false; sameSoundBase = ""
        pinyinActive = false; pinyinBuffer = ""
    }

    func resetSpecialModesForModeCommand() {
        zhuyinActive = false; clearZhuyinSlots()
        sameSoundActive = false; sameSoundBase = ""
        pinyinActive = false; pinyinBuffer = ""
    }
}
#else
/// MINIMAL build: zhuyin/pinyin/same-sound modes are compiled out; keep the API
/// surface as no-ops so controller call sites stay valid without embedding helpers.
final class ReverseLookupModes {
    init(host: ReverseLookupModeHost, lookup: ZhuyinLookup) {}

    var isZhuyinMode: Bool { false }
    var isPinyinMode: Bool { false }
    var isSameSoundMode: Bool { false }
    var isInSpecialMode: Bool { false }
    var isPinyinSimplified: Bool { true }

    func handleZhuyinSymbol(_ zy: String) {}
    func handleZhuyinTone(_ tone: String) {}
    func handleZhuyinSpace() {}
    func exitZhuyinMode() {}
    func handleZhuyinBackspaceIfActive() -> Bool { false }
    func clearZhuyinSlots() {}

    func exitPinyinMode() {}
    func handlePinyinLetter(_ ch: String) {}
    func handlePinyinTone(_ tone: Int) {}
    func handlePinyinSpace() {}
    func handlePinyinBackspace() {}
    func handlePinyinEscape() {}
    func selectPinyinCandidate(at index: Int) {}

    func handleSameSoundDirectLetter(_ char: String) -> Bool { false }
    func handleSameSoundEnterIfActive() -> Bool { false }
    func handleCandidateSelection(at index: Int) -> Bool { false }
    func preCommitRecordSameSoundIfNeeded(text: String) {}
    func beginSameSoundStepIfNeeded(text: String) -> Bool { false }
    func finishCommitSameSound() -> Bool { false }
    func clearSameSoundBase() {}

    func resetForEscape() {}
    func switchToZhuyinMode() {}
    func switchToSameSoundMode() -> Bool { false }
    func resetForRegularInputModeSwitch() {}
    func toggleZhuyinForCommand() -> Bool { false }
    func beginPinyinModeForCommand(simplified: Bool) {}
    func endPinyinModeForCommand() {}
    func toggleSameSoundForCommand() -> Bool { false }
    func resetAllForPinCommand() {}
    func resetSpecialModesForModeCommand() {}
}
#endif
