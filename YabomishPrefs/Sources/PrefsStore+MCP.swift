import Foundation

// 本機 MCP helper 設定（#107）。寫入後由 IM 端 AppDelegate 收到 prefsChanged 管理 sidecar。
extension PrefsStore {
    static let mcpDefaultPort = 8080

    /// 合法埠號 1024...65535；其餘一律回落預設 8080。
    static func normalizedMCPPort(_ value: Int) -> Int {
        (1024...65535).contains(value) ? value : mcpDefaultPort
    }

    /// 是否啟用本機 MCP helper（預設關）。
    var mcpEnabled: Bool {
        get { access(keyPath: \.mcpEnabled); return ud.object(forKey: "mcpEnabled") as? Bool ?? false }
        set {
            withMutation(keyPath: \.mcpEnabled) { ud.set(newValue, forKey: "mcpEnabled") }
            postChange()
        }
    }

    /// 本機 MCP helper 監聽埠號（1024...65535，預設 8080；無效值回落 8080）。
    var mcpPort: Int {
        get {
            access(keyPath: \.mcpPort)
            let raw = ud.object(forKey: "mcpPort") as? Int ?? Self.mcpDefaultPort
            return Self.normalizedMCPPort(raw)
        }
        set {
            withMutation(keyPath: \.mcpPort) {
                ud.set(Self.normalizedMCPPort(newValue), forKey: "mcpPort")
            }
            postChange()
        }
    }

    /// Vault 根目錄（空字串＝未設定；需存在且可寫，由 NSOpenPanel 選取）。
    var mcpVaultPath: String {
        get { access(keyPath: \.mcpVaultPath); return ud.string(forKey: "mcpVaultPath") ?? "" }
        set {
            withMutation(keyPath: \.mcpVaultPath) { ud.set(newValue, forKey: "mcpVaultPath") }
            postChange()
        }
    }
}
