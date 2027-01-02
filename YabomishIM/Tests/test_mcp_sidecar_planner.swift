import Foundation

func testMcpSidecarPlanner() {
    let validVault: (String) -> Bool = { $0 == "/vault" }

    func decision(enabled: Bool = true, port: Int = 8080, vault: String = "/vault",
                  locked: Bool = false, shuttingDown: Bool = false,
                  helper: Bool = true) -> McpSidecarDecision {
        McpSidecarPlanner.evaluate(
            enabled: enabled, port: port, vaultPath: vault, locked: locked,
            shuttingDown: shuttingDown, vaultValid: validVault, helperAvailable: helper
        )
    }

    if case .stopped = decision(enabled: false) {} else { check(false, "disabled -> stopped") }
    if case .suspended = decision(locked: true) {} else { check(false, "locked -> suspended") }
    if case .stopped = decision(shuttingDown: true) {} else { check(false, "shutdown -> stopped") }
    if case .invalid = decision(port: 1023) {} else { check(false, "port < 1024 invalid") }
    if case .invalid = decision(port: 65536) {} else { check(false, "port > 65535 invalid") }
    if case .invalid = decision(helper: false) {} else { check(false, "missing helper invalid") }
    if case .invalid = decision(vault: "/missing") {} else { check(false, "invalid nonempty vault rejected") }

    if case .ready(let cfg) = decision() {
        checkEqual(cfg, McpSidecarConfig(port: 8080, vaultPath: "/vault"), "valid vault config")
    } else { check(false, "enabled valid vault should be ready") }

    // Vault-less startup is allowed: selection/context work, vault tools disabled.
    if case .ready(let cfg) = decision(vault: "") {
        checkEqual(cfg, McpSidecarConfig(port: 8080, vaultPath: nil), "empty vault -> vault-less ready")
        let args = cfg.arguments(helperPath: "/app/yabomish_mcp.py",
                                 auditLogPath: "/data/mcp_audit.jsonl", parentPid: 1234)
        checkEqual(args.first, "/app/yabomish_mcp.py", "helper arg first")
        checkEqual(args[args.firstIndex(of: "--port")! + 1], "8080", "port arg")
        checkEqual(args[args.firstIndex(of: "--parent-pid")! + 1], "1234", "parent pid arg")
        checkEqual(args[args.firstIndex(of: "--audit-log")! + 1], "/data/mcp_audit.jsonl", "audit arg")
        check(!args.contains("--vault"), "vault-less args omit --vault")
    } else { check(false, "empty vault should still be ready") }

    if case .ready(let cfg) = decision(vault: "/vault") {
        let args = cfg.arguments(helperPath: "/app/yabomish_mcp.py",
                                 auditLogPath: "/data/audit.jsonl", parentPid: 99)
        check(args.contains("--vault"), "vault arg present when configured")
        checkEqual(args[args.firstIndex(of: "--vault")! + 1], "/vault", "vault path arg")
    } else { check(false, "valid vault should be ready") }
}
