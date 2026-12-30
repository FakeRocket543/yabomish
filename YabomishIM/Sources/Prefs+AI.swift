import Foundation

// AI（,,AI／LLM prompt）偏好。
extension YabomishPrefs {
    /// ,,AI 指令樣板：{prompt} 為佔位符，以空白切 argv。
    /// 預設 macOS 27+ 內建 fm；可換 ollama/llama.cpp/claude 等 CLI。
    static var aiCommand: String {
        get { snapshotValue(\.aiCommand) }
        set {
            defaults.set(newValue, forKey: "aiCommand")
            refreshSnapshot()
        }
    }

    /// aiMode: "cli" spawn aiCommand；"http" POST 到 aiBaseURL（OpenAI 相容）。
    static var aiMode: String {
        get { snapshotValue(\.aiMode) }
        set {
            defaults.set(newValue, forKey: "aiMode")
            refreshSnapshot()
        }
    }

    static var aiBaseURL: String {
        get { snapshotValue(\.aiBaseURL) }
        set {
            defaults.set(newValue, forKey: "aiBaseURL")
            refreshSnapshot()
        }
    }

    static var aiModel: String {
        get { snapshotValue(\.aiModel) }
        set {
            defaults.set(newValue, forKey: "aiModel")
            refreshSnapshot()
        }
    }

    static var aiAPIMode: String {
        get { snapshotValue(\.aiAPIMode) }
        set {
            defaults.set(newValue, forKey: "aiAPIMode")
            refreshSnapshot()
        }
    }

    static var aiExtra: String {
        get { snapshotValue(\.aiExtra) }
        set {
            defaults.set(newValue, forKey: "aiExtra")
            refreshSnapshot()
        }
    }

    /// API key 存 suite plist 明文（與其他 pref 同等級的本機檔案保護）；
    /// 要更高隔離可日後搬 Keychain——launchd 行程兩者都讀得到。
    static var aiAPIKey: String {
        get { snapshotValue(\.aiAPIKey) }
        set {
            defaults.set(newValue, forKey: "aiAPIKey")
            refreshSnapshot()
        }
    }
}
