import Foundation

extension InputEngine {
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

    /// Testable reload entry: loads the base `tablePath` plus the local personal
    /// table at `sharedDir/word_quick_personal.tsv`. Missing/invalid personal data
    /// clears personal boosts without disabling word-quick mode.
    @discardableResult
    func reloadWordQuick(enabled: Bool, tablePath: String) -> Bool {
        reloadWordQuick(enabled: enabled, tablePath: tablePath,
                        personalPath: AppConstants.sharedDir + "/word_quick_personal.tsv")
    }

    /// Testable reload entry with an explicit personal table path (`nil` disables
    /// personal reranking). Loads `tablePath` when enabled and falls back to normal
    /// CIN mode when disabled or when the base table is missing/invalid.
    @discardableResult
    func reloadWordQuick(enabled: Bool, tablePath: String, personalPath: String?) -> Bool {
        if !enabled {
            sync {
                _wordQuick.setPersonal(nil)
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

        if let path = personalPath, let psig = WordQuickRuntime.fileSignature(path) {
            var cachedPersonal: WordQuickPersonalTable?
            sync { cachedPersonal = _wordQuick.cachedPersonal(for: psig) }
            let loadedPersonal = cachedPersonal ?? WordQuickPersonalTable(contentsOf: path)
            sync {
                if let loadedPersonal {
                    _wordQuick.installPersonal(loadedPersonal, signature: psig)
                } else {
                    _wordQuick.installPersonal(nil, signature: nil)
                }
            }
        } else {
            sync { _wordQuick.installPersonal(nil, signature: nil) }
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

    // MARK: - Internal

    func _canExtendCode(_ code: String) -> Bool {
        #if !MINIMAL
        return !cinTable.validNextKeys(after: code).isEmpty || UserSnippets.shared.hasPrefix(code)
        #else
        return !cinTable.validNextKeys(after: code).isEmpty
        #endif
    }

    func _isSnippetPrefixOrExpansion(_ code: String) -> Bool {
        #if !MINIMAL
        return UserSnippets.shared.expansion(for: code) != nil || UserSnippets.shared.hasPrefix(code)
        #else
        return false
        #endif
    }

    /// Whether `code` has exact (non-fuzzy, non-wildcard) candidates in the current engine modes.
    func _hasExactCandidatesLocked(for code: String) -> Bool {
        guard !code.isEmpty, !_isWildcard else { return false }
        if !cinTable.lookup(code).isEmpty { return true }
        if !_wordQuickCandidates(code).isEmpty { return true }
        #if !MINIMAL
        if UserSnippets.shared.expansion(for: code) != nil { return true }
        #endif
        return false
    }

    func _wordQuickHasPrefix(_ code: String) -> Bool {
        _wordQuick.hasPrefix(code, isEnglishMode: _isEnglishMode)
    }

    /// Whether `code` is a strict word-quick prefix OR a complete accepted word-quick code.
    /// Used for VRSF so a letter like v/r/s/f can finish a code instead of selecting a candidate.
    func _wordQuickExtendsOrCompletes(_ code: String) -> Bool {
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
        _currentCandidates = ranker.rank(raw: raw, code: code, prev: _lastCommittedText,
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
            _currentCandidates = ranker.rank(raw: fuzzyRaw, code: code, prev: _lastCommittedText,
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
}
