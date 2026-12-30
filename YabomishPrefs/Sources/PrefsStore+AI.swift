import Foundation

// AI(整段編譯期排除:nano 離線契約,MINIMAL binary 不留 ai* 鍵路徑與 Keychain 讀寫)
#if !MINIMAL
extension PrefsStore {
    var aiCommand: String {
        get { access(keyPath: \.aiCommand); return ud.string(forKey: "aiCommand") ?? "/usr/bin/fm respond {prompt}" }
        set { withMutation(keyPath: \.aiCommand) { ud.set(newValue, forKey: "aiCommand") }; postChange() }
    }
    var aiMode: String {
        get { access(keyPath: \.aiMode); return ud.string(forKey: "aiMode") ?? "cli" }
        set { withMutation(keyPath: \.aiMode) { ud.set(newValue, forKey: "aiMode") }; postChange() }
    }
    var aiBaseURL: String {
        get { access(keyPath: \.aiBaseURL); return ud.string(forKey: "aiBaseURL") ?? "http://127.0.0.1:11434/v1" }
        set { withMutation(keyPath: \.aiBaseURL) { ud.set(newValue, forKey: "aiBaseURL") }; postChange() }
    }
    var aiModel: String {
        get { access(keyPath: \.aiModel); return ud.string(forKey: "aiModel") ?? "" }
        set { withMutation(keyPath: \.aiModel) { ud.set(newValue, forKey: "aiModel") }; postChange() }
    }
    var aiAPIMode: String {
        get { access(keyPath: \.aiAPIMode); return ud.string(forKey: "aiAPIMode") ?? "chat_completions" }
        set { withMutation(keyPath: \.aiAPIMode) { ud.set(newValue, forKey: "aiAPIMode") }; postChange() }
    }
    /// 進階 body 參數（JSON 字串）：{"reasoning_effort":"low"} 之類，
    /// preset 的 extra 會覆寫同名鍵；model/messages 保留鍵不給寫。
    var aiExtra: String {
        get { access(keyPath: \.aiExtra); return ud.string(forKey: "aiExtra") ?? "" }
        set { withMutation(keyPath: \.aiExtra) { ud.set(newValue, forKey: "aiExtra") }; postChange() }
    }
    /// 全域 API key：存 macOS Keychain（service `com.yabomish.aikey.<suite>`、account "default"）。
    /// 本 app 是 owner；IM 首次讀取時系統彈「總是允許」對話——
    /// 系統對話本身是給使用者的信任證明。
    /// 舊版存在 plist 的 aiAPIKey：讀取時自動遷移進 Keychain 並清掉明文。
    var aiAPIKey: String {
        get {
            access(keyPath: \.aiAPIKey)
            if let k = AIKeychain.read(account: "default"), !k.isEmpty { return k }
            // 一次性遷移：plist 殘值搬進 Keychain 後移除明文
            if let legacy = ud.string(forKey: "aiAPIKey"), !legacy.isEmpty {
                if AIKeychain.write(legacy, account: "default") {
                    ud.removeObject(forKey: "aiAPIKey")
                    return legacy
                }
                return legacy   // Keychain 寫入失敗仍先用舊值，下輪再試
            }
            return ""
        }
        set {
            if AIKeychain.write(newValue, account: "default") {
                ud.removeObject(forKey: "aiAPIKey")   // 不留明文
            } else {
                ud.set(newValue, forKey: "aiAPIKey")  // Keychain 不可用時退回 plist
            }
            withMutation(keyPath: \.aiAPIKey) {}; postChange()
        }
    }
    /// AI 設定精靈是否完成過（prefs-app 本地狀態，IM 不讀）
    var aiSetupDone: Bool {
        get { access(keyPath: \.aiSetupDone); return ud.object(forKey: "aiSetupDone") as? Bool ?? false }
        set { withMutation(keyPath: \.aiSetupDone) { ud.set(newValue, forKey: "aiSetupDone") } }
    }
}
#endif
