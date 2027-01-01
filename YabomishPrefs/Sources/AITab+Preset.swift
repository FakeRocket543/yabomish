import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

// 一鍵指令（Preset）模組——自 AITab.swift 拆出（issue #1 P3）。
// 狀態（presetRows 等 @State、PresetRow、defaultPresets）仍在主結構本體；此檔只放 preset 視圖與存取。

extension AITab {
    // MARK: - 一鍵指令（Preset）

    var presetSection: some View {
        SettingsSection(title: "一鍵指令",
                        footnote: "在輸入法打 ,,加上觸發碼就直接執行（,,ig→IG 貼文）；打 ,,PR 會列出全部一鍵指令讓你挑。提示內容可用 {clip} 代剪貼簿、{input} 代觸發碼後面接著打的字。觸發碼一般為 4 至 16 個小寫英文字母，1 至 3 碼不用，而且必須是空碼：不能與字表編碼、快捷碼或其他指令相同，也不能用內建碼（zh/p/v/c/to/pys…）或 pr、ai、x、unpin、afm、tr 開頭（會被內建指令攔截）；內建摘要 `sum` 是唯一例外（3 碼且可與字表同碼，只在 ,, 命名空間觸發）。每列下方會即時顯示這個觸發碼是否可用，不可用時不能儲存。每列可指定專屬 AI 來源（跟隨預設／內建／本機服務／雲端／已存端點）。敏感內容建議綁 Apple Intelligence 或本機端點。") {
            VStack(alignment: .leading, spacing: 8) {
                if !presetRows.isEmpty {
                    HStack(spacing: 8) {
                        Text("觸發碼").font(Typo.caption).foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        Text("顯示名稱").font(Typo.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                }
                ForEach($presetRows) { $row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            TextField("insg", text: $row.key)
                                .textFieldStyle(.roundedBorder).frame(width: 90)
                            TextField("IG 貼文", text: $row.name)
                                .textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                presetRows.removeAll { $0.id == row.id }; presetDirty = true
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                        }
                        if let msg = presetProblems[row.id] {
                            Text(msg).font(Typo.caption).foregroundStyle(Typo.error)
                        } else if case .usable = presetKeyStatus(for: row) {
                            Text(row.key == AIConfigValidation.builtinSummaryKey
                                 ? "✓ 內建摘要指令，可用" : "✓ 空碼，可用")
                                .font(Typo.caption).foregroundStyle(Typo.success)
                        }
                        TextField("提示內容：要求 AI 做什麼，{clip}/{input} 會被代換", text: $row.prompt, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(3)
                        Picker("AI 來源", selection: $row.aiTarget) {
                            Text("跟隨預設").tag("")
                            Text("Apple Intelligence（內建）").tag("builtin")
                            ForEach(detectedLocals, id: \.port) { o in
                                Text(o.title).tag("local:\(o.port)")
                            }
                            Text("雲端（跟隨 API 連線設定）").tag("cloud")
                            Text("pi agent（本機）").tag("agent")
                            // 存著 local:N 但該埠目前沒偵測到 → 補一列顯示，否則 picker 空白
                            if row.aiTarget.hasPrefix("local:"),
                               !detectedLocals.contains(where: { "local:\($0.port)" == row.aiTarget }) {
                                Text("本機服務（\(row.aiTarget.dropFirst("local:".count)) 埠，目前未偵測到）")
                                    .tag(row.aiTarget)
                            }
                            ForEach(endpointRows.filter { !$0.name.isEmpty }, id: \.name) { e in
                                Text("端點：\(e.name)").tag("ep:\(e.name)")
                            }
                            // 存著 ep:名稱 但端點已刪 → 補一列顯示，否則 picker 空白
                            if row.aiTarget.hasPrefix("ep:"),
                               !endpointRows.contains(where: { "ep:\($0.name)" == row.aiTarget }) {
                                Text("端點：\(row.aiTarget.dropFirst("ep:".count))（已刪除）")
                                    .tag(row.aiTarget)
                            }
                            if row.aiRaw != nil {
                                Text("自訂（保留原設定）").tag("custom-keep")
                            }
                        }
                        .pickerStyle(.menu)
                        .font(Typo.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: row.prompt) { presetDirty = true }
                    .onChange(of: row.key) { presetDirty = true }
                    .onChange(of: row.name) { presetDirty = true }
                    .onChange(of: row.aiTarget) { presetDirty = true }
                    if row.id != presetRows.last?.id { Divider() }
                }
                HStack {
                    Button {
                        presetRows.append(PresetRow()); presetDirty = true
                    } label: { Label("新增一鍵指令", systemImage: "plus") }
                    Button("匯入預設範本") {
                        for d in defaultPresets
                        where !presetRows.contains(where: { $0.key == d.key }) {
                            presetRows.append(d)
                        }
                        presetDirty = true
                    }
                    .buttonStyle(.link).font(Typo.caption)
                    Spacer()
                    Text(presetStatus).font(Typo.caption).foregroundStyle(.secondary)
                    Button("儲存") { savePresets() }.disabled(!presetDirty || !presetProblems.isEmpty)
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            .padding(.top, 4)
        }
    }

    /// 每列的錯誤（列 id → 原因，多項以「；」相接）。任一列有錯誤時「儲存」停用，列保留在畫面上不丟棄。
    /// 觸發碼的狀態由 AIConfigValidation.presetKeyStatus 判斷（純函式，測試直接呼叫）。
    var presetProblems: [UUID: String] {
        var out: [UUID: String] = [:]
        for row in presetRows {
            var msgs: [String] = []
            if presetRows.contains(where: { $0.id != row.id && $0.key == row.key }) {
                msgs.append("觸發碼「\(row.key)」重複，每個觸發碼只能有一列")
            } else {
                let st = presetKeyStatus(for: row)
                if st.blocksSave, let m = st.message(code: row.key, maxLength: 16) { msgs.append(m) }
            }
            if row.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                msgs.append("提示內容不可為空")
            }
            if !msgs.isEmpty { out[row.id] = msgs.joined(separator: "；") }
        }
        return out
    }

    /// 一列觸發碼的即時狀態。占用來源：快捷碼檔、commands.json 的非一鍵指令條目、其他列、字表。
    func presetKeyStatus(for row: PresetRow) -> AIConfigValidation.CodeStatus {
        let others = Self.nonPresetCommandKeys(path: commandsPath)
            .union(presetRows.filter { $0.id != row.id }.map(\.key))
        return AIConfigValidation.presetKeyStatus(
            row.key,
            cinCodes: ShortcutFileStore.cinCodesIfAvailable(),
            shortcutCodes: ShortcutFileStore.shortcutCodesOnDisk(),
            otherCommandKeys: others)
    }

    /// commands.json 中 type 不是 preset 的鍵。這些鍵由別的功能使用，觸發碼不可與它們相同。
    static func nonPresetCommandKeys(path: String) -> Set<String> {
        guard let data = FileManager.default.contents(atPath: path),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        var keys = Set<String>()
        for (k, v) in dict {
            let type = (v as? [String: Any])?["type"] as? String
            if type != "preset" { keys.insert(k) }
        }
        return keys
    }

    var commandsPath: String {
        NSHomeDirectory() + "/Library/Application Support/\(store.dataDirName)/commands.json"
    }

    func loadPresets() {
        guard let data = FileManager.default.contents(atPath: commandsPath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        else { presetRows = []; return }
        presetRows = dict.compactMap { k, v in
            guard v["type"] as? String == "preset" else { return nil }
            let ai = v["ai"] as? [String: Any]
            let target = Self.resolveAITarget(ai)
            return PresetRow(key: k,
                             name: v["name"] as? String ?? k,
                             prompt: v["prompt"] as? String ?? "",
                             aiTarget: target,
                             aiRaw: target == "custom-keep" ? ai : nil)
        }.sorted { $0.key < $1.key }
        presetDirty = false
    }

    /// ai dict → picker tag；無法辨識的組合回 custom-keep（儲存時原樣寫回）。
    /// 判斷要嚴——只比對「完全等於我們自己會寫出的形狀」，附帶 model/apiKey/
    /// 自訂 command 的條目一律 custom-keep，避免儲存時吃掉使用者欄位。
    static func resolveAITarget(_ ai: [String: Any]?) -> String {
        guard let ai else { return "" }
        if let ep = ai["endpoint"] as? String, !ep.isEmpty {
            // 端點參照只容許單獨存在；混搭覆寫欄位回 custom-keep 保原值
            return ai.count == 1 ? "ep:\(ep)" : "custom-keep"
        }
        let mode = ai["mode"] as? String ?? ""
        let base = ai["baseURL"] as? String ?? ""
        let clean = ai["model"] == nil && ai["apiKey"] == nil
            && ai.keys.allSatisfy { ["mode", "command", "baseURL"].contains($0) }
        if mode == "cli", clean {
            let cmd = ai["command"] as? String
            if cmd == nil || cmd == "/usr/bin/fm respond {prompt}" { return "builtin" }
            return "custom-keep"
        }
        if mode == "http", clean, ai["command"] == nil {
            if base.contains("127.0.0.1:11434") { return "local:11434" }
            if base.contains("127.0.0.1:1234") { return "local:1234" }
            if base.contains("127.0.0.1:8000") { return "local:8000" }
            if base.isEmpty { return "cloud" }
        }
        if mode == "agent",
           ai.keys.allSatisfy({ ["mode", "url"].contains($0) }) { return "agent" }
        return "custom-keep"
    }


    func savePresets() {
        guard presetProblems.isEmpty else { presetStatus = "尚有錯誤，未儲存"; return }
        var dict: [String: Any] = [:]
        if let data = FileManager.default.contents(atPath: commandsPath),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dict = existing
        }
        for (k, v) in dict {
            if (v as? [String: Any])?["type"] as? String == "preset" { dict.removeValue(forKey: k) }
        }
        for row in presetRows {
            // 名稱留空時以觸發碼當顯示名，與 IM 端的回退一致
            var entry: [String: Any] = ["type": "preset",
                                        "name": row.name.isEmpty ? row.key : row.name,
                                        "prompt": row.prompt]
            switch row.aiTarget {
            case "builtin":
                entry["ai"] = ["mode": "cli", "command": "/usr/bin/fm respond {prompt}"]
            case "cloud":
                entry["ai"] = ["mode": "http"]   // 其餘欄位沿用全域 API 連線
            case "custom-keep":
                if let raw = row.aiRaw { entry["ai"] = raw }
            default:
                if row.aiTarget.hasPrefix("local:") {
                    let port = row.aiTarget.dropFirst("local:".count)
                    entry["ai"] = ["mode": "http", "baseURL": "http://127.0.0.1:\(port)/v1"]
                }
                if row.aiTarget.hasPrefix("ep:") {
                    entry["ai"] = ["endpoint": String(row.aiTarget.dropFirst("ep:".count))]
                }
                if row.aiTarget == "agent" {
                    entry["ai"] = ["mode": "agent"]   // url 缺省走 127.0.0.1:8765/ask
                }
            }
            dict[row.key] = entry
        }
        let commandsURL = URL(fileURLWithPath: commandsPath)
        try? FileManager.default.createDirectory(at: commandsURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
            (try? data.write(to: commandsURL, options: .atomic)) != nil
        else { presetStatus = "寫入失敗"; return }
        presetDirty = false
        presetStatus = "已儲存 \(presetRows.count) 筆，IM 端會自動重讀"
        store.postChange()
    }

}
#endif
