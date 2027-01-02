import Foundation

// 本機 MCP helper 偏好（#107）：預設關閉；只綁 localhost，由 AppDelegate 管理 sidecar。
extension YabomishPrefs {
    static let mcpDefaultPort = 8080

    /// 合法埠號 1024...65535；其餘一律回落預設 8080。
    static func normalizedMCPPort(_ value: Int) -> Int {
        (1024...65535).contains(value) ? value : mcpDefaultPort
    }

    /// 是否啟用本機 MCP helper（預設關）。
    static var mcpEnabled: Bool {
        get { snapshotValue(\.mcpEnabled) }
        set {
            defaults.set(newValue, forKey: "mcpEnabled")
            refreshSnapshot()
        }
    }

    /// 本機 MCP helper 監聽埠號（1024...65535，預設 8080；無效值回落 8080）。
    static var mcpPort: Int {
        get { snapshotValue(\.mcpPort) }
        set {
            defaults.set(Self.normalizedMCPPort(newValue), forKey: "mcpPort")
            refreshSnapshot()
        }
    }

    /// Vault 根目錄（空字串＝未設定，停用 vault 工具；需存在且可寫）。
    static var mcpVaultPath: String {
        get { snapshotValue(\.mcpVaultPath) }
        set {
            defaults.set(newValue, forKey: "mcpVaultPath")
            refreshSnapshot()
        }
    }
}
