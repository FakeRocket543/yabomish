import SwiftUI
import AppKit

/// 設定 → 輸入 → 本機 MCP 工具伺服器（#107）。
/// 只讀寫偏好與複製連線資訊；不修改任何 agent 客戶端設定、不自動開 tunnel。
struct McpSettingsSection: View {
    @Bindable var store: PrefsStore
    @State private var portDraft = "8080"
    @State private var portError: String?
    @State private var vaultMessage: String?
    @State private var copiedMessage = ""
    @State private var pythonAvailable: Bool?
    @State private var helperPath: String?
    @State private var healthOK: Bool?

    var body: some View {
        SettingsSection(
            title: "本機 MCP 工具伺服器",
            footnote: "MCP（Model Context Protocol）讓本機 agent 呼叫 Yabomish 的五個工具：get_selection、get_context、search_vault、append_inbox、create_chart。helper 為 Python 標準函式庫、只綁 127.0.0.1；不自動建立 tunnel 或連接埠轉送（tunnel 預設關閉）。未選 Vault 時仍可使用 get_selection／get_context，vault 工具停用。"
        ) {
            ToggleRow(label: "啟用本機 MCP 伺服器", icon: "server.rack",
                      desc: "開啟後，輸入法啟動時會在背景執行 sidecar（Contents/Resources/yabomish_mcp.py）；停用即終止。",
                      on: $store.mcpEnabled)
            InsetDivider()

            HStack(spacing: 8) {
                Image(systemName: "number")
                    .font(.system(size: 15))
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                Text("連接埠").font(Typo.body)
                TextField("8080", text: $portDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(width: 84)
                    .onSubmit { applyPort() }
                Button("套用") { applyPort() }
                Spacer()
                if let portError {
                    Text(portError).font(Typo.caption).foregroundStyle(.red)
                } else {
                    Text("1024–65535；預設 8080").font(Typo.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 15))
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Vault 根目錄").font(Typo.body)
                    if store.mcpVaultPath.isEmpty {
                        Text("尚未選擇（仍可使用 get_selection／get_context；vault 工具停用，清除即停用 vault 工具）")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    } else {
                        Text(store.mcpVaultPath)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .foregroundStyle(vaultValid ? Color.secondary : Color.red)
                        if let message = vaultMessage ?? (vaultValid ? nil : "目錄不存在或不可寫入") {
                            Text(message).font(Typo.caption).foregroundStyle(.red)
                        }
                    }
                }
                Spacer(minLength: 8)
                Button {
                    chooseVaultDirectory()
                } label: {
                    Label("選擇目錄…", systemImage: "folder.badge.plus")
                }
                Button("清除") {
                    vaultMessage = nil
                    store.mcpVaultPath = ""
                }
                .disabled(store.mcpVaultPath.isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()

            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 15))
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                Text("伺服器網址").font(Typo.body)
                Text(serverURL)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button("複製網址") {
                    copyToPasteboard(serverURL, label: "已複製網址")
                }
                Button("複製客戶端設定") {
                    copyToPasteboard(clientConfigJSON, label: "已複製客戶端設定 JSON")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 15))
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("僅限本機 127.0.0.1（localhost）；tunnel 預設關閉")
                        .font(Typo.body)
                    Text("不自動開 SSH tunnel／連接埠轉送，也不改任何 agent 設定；只複製 JSON 供你自行貼上。對外暴露預設關閉：若自行以 tunnel 轉送，請先設定 token，否則 tunnel 後方可直接呼叫工具。")
                        .font(Typo.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: statusIcon)
                    .font(.system(size: 15))
                    .foregroundStyle(statusColor)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(statusText).font(Typo.caption)
                    Text(copiedMessage.isEmpty ? " " : copiedMessage)
                        .font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .onAppear {
            portDraft = String(store.mcpPort)
            detectRuntime()
        }
        .onChange(of: store.mcpPort) { _, newValue in
            // 不覆寫使用者正在編輯的有效草稿；只有目前草稿無效或等於舊值時才同步。
            if portError != nil || Int(portDraft.trimmingCharacters(in: .whitespacesAndNewlines)) == nil {
                portDraft = String(newValue)
                portError = nil
            }
        }
        .onChange(of: store.mcpEnabled) { _, _ in
            detectRuntime()
            if !store.mcpEnabled { healthOK = nil }
        }
        .task(id: healthTaskKey) {
            while !Task.isCancelled {
                await refreshHealth()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    // MARK: - 狀態

    private var serverURL: String { "http://localhost:\(store.mcpPort)/mcp" }

    private var clientConfigJSON: String {
        """
        {
          "mcpServers": {
            "yabomish": {
              "type": "http",
              "url": "\(serverURL)"
            }
          }
        }
        """
    }

    private var vaultValid: Bool {
        Self.validateVaultDirectory(store.mcpVaultPath)
    }

    private var healthTaskKey: String {
        "\(store.mcpEnabled)-\(store.mcpPort)-\(store.mcpVaultPath)-\(store.generation)"
    }

    private var statusText: String {
        if !store.mcpEnabled { return "未啟用（預設關閉）" }
        if helperPath == nil {
            return "找不到 MCP helper（yabomish_mcp.py）；請重新安裝或建置 YabomishIM"
        }
        if pythonAvailable == false {
            return "找不到 python3（/usr/bin/env python3）；請安裝 Xcode Command Line Tools"
        }
        if !store.mcpVaultPath.isEmpty && !vaultValid {
            return "Vault 目錄不存在或不可寫入，sidecar 不會啟動"
        }
        let vaultSuffix = store.mcpVaultPath.isEmpty ? "；vault 工具停用（未選 Vault）" : ""
        if healthOK == true {
            return "執行中：http://localhost:\(store.mcpPort)/mcp（只綁 127.0.0.1）\(vaultSuffix)"
        }
        if healthOK == false {
            return "尚未連線：IM app 未啟動、sidecar 尚未就緒或埠號被占用（localhost:\(store.mcpPort)）\(vaultSuffix)"
        }
        return "已啟用，正在檢查 sidecar 健康狀態（localhost:\(store.mcpPort)）\(vaultSuffix)"
    }

    private var statusIcon: String {
        if !store.mcpEnabled { return "pause.circle" }
        if helperPath == nil || pythonAvailable == false || (!store.mcpVaultPath.isEmpty && !vaultValid) {
            return "exclamationmark.triangle"
        }
        if healthOK == true { return "checkmark.circle.fill" }
        if healthOK == false { return "exclamationmark.triangle" }
        return "clock"
    }

    private var statusColor: Color {
        if !store.mcpEnabled { return .secondary }
        if helperPath == nil || pythonAvailable == false || (!store.mcpVaultPath.isEmpty && !vaultValid) {
            return .orange
        }
        if healthOK == true { return Typo.success }
        if healthOK == false { return .orange }
        return .secondary
    }

    @MainActor
    private func refreshHealth() async {
        guard store.mcpEnabled, helperPath != nil, pythonAvailable != false,
              store.mcpVaultPath.isEmpty || vaultValid,
              let url = URL(string: "http://127.0.0.1:\(store.mcpPort)/healthz") else {
            healthOK = nil
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.2
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            healthOK = (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            healthOK = false
        }
    }

    // MARK: - 動作

    private func applyPort() {
        let trimmed = portDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), (1024...65535).contains(value) else {
            portError = "連接埠需為 1024–65535 的整數（無效值回落 8080）"
            return
        }
        portError = nil
        store.mcpPort = value
        portDraft = String(store.mcpPort)
    }

    private func chooseVaultDirectory() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = "選擇 MCP Vault 根目錄（需存在且可寫入）"
        panel.prompt = "選擇"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path
        guard Self.validateVaultDirectory(path) else {
            vaultMessage = "所選目錄不存在或不可寫入"
            return
        }
        vaultMessage = nil
        store.mcpVaultPath = path
    }

    private func copyToPasteboard(_ string: String, label: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
        copiedMessage = label
    }

    private static func validateVaultDirectory(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return false
        }
        return fm.isWritableFile(atPath: path)
    }

    private static func resolveHelperPath() -> String? {
        var candidates = PrefsStore.imResourcesCandidates
        if let res = Bundle.main.resourcePath { candidates.append(res) }
        for dir in candidates {
            let path = dir + "/yabomish_mcp.py"
            if FileManager.default.isReadableFile(atPath: path) { return path }
        }
        return nil
    }

    private func detectRuntime() {
        helperPath = PythonProbe.resolveHelperPath()
        pythonAvailable = nil
        PythonProbe.detectPython { ok in
            pythonAvailable = ok
        }
    }
}

/// Sidecar runtime probes shared by the MCP settings section.
enum PythonProbe {
    static func detectPython(completion: @escaping (Bool) -> Void) {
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

    static func resolveHelperPath() -> String? {
        var candidates = PrefsStore.imResourcesCandidates
        if let res = Bundle.main.resourcePath { candidates.append(res) }
        for dir in candidates {
            let path = dir + "/yabomish_mcp.py"
            if FileManager.default.isReadableFile(atPath: path) { return path }
        }
        return nil
    }
}
