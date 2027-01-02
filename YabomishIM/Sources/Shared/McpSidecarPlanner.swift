import Foundation

/// Pure MCP sidecar config/decision logic (#107) shared by the IM app and unit tests.
struct McpSidecarConfig: Equatable {
    let port: Int
    /// nil = vault tools disabled (get_selection/get_context still work); non-nil = validated vault root.
    let vaultPath: String?

    /// CLI arguments for `yabomish_mcp.py`.
    func arguments(helperPath: String, auditLogPath: String, parentPid: Int32) -> [String] {
        var args = [helperPath, "--port", String(port), "--parent-pid", String(parentPid)]
        if let vaultPath { args += ["--vault", vaultPath] }
        args += ["--audit-log", auditLogPath]
        return args
    }
}

enum McpSidecarDecision: Equatable {
    case suspended(String)
    case stopped(String)
    case invalid(String)
    case ready(McpSidecarConfig)
}

enum McpSidecarPlanner {
    static func evaluate(
        enabled: Bool,
        port: Int,
        vaultPath: String,
        locked: Bool,
        shuttingDown: Bool,
        vaultValid: (String) -> Bool,
        helperAvailable: Bool
    ) -> McpSidecarDecision {
        if shuttingDown { return .stopped("MCP 已停止") }
        if locked { return .suspended("螢幕鎖定中，MCP helper 已暫停") }
        guard enabled else { return .stopped("MCP 未啟用（預設關閉）") }
        guard (1024...65535).contains(port) else {
            return .invalid("MCP 埠號無效：需在 1024–65535（無效時回落 8080）")
        }
        guard helperAvailable else {
            return .invalid("找不到 MCP helper（yabomish_mcp.py）；請重新安裝或建置 YabomishIM")
        }
        if !vaultPath.isEmpty {
            guard vaultValid(vaultPath) else {
                return .invalid("MCP Vault 目錄不存在或不可寫入")
            }
            return .ready(McpSidecarConfig(port: port, vaultPath: vaultPath))
        }
        // 空 vault 仍允許啟動：get_selection/get_context 可用，vault 工具回 vault_unavailable。
        return .ready(McpSidecarConfig(port: port, vaultPath: nil))
    }
}
