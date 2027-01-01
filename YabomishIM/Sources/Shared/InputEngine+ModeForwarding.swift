import Foundation

// MARK: - Mode handoff / reverse-lookup forwarders

extension InputEngine {
    /// 英文聯想 marked 前綴切回中文時回填 CIN 組字（模式切換緩衝交接）。
    /// 只接受一般中文模式（非特殊模式）、ASCII 字母且不超過字表最大碼長；
    /// 不自動送字，只顯示 marked 字碼與候選窗，讓使用者接續選字。
    @discardableResult
    func adoptComposingCode(_ raw: String) -> Bool { sync {
        guard !_isEnglishMode, !reverseModes.isInSpecialMode,
              !_isPinMode, !_isInCommaCommand else { return false }
        let wordQuickMax = _wordQuick.isActive ? _wordQuick.codeLength : 0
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
}
