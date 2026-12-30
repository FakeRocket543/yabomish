import Foundation

// 一次性遷移、動態 domain 鍵與 per-app 模式記憶等直接讀寫 defaults 的輔助函式。
extension YabomishPrefs {
    /// Deprecated — 舊版用 bigramSuggest 控制所有聯想，已遷移。
    static func migrateLegacyPrefs() {
        let standard = UserDefaults.standard
        // One-time migration: copy old standard-only values into the shared suite
        // so existing users keep their settings when the IM moves to the suite.
        let migrationFlag = "yabomishMigratedToSuite_v1"
        if !standard.bool(forKey: migrationFlag) {
            let knownKeys = [
                "autoCommit", "panelPosition", "fixedAlignment", "fixedAlpha", "fixedYOffset",
                "fontSize", "fixedFontSize", "showCodeHint", "zhuyinReverseLookup",
                "toastFontSize", "toastOpacity", "toastFontStyle", "toastTextColor",
                "toastStroke", "toastStrokeColor", "toastStrokeWidth", "showActivateToast", "menuBarLabel",
                "appearanceMode",
                "homophoneMultiReading", "homophoneAutoExit", "suggestEnabled", "useNewEngine",
                "fuzzyMatch", "suggestStrategy", "wordCorpus", "regionVariant", "charSuggest",
                "emojiSuggest", "emojiFirst", "suggestPreselect", "corpusVariant", "shiftDigitOutput",
                "englishToggleKey", "inputModePolicy", "allowSecureInput", "englishSuggest", "englishNextWord", "englishPanelMode", "visualEffects",
                "punctuationPairing", "debugMode", "highContrast", "syncFolder", "currentContext",
                "domainOrder", "suggestLayerOrder", "outputSimplified", "composingCodeCase",
                "modeIndicatorStyle", "modeIndicatorFontSize", "modeIndicatorBgOpacity",
                "modeIndicatorX", "modeIndicatorY"
            ]
            for key in knownKeys {
                if defaults.object(forKey: key) == nil, let value = standard.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
            for (key, value) in standard.dictionaryRepresentation() where key.hasPrefix("domain_") {
                if defaults.object(forKey: key) == nil {
                    defaults.set(value, forKey: key)
                }
            }
            // 上面是直接寫 defaults（未走 setter），需手動重讀讓快照同步。
            refreshSnapshot()
            standard.set(true, forKey: migrationFlag)
        }

        if let old = defaults.object(forKey: "bigramSuggest") as? Bool, old {
            if defaults.object(forKey: "charSuggest") == nil { charSuggest = true }
        }
        for key in ["bigramSuggest", "communityBoost", "contextMode", "wordSuggest", "chengyuFirst"] {
            defaults.removeObject(forKey: key)
            standard.removeObject(forKey: key)
        }
    }

    // MARK: - Per-app 模式記憶（remember 策略的持久層；不進 snapshot——非熱讀）

    private static let appModeMemoryKey = "appModeMemory"
    /// 全域中英模式共用鍵(issue #31):inputModePolicy="global" 時的唯一事實來源。
    private static let globalEnglishModeKey = "globalEnglishMode"

    /// 讀某 bundle-id 上次明示的模式（true=英文）；無記錄回 nil。
    static func rememberedEnglishMode(bundleID: String) -> Bool? {
        (defaults.dictionary(forKey: appModeMemoryKey)?[bundleID] as? Bool)
    }

    /// 寫某 bundle-id 的模式記憶。僅使用者明示切換（shift/選單）時呼叫——
    /// 政策驅動的啟用推送不寫，表內只留「意圖」，不留「衍生狀態」。
    /// 同寫全域鍵:無論政策一律寫(最後切換者贏),policy 只影響讀——
    /// 未選 global 者此鍵躺著無害,日後切政策無縫銜接。寫入咽喉本來就
    /// 收斂在此(shift 與選單兩路),正確性由收斂結構保證。
    static func recordEnglishMode(bundleID: String, english: Bool) {
        var table = defaults.dictionary(forKey: appModeMemoryKey) ?? [:]
        table[bundleID] = english
        defaults.set(table, forKey: appModeMemoryKey)
        defaults.set(english, forKey: globalEnglishModeKey)
    }

    /// 讀全域中英模式(issue #31);無記錄回 false(中文)。照 per-app 先例直讀
    /// defaults 不進 snapshot——啟用瞬間才讀,不在打字熱路徑。
    static func readGlobalEnglishMode() -> Bool {
        defaults.object(forKey: globalEnglishModeKey) as? Bool ?? false
    }

    // MARK: - Domain dictionary helpers

    /// Domain dictionary toggle (per-domain key, e.g. "domain_it")
    static func domainEnabled(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? false
    }

    static func setDomainEnabled(_ key: String, _ value: Bool) {
        defaults.set(value, forKey: key)
    }

    /// Domain priority: smaller = higher priority (like nice). Default 0.
    static func domainPriority(_ key: String) -> Int {
        defaults.object(forKey: key + "_pri") as? Int ?? 0
    }

    static func setDomainPriority(_ key: String, _ value: Int) {
        defaults.set(value, forKey: key + "_pri")
    }
}
