import Cocoa

/// 本機 MCP helper（tools/yabomish_mcp.py，打包在 YabomishIM.app/Contents/Resources）的
/// sidecar 生命週期管理（#107）。
///
/// 只在 app 啟動與 prefsChanged 時評估，不在打字熱路徑上做任何事：
/// - 條件：mcpEnabled && vault 目錄存在且可寫 && 埠號 1024...65535 && helper 存在；
/// - 以 `/usr/bin/env python3` 啟動，參數 `--port/--vault/--audit-log`；
/// - 單一實例：同設定不重複啟動，設定變更時先終止舊 process 再啟動；
/// - 停用、vault/埠號無效、螢幕鎖定、app 結束時終止；不自動開隧道或連接埠轉送；
/// - helper 只綁 127.0.0.1；Python/helper 缺失時只記錄狀態錯誤，不 crash。
final class McpSidecarController {
    static let shared = McpSidecarController()

    private typealias Config = McpSidecarConfig

    /// 給 UI/除錯用的狀態文字（實際 prefs UI 也會獨立檢查 helper/Python）。
    private(set) var statusMessage = "MCP 未啟用（預設關閉）"
    private(set) var lastError: String?
    var isRunning: Bool { process?.isRunning == true }

    private var process: Process?
    private var activeConfig: Config?
    private var startingConfig: Config?
    private var pendingConfig: Config?
    private var probeGeneration = 0
    private var locked = false
    private var shuttingDown = false
    private var didObserve = false
    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// 註冊螢幕鎖定/解鎖通知（僅 IM app 啟動時呼叫一次）。
    func startObserving() {
        guard !didObserve else { return }
        didObserve = true
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.locked = true
            self?.activate()
        })
        observers.append(center.addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.locked = false
            self?.activate()
        })
    }

    /// 重新評估偏好並啟動／停止／重啟 helper。只在主執行緒操作 process 狀態。
    func activate() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.activate() }
            return
        }
        switch evaluate() {
        case .suspended(let message):
            cancelPendingStart()
            pendingConfig = nil
            lastError = nil
            statusMessage = message
            stopActive()
        case .stopped(let message):
            cancelPendingStart()
            pendingConfig = nil
            lastError = nil
            statusMessage = message
            stopActive()
        case .invalid(let message):
            cancelPendingStart()
            pendingConfig = nil
            lastError = message
            statusMessage = message
            stopActive()
        case .ready(let config):
            if let active = activeConfig, process?.isRunning == true, active == config {
                lastError = nil
                statusMessage = "執行中：http://localhost:\(config.port)/mcp（只綁 127.0.0.1）\(config.vaultPath == nil ? "；vault 工具停用" : "")"
                return
            }
            if startingConfig == config { return }
            if let running = process, running.isRunning {
                // 設定變更：先終止舊 instance，等 terminationHandler 再啟動新設定。
                pendingConfig = config
                cancelPendingStart()
                lastError = nil
                statusMessage = "重新啟動 MCP helper…"
                running.terminate()
                return
            }
            pendingConfig = nil
            start(config)
        }
    }

    /// app 結束時呼叫：立即終止 sidecar，不再自動重啟。
    func shutdown() {
        shuttingDown = true
        pendingConfig = nil
        cancelPendingStart()
        lastError = nil
        statusMessage = "MCP 已停止"
        activeConfig = nil
        if let p = process, p.isRunning {
            p.terminate()
        }
    }

    // MARK: - 評估

    private func evaluate() -> McpSidecarDecision {
        McpSidecarPlanner.evaluate(
            enabled: YabomishPrefs.mcpEnabled,
            port: YabomishPrefs.mcpPort,
            vaultPath: YabomishPrefs.mcpVaultPath,
            locked: locked,
            shuttingDown: shuttingDown,
            vaultValid: vaultIsValid,
            helperAvailable: helperURL() != nil
        )
    }

    private func vaultIsValid(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return false
        }
        return fm.isWritableFile(atPath: path)
    }

    private func helperURL() -> URL? {
        if let resources = Bundle.main.resourceURL {
            let candidate = resources.appendingPathComponent("yabomish_mcp.py")
            if FileManager.default.isReadableFile(atPath: candidate.path) { return candidate }
        }
        if let path = Bundle.main.resourcePath {
            let candidate = URL(fileURLWithPath: path).appendingPathComponent("yabomish_mcp.py")
            if FileManager.default.isReadableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - 啟動／停止

    private func cancelPendingStart() {
        probeGeneration += 1
        startingConfig = nil
    }

    private func stopActive() {
        guard let p = process else {
            activeConfig = nil
            return
        }
        activeConfig = nil
        if p.isRunning {
            p.terminate()
        } else {
            process = nil
            if let pending = pendingConfig {
                pendingConfig = nil
                _ = pending
                activate()
            }
        }
    }

    private func start(_ config: Config) {
        guard let helper = helperURL() else {
            let message = "找不到 MCP helper（yabomish_mcp.py）；請重新安裝或建置 YabomishIM"
            lastError = message
            statusMessage = message
            DebugLog.log("YabomishMCP: \(message)")
            return
        }
        startingConfig = config
        probeGeneration += 1
        let token = probeGeneration
        lastError = nil
        statusMessage = "檢查 python3 並啟動 MCP helper…"
        probePython { [weak self] available in
            guard let self else { return }
            guard self.probeGeneration == token, self.startingConfig == config else { return }
            self.startingConfig = nil
            guard case .ready(let desired) = self.evaluate(), desired == config else {
                self.activate()
                return
            }
            guard available else {
                let message = "找不到 python3（/usr/bin/env python3）；請安裝 Xcode Command Line Tools"
                self.lastError = message
                self.statusMessage = message
                DebugLog.log("YabomishMCP: \(message)")
                return
            }
            self.launch(config, helper: helper)
        }
    }

    private func probePython(completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let probe = Process()
            probe.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            probe.arguments = ["python3", "-c", "import sys"]
            probe.standardInput = FileHandle.nullDevice
            probe.standardOutput = FileHandle.nullDevice
            probe.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try probe.run()
                probe.waitUntilExit()
                ok = probe.terminationStatus == 0
            } catch {
                ok = false
            }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    private func launch(_ config: Config, helper: URL) {
        guard process?.isRunning != true else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        let args = config.arguments(
            helperPath: helper.path,
            auditLogPath: AppConstants.sharedDir + "/mcp_audit.jsonl",
            parentPid: ProcessInfo.processInfo.processIdentifier
        )
        p.arguments = ["python3"] + args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        p.standardError = errorPipe
        p.terminationHandler = { [weak self] proc in
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let stderrText = String(data: data, encoding: .utf8) ?? ""
            DispatchQueue.main.async { self?.handleExit(proc, stderrText: stderrText) }
        }
        do {
            try p.run()
            process = p
            activeConfig = config
            lastError = nil
            statusMessage = "執行中：http://localhost:\(config.port)/mcp（只綁 127.0.0.1）\(config.vaultPath == nil ? "；vault 工具停用" : "")"
            DebugLog.log("YabomishMCP: helper started pid=\(p.processIdentifier) port=\(config.port)")
        } catch {
            let message = "無法啟動 MCP helper：\(error.localizedDescription)"
            lastError = message
            statusMessage = message
            DebugLog.log("YabomishMCP: \(message)")
        }
    }

    private func handleExit(_ proc: Process, stderrText: String) {
        guard process === proc else { return }
        process = nil
        activeConfig = nil
        if let pending = pendingConfig {
            pendingConfig = nil
            _ = pending
            activate()
            return
        }
        guard !shuttingDown else { return }
        // 只有「仍應執行但 helper 意外退出」才回報錯誤；停用/鎖定/無效的預期退出維持原狀態。
        guard case .ready = evaluate() else { return }
        var message = "MCP helper 已結束（exit \(proc.terminationStatus)）"
        if let code = helperErrorCode(from: stderrText) {
            message += "：\(code)"
        }
        lastError = message
        statusMessage = message
        let detail = stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
        DebugLog.log("YabomishMCP: \(message)\(detail.isEmpty ? "" : " — \(detail)")")
    }

    private func helperErrorCode(from stderrText: String) -> String? {
        guard let data = stderrText.data(using: .utf8), !data.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = obj["error"] as? [String: Any],
              let code = error["code"] as? String else { return nil }
        return code
    }
}
