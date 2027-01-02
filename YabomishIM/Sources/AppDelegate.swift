import Cocoa
import InputMethodKit

class NSManualApplication: NSApplication {
    private let appDelegate = AppDelegate()
    override init() {
        super.init()
        self.delegate = appDelegate
    }
    required init?(coder: NSCoder) { fatalError() }
}

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    static var server = IMKServer()
    /// prefsChanged 去抖用：連續通知只觸發最後一次網域詞庫重載
    private static var reloadDomainsWork: DispatchWorkItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Input methods still need an activatable policy when showing prefs/open panels.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let name = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String
        Self.server = IMKServer(name: name, bundleIdentifier: Bundle.main.bundleIdentifier)
        DebugLog.log("YabomishIM: Server started, connection=\(name ?? "nil")")
        let ver = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        // 不在此觸碰 WikiCorpus.shared——其 init 會同步載入全部語料，避免拉慢啟動
        DebugLog.log("YabomishIM: build=\(ver)")
        YabomishPrefs.migrateLegacyPrefs()
        SoundEffectPlayer.shared.refreshEnabledState()
        ModeIndicatorController.shared.start()
        YabomishInputController.startBackgroundTasks()
        // ,,B/,,F 的 app 切換歷史：越早開始記錄越完整
        AppSwitchTracker.warmUp()
        // YabomishPrefs 儲存快捷碼／匯入字表後會廣播此通知，等同 ,,RL：重載字表與自訂指令
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.yabomish.reloadTables"), object: nil, queue: .main
        ) { _ in Self.reloadTables() }
        // 本機 MCP helper sidecar（#107）：只在啟動與 prefsChanged 評估，不在打字熱路徑。
        McpSidecarController.shared.startObserving()
        McpSidecarController.shared.activate()
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { _ in
            // 音效開關可能在偏好設定開啟；等 snapshot 更新後在背景預載，不阻塞通知處理
            DispatchQueue.main.async {
                YabomishPrefs.refreshSnapshot()
                YabomishInputController.reloadWordQuickSettings()
                SoundEffectPlayer.shared.refreshEnabledState()
                // 先重讀 snapshot，再依 mcpEnabled/mcpPort/mcpVaultPath 啟動／停止／重啟 sidecar
                McpSidecarController.shared.activate()
            }
            // 去抖 0.5s：連續 prefsChanged（如拖曳字級）只重載一次網域詞庫
            Self.reloadDomainsWork?.cancel()
            let work = DispatchWorkItem {
                WikiCorpus.shared.reloadDomains()
                CommaCommandRunner.reload()   // commands.json（含 preset）也跟著重讀
            }
            Self.reloadDomainsWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // app 結束時務必終止 MCP helper，避免留孤兒 process
        McpSidecarController.shared.shutdown()
    }

    /// ,,RL 語意：重載字表（含 tables/*.txt 擴充表）與自訂指令、snippets
    private static func reloadTables() {
        YabomishInputController.reloadTable()
        CommaCommandRunner.reload()
        #if !MINIMAL
        UserSnippets.shared.reload()
        #endif
    }
}
