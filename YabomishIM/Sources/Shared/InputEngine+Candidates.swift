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
        _currentCandidates = []
        _currentItems = []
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

    // MARK: - Snippet provider helpers

    func _snippetExpansion(_ code: String) -> String? {
        guard !code.isEmpty else { return nil }
        return snippetProvider?.expansion(for: code)
    }

    func _snippetHasPrefix(_ code: String) -> Bool {
        guard !code.isEmpty else { return false }
        return snippetProvider?.hasPrefix(code) ?? false
    }

    private func _snippetItems(for code: String) -> [CandidateItem] {
        guard !code.isEmpty, let provider = snippetProvider,
              let expansion = provider.expansion(for: code) else { return [] }
        let display = provider.display(for: code) ?? expansion
        let source = provider.source(for: code) ?? .builtin
        return [CandidateItem.snippetItem(code: code, expansion: expansion,
                                          display: display, source: source)]
    }

    // MARK: - Internal

    func _canExtendCode(_ code: String) -> Bool {
        return !cinTable.validNextKeys(after: code).isEmpty || _snippetHasPrefix(code)
    }

    func _isSnippetPrefixOrExpansion(_ code: String) -> Bool {
        return _snippetExpansion(code) != nil || _snippetHasPrefix(code)
    }

    /// Whether `code` has exact (non-fuzzy, non-wildcard) candidates in the current engine modes.
    func _hasExactCandidatesLocked(for code: String) -> Bool {
        guard !code.isEmpty, !_isWildcard else { return false }
        if !cinTable.lookup(code).isEmpty { return true }
        if !_wordQuickCandidates(code).isEmpty { return true }
        if _snippetExpansion(code) != nil { return true }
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

    // MARK: - Resolved candidate list

    private func _applyResolved(_ items: [CandidateItem]) {
        _currentItems = items
        _currentCandidates = items.map(\.display)
    }

    /// Build the single resolved list read by Space/VRSF/numeric/arrow/mouse.
    func _refreshCandidates() {
        let code = _composing
        let snippets = _snippetItems(for: code)
        let pinnedKeys = _modeNormalizedPinKeys(freqTracker.pinnedKeys(forCode: code) ?? [])
        let wordItems = CandidateItem.wordItems(_wordQuickCandidates(code))
        var providers = CandidateProviders(snippets: snippets, pinnedKeys: pinnedKeys)

        if _inputMode == .j {
            let raw = cinTable.lookup(code + ",") + cinTable.lookup(code + ".")
            providers.cinExact = CandidateItem.cinItems(raw)
            providers.wordQuick = wordItems
            _applyResolved(CandidateResolver.resolve(code: code, providers: providers))
            return
        }

        let raw = _isWildcard ? cinTable.wildcardLookup(code) : cinTable.lookup(code)
        let ranked = ranker.rank(raw: raw, code: code, prev: _lastCommittedText,
                                 mode: _inputMode, cinTable: cinTable, freqTracker: freqTracker,
                                 applyPins: false)

        // Tier 6 fuzzy only when there is no exact CIN and no word-quick match.
        // Snippet (Tier 1/2) presence does not block fuzzy from appearing after it.
        if ranked.isEmpty && wordItems.isEmpty && !_isWildcard && code.count >= 2 && prefs.fuzzyMatch {
            let fuzzyRaw = ranker.fuzzyLookup(code, cinTable: cinTable)
            let fuzzyRanked = ranker.rank(raw: fuzzyRaw, code: code, prev: _lastCommittedText,
                                          mode: _inputMode, cinTable: cinTable, freqTracker: freqTracker,
                                          fuzzy: true, applyPins: false)
            providers.cinFuzzy = CandidateItem.cinItems(fuzzyRanked, tier: .fuzzyCIN)
        }

        providers.cinExact = CandidateItem.cinItems(ranked)
        providers.wordQuick = wordItems
        _applyResolved(CandidateResolver.resolve(code: code, providers: providers))
    }

    /// Map stored pin keys through active `.ts`／`.st` character conversion so a
    /// pin made on raw 體 still matches transformed 体 (and vice versa) in the resolver.
    private func _modeNormalizedPinKeys(_ keys: [String]) -> [String] {
        guard _inputMode == .ts || _inputMode == .st else { return keys }
        var seen = Set<String>()
        var out: [String] = []
        for key in keys {
            var mapped = key
            if let parsed = CandidateKey.parse(key), parsed.kind == .char {
                let converted = _inputMode == .ts
                    ? cinTable.convert(parsed.text, map: cinTable.t2s)
                    : cinTable.convert(parsed.text, map: cinTable.s2t)
                mapped = CandidateKey.char(converted)
            }
            if seen.insert(mapped).inserted { out.append(mapped) }
        }
        return out
    }

    /// Pin mode shows provider candidates (CIN + word-quick, no snippets/pins applied)
    /// so the user can pin either a character or a word-quick word.
    func _refreshPinModeCandidates() {
        let code = _pinCode
        let providers = CandidateProviders(
            snippets: [],
            pinnedKeys: [],
            cinExact: CandidateItem.cinItems(cinTable.lookup(code)),
            wordQuick: CandidateItem.wordItems(_wordQuickCandidates(code))
        )
        _applyResolved(CandidateResolver.resolve(code: code, providers: providers))
    }

    /// Resolved item at `index`, only when it still matches the visible list
    /// (reverse-lookup modes mutate `_currentCandidates` directly and clear items).
    func _resolvedItem(at index: Int) -> CandidateItem? {
        guard index >= 0, index < _currentItems.count, index < _currentCandidates.count else {
            return nil
        }
        let item = _currentItems[index]
        guard item.display == _currentCandidates[index] else { return nil }
        return item
    }

    /// Commit one candidate by payload (snippet expansion vs char/word text).
    func _commitCandidate(at index: Int) {
        guard index >= 0, index < _currentCandidates.count else { return }
        if let item = _resolvedItem(at: index) {
            #if !MINIMAL
            if item.kind == .snippet {
                _commitSnippet(item.payload)
                return
            }
            #endif
            _commitText(item.payload)
        } else {
            _commitText(_currentCandidates[index])
        }
    }
}
