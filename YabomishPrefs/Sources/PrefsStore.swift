import Foundation

/// Thin @Observable wrapper over the same UserDefaults keys used by YabomishPrefs (in the IM bundle).
/// All reads/writes go directly through UserDefaults — no stored copies, no duplicated defaults.
/// 啟動參數 `-prefsSuite <suite>` 可改指其他 suite（dev 變體用，例如
/// `YabomishPrefs -prefsSuite com.yabomishim.inputmethod.YabomishIMDev`）；
/// NSArgumentDomain 自動把 `-prefsSuite value` 收進 standard defaults。
@Observable final class PrefsStore {
    // internal（非 private）供 PrefsStore+*.swift 的領域擴充讀寫同一個 suite。
    @ObservationIgnored let ud = UserDefaults(suiteName:
        UserDefaults.standard.string(forKey: "prefsSuite")
        ?? "com.yabomishim.inputmethod.YabomishIM") ?? .standard

    /// IM 端 AppConstants.sharedDir 對應的資料目錄名（dev suite → YabomishDev、nano → YabomishNano）。
    static var currentDataDirName: String {
        let s = UserDefaults.standard.string(forKey: "prefsSuite") ?? ""
        if s.contains("Nano") { return "YabomishNano" }
        if s.contains("Dev") { return "YabomishDev" }
        return "Yabomish"
    }
    var dataDirName: String { Self.currentDataDirName }

    /// 目前變體的輸入法 App 名稱（stable YabomishIM／dev YabomishDev／nano YabomishNano）。
    static var imAppName: String {
        switch currentDataDirName {
        case "YabomishDev": return "YabomishDev"
        case "YabomishNano": return "YabomishNano"
        default: return "YabomishIM"
        }
    }

    /// 詞庫查詢與詞庫筆數用：目前變體資源優先，再退回其他變體與 prefs app 內嵌資源。
    static var imResourcesCandidates: [String] {
        let names = [imAppName, "YabomishIM", "YabomishDev", "YabomishNano"]
        // dev 使用者層安裝優先於系統 /Library 的 stable，避免 dev prefs 讀到 stable 語料。
        var dirs = [NSHomeDirectory() + "/Library/Input Methods/\(imAppName).app/Contents/Resources"]
        dirs += names.map { "/Library/Input Methods/\($0).app/Contents/Resources" }
        if let res = Bundle.main.resourcePath { dirs.append(res) }
        return dirs
    }

    // MARK: - IM 端變更同步（#39）

    /// IM 端（,,SG／,,X）改設定時，開著的 prefs 視窗得重讀 defaults：
    /// 收到 prefsChanged 就清掉 domainStates 快取並 bump generation；
    /// onChange 讀取 generation 的 view（SuggestionTab／ContextBar）隨之重繪、重讀。
    var generation: Int = 0

    @ObservationIgnored private var prefsObserver: (any NSObjectProtocol)?

    init() {
        prefsObserver = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            #if !MINIMAL
            domainStates.removeAll()
            #endif
            generation += 1
        }
    }

    deinit {
        if let prefsObserver {
            DistributedNotificationCenter.default().removeObserver(prefsObserver)
        }
    }

    #if !MINIMAL
    // MARK: - Domain enable/disable (dynamic keys, tracked)

    var domainStates: [String: Bool] = [:] {
        didSet { /* @Observable tracks this automatically */ }
    }

    func domainEnabled(_ key: String) -> Bool {
        access(keyPath: \.domainStates)
        return domainStates[key] ?? (ud.object(forKey: key) as? Bool ?? false)
    }

    func setDomainEnabled(_ key: String, _ val: Bool) {
        withMutation(keyPath: \.domainStates) {
            domainStates[key] = val
            ud.set(val, forKey: key)
        }
        postChange()
    }

    /// 語境套用前寫入 transient key：IM 端 refreshSnapshot 排空後套用到 engine
    /// （只寫不 post，由後續屬性 setter 的 postChange 一併通知）
    func setPendingInputMode(_ mode: String) {
        ud.set(mode, forKey: "pendingInputMode")
    }
    #endif

    func postChange() {
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.prefsChanged"), object: nil)
    }
}
