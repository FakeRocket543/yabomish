import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

// 設定包模組——自 AITab.swift 拆出（issue #1 P3）。
// backupStatus @State 仍在主結構本體；此檔只放匯出／匯入邏輯與視圖。

extension AITab {
    // MARK: - 設定包（不含 key——key 在鑰匙圈不落檔）


    var backupSection: some View {
        SettingsSection(title: "設定包",
                        footnote: "匯出 commands.json＋ai-endpoints.json＋AI 連線設定成一個 JSON 備份；API key 在鑰匙圈、不隨檔走——匯入後到各端點補 key 即可。") {
            HStack {
                Button("匯出設定包…") { exportBundle() }
                Button("匯入設定包…") { importBundle() }
                Spacer()
                Text(backupStatus).font(Typo.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    func exportBundle() {
        guard let commandsObj = Self.readObjectFile(commandsPath),
              let endpointsObj = Self.readObjectFile(endpointsPath)
        else { backupStatus = "匯出失敗：commands.json 或 ai-endpoints.json 不是 JSON 物件"; return }
        // 匯出前移除明文 apiKey：commands.json 可能被使用者手寫過 key，不能原樣帶出（R-06）
        let cmd = AIConfigValidation.sanitizeForExport(commandsObj)
        let ep = AIConfigValidation.sanitizeEndpointsForExport(endpointsObj)
        let removedKeys = cmd.removedPlaintextKeys + ep.removedPlaintextKeys
        let bundle: [String: Any] = [
            "version": 1,
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "commands": cmd.commands,
            "endpoints": ep.endpoints,
            "settings": [
                "aiMode": store.aiMode, "aiCommand": store.aiCommand,
                "aiBaseURL": store.aiBaseURL, "aiModel": store.aiModel,
                "aiAPIMode": store.aiAPIMode,
            ],
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: bundle, options: [.prettyPrinted, .sortedKeys]) else {
            backupStatus = "匯出失敗"; return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "yabomish-ai-bundle.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            backupStatus = removedKeys > 0
                ? "已匯出（已移除 \(removedKeys) 個明文 key）"
                : "已匯出（不含 key）"
        } catch { backupStatus = "寫檔失敗" }
    }

    /// 讀取 JSON 物件檔。檔案不存在視為空物件；存在但讀不到或不是物件則回傳 nil。
    static func readObjectFile(_ path: String) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: path) else { return [:] }
        guard let d = FileManager.default.contents(atPath: path),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return nil }
        return obj
    }

    func importBundle() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { backupStatus = "匯入已取消"; return }
        guard let data = try? Data(contentsOf: url),
              let bundle = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { backupStatus = "匯入失敗：檔案不是 JSON 物件，未寫入任何檔案"; return }
        // 寫入前先驗證版本與形狀，不通過就什麼都不寫
        if let problem = AIConfigValidation.bundleProblem(bundle) {
            backupStatus = "匯入失敗：\(problem)，未寫入任何檔案"
            return
        }
        guard let commands = bundle["commands"] as? [String: Any],
              let endpoints = bundle["endpoints"] as? [String: Any],
              let commandsData = try? JSONSerialization.data(
                  withJSONObject: commands, options: [.prettyPrinted, .sortedKeys]),
              let endpointsData = try? JSONSerialization.data(
                  withJSONObject: endpoints, options: [.prettyPrinted, .sortedKeys])
        else { backupStatus = "匯入失敗：無法編碼設定包內容，未寫入任何檔案"; return }
        // D-4：鍵必須符合與存檔相同的規則，且不可與快捷碼同碼。有任何違規就整包不寫入。
        let keyProblems = AIConfigValidation.bundleKeyProblems(
            commands,
            cinCodes: ShortcutFileStore.cinCodesIfAvailable(),
            shortcutCodes: ShortcutFileStore.shortcutCodesOnDisk())
        if !keyProblems.isEmpty {
            backupStatus = "匯入失敗：設定包有不合規的鍵（最多列 5 個）：" +
                keyProblems.joined(separator: "；") + "。未寫入任何檔案"
            return
        }
        // shell 條目會經 /bin/zsh -c 執行，寫入前請使用者確認
        let shellCount = AIConfigValidation.shellEntryCount(commands)
        if shellCount > 0 {
            let alert = NSAlert()
            alert.messageText = "匯入設定包？"
            alert.informativeText = "這個設定包含 \(shellCount) 個 shell 指令，會經 /bin/zsh -c 執行。匯入會取代目前的 commands.json 與 ai-endpoints.json。"
            alert.addButton(withTitle: "匯入")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else {
                backupStatus = "已取消匯入"
                return
            }
        }
        // 逐檔寫入並檢查結果。commands.json 寫失敗就不碰端點與設定；每個檔案寫成功後才重新載入它的畫面資料。
        let dir = (commandsPath as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try commandsData.write(to: URL(fileURLWithPath: commandsPath), options: .atomic)
        } catch {
            backupStatus = "匯入失敗：無法寫入 commands.json，未變更任何檔案"
            return
        }
        loadPresets()
        store.postChange()
        do {
            try endpointsData.write(to: URL(fileURLWithPath: endpointsPath), options: .atomic)
        } catch {
            backupStatus = "部分匯入：指令已寫入 \(commands.count) 筆，ai-endpoints.json 寫入失敗（端點與連線設定未變更）"
            return
        }
        loadEndpoints()
        if let s = bundle["settings"] as? [String: Any] {
            if let v = s["aiMode"] as? String { store.aiMode = v }
            if let v = s["aiCommand"] as? String { store.aiCommand = v }
            if let v = s["aiBaseURL"] as? String { store.aiBaseURL = v }
            if let v = s["aiModel"] as? String { store.aiModel = v }
            if let v = s["aiAPIMode"] as? String { store.aiAPIMode = v }
        }
        store.postChange()
        backupStatus = "已匯入：指令 \(commands.count) 筆、端點 \(endpoints.count) 筆（key 請到各端點重填）"
    }
}
#endif
