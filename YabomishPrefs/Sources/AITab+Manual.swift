import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

// 手動區模組——自 AITab.swift 拆出（issue #1 P3）。
// 狀態（catalog/providerID 等）仍在主結構本體；此檔只放手動區視圖與目錄抓取。

extension AITab {
    // MARK: - 手動區（跳過精靈／進階）

    var aiSourceSection: some View {
        SettingsSection(title: "AI 來源",
                        footnote: "輸入法裡打 ,,AI 開提問窗、,,PR 開一鍵指令選單，兩者都送到這裡設定的 AI；切換即時生效。") {
            VStack(alignment: .leading, spacing: 6) {
                SegmentedRow("模式", selection: $store.aiMode,
                             options: [("cli", "本機指令"), ("http", "API 端點")])
                Button("重新執行設定精靈") {
                    wizardActive = true
                    wizardStep = .detect
                    probing = true
                    detect()
                }
                .buttonStyle(.link).font(Typo.caption)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    var cliSection: some View {
        SettingsSection(title: "AI 指令",
                        footnote: "輸入法把整個字串依空白拆開執行：第一段是程式路徑，後面是參數。{prompt} 會被你的提問取代；{clip} 代剪貼簿內容。沒寫 {prompt} 就自動接在最後。") {
            VStack(alignment: .leading, spacing: 6) {
                TextField("指令", text: $store.aiCommand)
                    .textFieldStyle(.roundedBorder)
                Text("內建（免 key、離線可用）：/usr/bin/fm respond {prompt}\n自己架好的話可以換，例如：/usr/local/bin/ollama run llama3 {prompt}")
                    .font(Typo.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    var httpSection: some View {
        SettingsSection(title: "預設 API 連線",
                        footnote: providerFootnote) {
            VStack(spacing: 8) {
                labeledField("Base URL（API 網址）", text: $store.aiBaseURL,
                             placeholder: "http://127.0.0.1:11434/v1（oMLX 用 :8000）")
                labeledField("模型名稱", text: $store.aiModel,
                             placeholder: modelPlaceholder)
                VStack(alignment: .leading, spacing: 3) {
                    labeledField("進階參數（JSON，各家 effort/reasoning）", text: $store.aiExtra,
                                 placeholder: #"{"reasoning_effort":"low"}"#)
                    if let problem = AIConfigValidation.extraJSONProblem(store.aiExtra) {
                        Text(problem).font(Typo.caption).foregroundStyle(Typo.error)
                            .padding(.horizontal, 12)
                    }
                }
                SecureField("API key（雲端必填；oMLX 等本機服務需要時填；存系統鑰匙圈）", text: $store.aiAPIKey)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 12)
                // 全域設定一鍵複製成命名端點——provider 概念收斂後的橋
                Button("存為端點…") {
                    var name = "default"
                    var n = 1
                    while endpointRows.contains(where: { $0.name == name }) {
                        n += 1; name = "default\(n)"
                    }
                    endpointRows.append(EndpointRow(name: name,
                        baseURL: store.aiBaseURL, model: store.aiModel,
                        apiKey: store.aiAPIKey))
                    endpointDirty = true
                }
                .buttonStyle(.link).font(Typo.caption)
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 8)
        }
    }

    var providerFootnote: String {
        """
        Base URL 填服務提供的網址（本機自架：Ollama http://127.0.0.1:11434/v1、LM Studio http://127.0.0.1:1234/v1、oMLX http://127.0.0.1:8000/v1；雲端可從下方「已存端點 → 從服務商目錄新增」再「套用為連線」；這組是 ,,AI 與「跟隨預設」一鍵指令用的預設連線）。API key 到服務商後台複製——接本機服務可留空，oMLX 若啟用驗證時填入其 API key。
        ⚠️ 風險提醒：本輸入法送出的 prompt／{clip} 剪貼簿內容會經過對方伺服器。雲端（尤其中國端點的 LLM 與服務商）有記錄與監管風險——敏感文字請用 Apple Intelligence 或本機自架，第三方端點自行評估後再綁定。
        建議：文字場景挑平價模型（gpt-5-mini、gemini-2.5-flash、claude-haiku 級），並在服務商後台設定每月上限與 key 到期日。
        """
    }

    var modelPlaceholder: String {
        if let p = catalog.first(where: { $0.id == providerID }),
           !p.modelIDs.isEmpty {
            return "例：\(p.modelIDs.prefix(3).joined(separator: "、"))"
        }
        return "例：qwen3、gpt-5-mini（看服務支援的型號）"
    }

    func labeledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(Typo.caption).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
        }
        .padding(.horizontal, 12)
    }

    func fetchCatalog() {
        guard catalog.isEmpty else { return }
        let url = URL(string: "https://models.dev/api.json")!
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                if let error { catalogError = error.localizedDescription; return }
                guard let data,
                      let dict = try? JSONDecoder().decode([String: ProviderDTO].self, from: data)
                else { catalogError = "解碼失敗"; return }
                catalog = dict.map { k, v in
                    Provider(id: k, name: v.name, api: v.api, doc: v.doc,
                             modelIDs: v.models?.keys.sorted() ?? [])
                }.sorted { $0.name < $1.name }
                if providerID == "custom",
                   let hit = catalog.first(where: { $0.api == store.aiBaseURL }) {
                    providerID = hit.id   // 程式化設定，不帶入服務商預設值（見 providerSelection）
                }
            }
        }.resume()
    }

}
#endif
