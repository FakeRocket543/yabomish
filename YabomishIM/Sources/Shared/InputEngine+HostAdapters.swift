import Foundation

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
    var commaCommandLeader: String { commandLeader }
    var commaAFMSuggestEnabled: Bool { prefs.afmSuggest }
    func commaOutputText(_ text: String) -> String { _outputText(text) }
    func commaRecordCommitForAFM(_ text: String) { recordCommitForAFM(text) }
    func commaMaybeTriggerAFM() { maybeTriggerAFM() }
    func commaSetInputMode(_ mode: InputEngine.InputMode) { _inputMode = mode }
    func commaApplyInputMode(_ mode: InputEngine.InputMode) -> String {
        reverseModes.resetSpecialModesForModeCommand()
        _isPinMode = false; _pinCode = ""; _pinPicked = []; _pinPickedKeys = []
        _currentCandidates = []; _notifyCandidates()
        _inputMode = mode
        return _modeLabel(for: mode)
    }
    func commaEnterPinMode() {
        reverseModes.resetAllForPinCommand()
        _isPinMode = true; _pinCode = ""; _pinPicked = []; _pinPickedKeys = []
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
