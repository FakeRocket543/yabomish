import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

// 端點管理模組——自 AITab.swift 拆出（issue #1 P3）。
// 狀態（endpointRows 等 @State、EndpointRow）仍在主結構本體；此檔只放已存端點視圖與存取。

extension AITab {
    // MARK: - 端點管理

    var endpointSection: some View {
        SettingsSection(title: "已存端點",
                        footnote: "儲存常用 API 端點：名稱可在下方「一鍵指令」的 AI 來源直接用名稱參照——改網址／模型時所有引用自動更新，不必逐列改。API key 存系統鑰匙圈（不落檔）。頂層 API 連線的 key 同樣存鑰匙圈。") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach($endpointRows) { $row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            TextField("名稱（如 openai-mini）", text: $row.name)
                                .textFieldStyle(.roundedBorder).frame(width: 170)
                            // 套用為連線＝原子搬移 URL+model+key：
                            // store setter 寫空字串會同時刪鑰匙圈＋清 plist——
                            // 端點無 key 就把 default 清掉，不然 sameTarget 命中後
                            // 會把上一家的雲端 key 發給這個端點。
                            Button("套用為連線") {
                                store.aiMode = "http"
                                store.aiBaseURL = row.baseURL
                                store.aiModel = row.model
                                store.aiAPIKey = row.apiKey
                            }
                            .buttonStyle(.link).font(Typo.caption)
                            .disabled(row.baseURL.isEmpty)
                            Button(role: .destructive) {
                                // Keychain 項目在「儲存」成功時才依 old-live 差集清除，
                                // 未儲存就關窗不會先把仍在 JSON 的端點金鑰刪掉。
                                endpointRows.removeAll { $0.id == row.id }
                                endpointDirty = true
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                        }
                        TextField("Base URL", text: $row.baseURL)
                            .textFieldStyle(.roundedBorder)
                        HStack(spacing: 8) {
                            TextField("模型", text: $row.model)
                                .textFieldStyle(.roundedBorder)
                            SecureField("API key（存鑰匙圈）", text: $row.apiKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        if let msg = endpointProblems[row.id] {
                            Text(msg).font(Typo.caption).foregroundStyle(Typo.error)
                        }
                    }
                    .onChange(of: row.name) { endpointDirty = true }
                    .onChange(of: row.baseURL) { endpointDirty = true }
                    .onChange(of: row.model) { endpointDirty = true }
                    .onChange(of: row.apiKey) { endpointDirty = true }
                    if row.id != endpointRows.last?.id { Divider() }
                }
                HStack {
                    Button {
                        endpointRows.append(EndpointRow()); endpointDirty = true
                    } label: { Label("新增端點", systemImage: "plus") }
                    // 服務商目錄搬到端點層——選一個直接長出一列（帶 baseURL/首個模型）
                    Menu {
                        ForEach(catalog) { p in
                            Button(p.name) {
                                endpointRows.append(EndpointRow(
                                    name: p.id,
                                    baseURL: p.api ?? "",
                                    model: p.modelIDs.first ?? ""))
                                endpointDirty = true
                            }
                        }
                    } label: {
                        Text(catalog.isEmpty ? "目錄載入中…" : "從服務商目錄新增…")
                            .font(Typo.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .disabled(catalog.isEmpty)
                    if let err = catalogError {
                        Text("目錄下載失敗：\(err)").font(Typo.caption).foregroundStyle(Typo.warning)
                    }
                    Spacer()
                    Text(endpointStatus).font(Typo.caption).foregroundStyle(.secondary)
                    Button("儲存") { saveEndpoints() }.disabled(!endpointDirty || !endpointProblems.isEmpty)
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            .padding(.top, 4)
        }
    }

    /// 每列端點的錯誤（列 id → 原因）。名稱重複的第二列起報錯；任一列有錯誤時「儲存」停用。
    var endpointProblems: [UUID: String] {
        var out: [UUID: String] = [:]
        var seen = Set<String>()
        for row in endpointRows {
            var msgs: [String] = []
            if let p = AIConfigValidation.endpointProblem(name: row.name, baseURL: row.baseURL) {
                msgs.append(p)
            }
            if !row.name.isEmpty, seen.contains(row.name) {
                msgs.append("端點名稱「\(row.name)」重複")
            }
            seen.insert(row.name)
            if !msgs.isEmpty { out[row.id] = msgs.joined(separator: "；") }
        }
        return out
    }

    var endpointsPath: String {
        NSHomeDirectory() + "/Library/Application Support/\(store.dataDirName)/ai-endpoints.json"
    }

    func loadEndpoints() {
        guard let data = FileManager.default.contents(atPath: endpointsPath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        else { endpointRows = []; return }
        endpointRows = dict.map { k, v in
            EndpointRow(name: k,
                        baseURL: v["baseURL"] as? String ?? "",
                        model: v["model"] as? String ?? "",
                        apiKey: AIKeychain.read(account: "endpoint/\(k)") ?? "")
        }.sorted { $0.name < $1.name }
        endpointDirty = false
    }

    /// 寫 ai-endpoints.json：API key 寫 Keychain（account endpoint/<名稱>）、
    /// JSON 只放 keyAccount 參照。key 留空＝沿用鑰匙圈舊值不清除。
    func saveEndpoints() {
        guard endpointProblems.isEmpty else { endpointStatus = "尚有錯誤，未儲存"; return }
        // 既有名稱若刪列也要清鑰匙圈
        var old: Set<String> = []
        if let data = FileManager.default.contents(atPath: endpointsPath),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            old = Set(dict.keys)
        }
        let live = Set(endpointRows.map(\.name).filter { !$0.isEmpty })
        for gone in old.subtracting(live) {
            AIKeychain.delete(account: "endpoint/\(gone)")
        }
        var dict: [String: Any] = [:]
        for row in endpointRows {
            var entry: [String: Any] = ["baseURL": row.baseURL]
            if !row.model.isEmpty { entry["model"] = row.model }
            if !row.apiKey.isEmpty {
                if AIKeychain.write(row.apiKey, account: "endpoint/\(row.name)") {
                    entry["keyAccount"] = "endpoint/\(row.name)"
                }
            } else if AIKeychain.read(account: "endpoint/\(row.name)") != nil {
                entry["keyAccount"] = "endpoint/\(row.name)"   // 沿用舊 key
            }
            dict[row.name] = entry
        }
        let endpointsURL = URL(fileURLWithPath: endpointsPath)
        try? FileManager.default.createDirectory(at: endpointsURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
            (try? data.write(to: endpointsURL, options: .atomic)) != nil
        else { endpointStatus = "寫入失敗"; return }
        endpointDirty = false
        endpointStatus = "已儲存 \(endpointRows.count) 筆，IM 端會自動重讀"
        store.postChange()
    }

}
#endif
