import Foundation

// 聯想（suggestion）與 AFM 停頓補全偏好。
extension YabomishPrefs {
    // MARK: - Suggestion system

    /// Master switch for suggestion system
    static var suggestEnabled: Bool {
        get { snapshotValue(\.suggestEnabled) }
        set {
            defaults.set(newValue, forKey: "suggestEnabled")
            refreshSnapshot()
        }
    }

    /// 純聯想態（打完字、composing 空）方向鍵是否瀏覽候選；關＝穿透給 app。
    static var arrowNavigateSuggest: Bool {
        get { snapshotValue(\.arrowNavigateSuggest) }
        set {
            defaults.set(newValue, forKey: "arrowNavigateSuggest")
            refreshSnapshot()
        }
    }

    /// AFM 背景補全（停頓 1.2s 觸發，預設關；需 macOS 26 + FoundationModels）。
    static var afmSuggest: Bool {
        get { snapshotValue(\.afmSuggest) }
        set {
            defaults.set(newValue, forKey: "afmSuggest")
            refreshSnapshot()
        }
    }

    /// AFM 候選數（1...3，越界夾限；每次額外一條多一次 respond，停頓非同步）。
    static var afmCandidateCount: Int {
        get { snapshotValue(\.afmCandidateCount) }
        set {
            defaults.set(min(3, max(1, newValue)), forKey: "afmCandidateCount")
            refreshSnapshot()
        }
    }

    /// AFM 停頓秒數（0.5–10 秒，越界夾限）。
    static var afmPauseSeconds: Double {
        get { snapshotValue(\.afmPauseSeconds) }
        set {
            defaults.set(min(10.0, max(0.5, newValue)), forKey: "afmPauseSeconds")
            refreshSnapshot()
        }
    }

    /// 一般聯想候選窗停留秒數（0=不清除；0–10 秒，越界夾限）。
    /// 舊版共用 afmDisplayTimeout；首次升級 snapshot fallback 舊值，之後兩者獨立。
    static var suggestDisplayTimeout: Double {
        get { snapshotValue(\.suggestDisplayTimeout) }
        set {
            defaults.set(min(10.0, max(0, newValue)), forKey: "suggestDisplayTimeout")
            refreshSnapshot()
        }
    }

    /// AFM 建議顯示秒數（0=不清除；0–10 秒，越界夾限）。
    static var afmDisplayTimeout: Double {
        get { snapshotValue(\.afmDisplayTimeout) }
        set {
            defaults.set(min(10.0, max(0, newValue)), forKey: "afmDisplayTimeout")
            refreshSnapshot()
        }
    }

    /// AFM 模式：false = 續寫最後一段；true = 建議下一句開頭（同開時下一句優先）。
    static var afmNextSentence: Bool {
        get { snapshotValue(\.afmNextSentence) }
        set {
            defaults.set(newValue, forKey: "afmNextSentence")
            refreshSnapshot()
        }
    }

    /// AFM 英數模式 opt-in(POC,預設關):開啟後英數模式也觸發/顯示停頓補全。
    /// 不進遷移鍵清單——與 afm* 家族一致,各 suite 獨立。
    static var afmInEnglishMode: Bool {
        get { snapshotValue(\.afmInEnglishMode) }
        set {
            defaults.set(newValue, forKey: "afmInEnglishMode")
            refreshSnapshot()
        }
    }

    /// Fuzzy match: try adjacent-key substitution when no candidates found
    static var fuzzyMatch: Bool {
        get { snapshotValue(\.fuzzyMatch) }
        set {
            defaults.set(newValue, forKey: "fuzzyMatch")
            refreshSnapshot()
        }
    }

    /// 策略：general（詞級→詞庫→字級）/ domain（詞庫→詞級→字級）/ char（字級→詞級→詞庫）
    static var suggestStrategy: String {
        get { snapshotValue(\.suggestStrategy) }
        set {
            defaults.set(newValue, forKey: "suggestStrategy")
            defaults.removeObject(forKey: "suggestLayerOrder")   // 舊策略改寫後，完整順序失效（FEAT-004）
            refreshSnapshot()
        }
    }

    /// 詞級語料：moedict / wiki / news
    static var wordCorpus: String {
        get { snapshotValue(\.wordCorpus) }
        set {
            defaults.set(newValue, forKey: "wordCorpus")
            refreshSnapshot()
        }
    }

    /// 地區用詞：tw / cn
    static var regionVariant: String {
        get { snapshotValue(\.regionVariant) }
        set {
            defaults.set(newValue, forKey: "regionVariant")
            refreshSnapshot()
        }
    }

    /// Char-level suggestions (bigram, trigram)
    static var charSuggest: Bool {
        get { snapshotValue(\.charSuggest) }
        set {
            defaults.set(newValue, forKey: "charSuggest")
            refreshSnapshot()
        }
    }

    /// 聯想列是否包含 Emoji 建議（Unicode CLDR 字元對照）
    static var emojiSuggest: Bool {
        get { snapshotValue(\.emojiSuggest) }
        set {
            defaults.set(newValue, forKey: "emojiSuggest")
            refreshSnapshot()
        }
    }

    /// Emoji 建議位置：true = 排聯想列最前（既有行為）；false = 文字聯想優先，有剩餘空間才顯示
    static var emojiFirst: Bool {
        get { snapshotValue(\.emojiFirst) }
        set {
            defaults.set(newValue, forKey: "emojiFirst")
            refreshSnapshot()
        }
    }

    /// 完整聯想層順序（FEAT-004）。字串陣列，四個層 id（word／domain／char／emoji）各一次。
    /// 空陣列或沒有這個鍵時，沿用 suggestStrategy 與 emojiFirst 推導（見 SuggestionLayerOrder）。
    static var suggestLayerOrder: [String] {
        get { defaults.stringArray(forKey: "suggestLayerOrder") ?? [] }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: "suggestLayerOrder") }
            else { defaults.set(newValue, forKey: "suggestLayerOrder") }
        }
    }

    /// 語料下載等級（網路版）："lite"（預設，基礎語料約 15MB）或 "full"（全量語料＋專業詞典）。
    /// 由安裝程式在安裝時寫入；只有純聯想顯示資料不存在時的下載行為會參考它。
    static var corpusVariant: String {
        get { snapshotValue(\.corpusVariant) }
        set {
            defaults.set(newValue, forKey: "corpusVariant")
            refreshSnapshot()
        }
    }

    /// 聯想列預先反白第一個候選（預設關：純聯想顯示不反白，升級使用者如偏好舊觀感可開啟）。
    /// 關閉時數字鍵仍可直接選詞、方向鍵從第一個候選開始導航。
    /// 僅影響純聯想顯示（組字已空）；組字候選一律反白第一個，不受此偏好影響。
    static var suggestPreselect: Bool {
        get { snapshotValue(\.suggestPreselect) }
        set {
            defaults.set(newValue, forKey: "suggestPreselect")
            refreshSnapshot()
        }
    }

    /// 候選／聯想顯示時 Shift+數字鍵的輸出："symbol"（預設，!@#$%^&*()）或 "digit"（1234567890）。
    /// 僅影響候選顯示中；idle 狀態的 Shift+數字恆為符號，組字中的 Shift+8 萬用碼不受此偏好影響。
    static var shiftDigitOutput: String {
        get { snapshotValue(\.shiftDigitOutput) }
        set {
            defaults.set(newValue, forKey: "shiftDigitOutput")
            refreshSnapshot()
        }
    }
}
