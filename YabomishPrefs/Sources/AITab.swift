import SwiftUI

/// AI 分頁：,,AI/,,PR 的後端設定。
///
/// 兩種模式——
///   CLI  ：spawn aiCommand（預設 /usr/bin/fm respond，Apple Intelligence 本機、
///          無 key、無網路）；可用 ollama/llama.cpp/claude 等 CLI 替換。
///   HTTP ：OpenAI Chat Completions 相容端點（provider 下拉從 models.dev
///          catalog 帶 base URL 與模型清單；自訂端點填 base_url 即可，
///          例如 `fm serve --port 11434` → http://127.0.0.1:11434/v1）。
///
/// preset 區塊直接編輯 commands.json 的 type:"preset" 條目——
/// preset key 本身就是指令（,,IG、,,FY），name 是選單顯示名，
/// prompt 支援 {clip}（剪貼簿全文）與 {input}（碼後補打字）。
/// 存檔後 postChange → IM 端 debounce 重讀 commands.json，即時生效。
struct AITab: View {
    @Bindable var store: PrefsStore

    // models.dev catalog（與 pi/hermes 同源）。dict key 才是 id——
    // entry 內沒有 id 欄位，只有 name/api/env/npm/doc/models。
    private struct Provider: Identifiable {
        let id: String
        let name: String
        let api: String?
        let doc: String?
        let modelIDs: [String]
    }
    /// 直接 decode dict：key→id，值→name/api/doc/models
    private struct ProviderDTO: Decodable {
        let name: String
        let api: String?
        let doc: String?
        let models: [String: ModelMeta]?
        struct ModelMeta: Decodable { let name: String? }
    }
    @State private var catalog: [Provider] = []
    @State private var catalogError: String? = nil
    @State private var suppressProviderWrite = false  // 回選程式化改值時跳過一次 onChange
    @State private var providerID: String = "custom"   // "custom" = 手填
    @State private var presetRows: [PresetRow] = []
    @State private var presetDirty = false
    @State private var presetStatus = ""

    private struct PresetRow: Identifiable {
        var id = UUID()
        var key = ""
        var name = ""
        var prompt = ""
    }

    var body: some View {
        SettingsPage {
            // ── 模式 ──
            SettingsSection(title: "AI 來源",
                            footnote: "輸入法裡打 ,,AI 開提問窗、,,PR 開 preset 選單，兩者都送到這裡設定的 AI；切換即時生效。") {
                SegmentedRow("模式", selection: $store.aiMode,
                             options: [("cli", "本機指令"), ("http", "API 端點")])
            }

            if store.aiMode == "cli" { cliSection } else { httpSection }
            // ── Preset ──
            SectionDivider()
            presetSection
        }
        .onAppear { loadPresets(); fetchCatalog() }
    }

    // MARK: - CLI section

    private var cliSection: some View {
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

    // MARK: - HTTP section

    private var httpSection: some View {
        Group {
            SettingsSection(title: "API 服務",
                            footnote: providerFootnote) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("服務商", selection: $providerID) {
                        Text("自訂").tag("custom")
                        ForEach(catalog) { p in
                            Text(p.name).tag(p.id)
                        }
                    }
                    .onChange(of: providerID) { _, id in
                        guard !suppressProviderWrite else { return }
                        guard let p = catalog.first(where: { $0.id == id }) else { return }
                        if let api = p.api { store.aiBaseURL = api }
                        if let first = p.modelIDs.first {
                            store.aiModel = first
                        }
                    }
                    if let p = catalog.first(where: { $0.id == providerID }),
                       let doc = p.doc, let url = URL(string: doc) {
                        Link("取得 API key（服務商官網）", destination: url)
                            .font(Typo.caption).padding(.horizontal, 12)
                    }
                    if let err = catalogError {
                        Text("catalog 下載失敗：\(err)").font(Typo.caption).foregroundStyle(Typo.warning)
                            .padding(.horizontal, 12)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "API 連線",
                            footnote: "Base URL 填服務提供的網址（本機自架通常 http://127.0.0.1:11434/v1，雲端服務商選上欄後自動帶入）；API key 到服務商後台複製貼上——接本機服務（ollama 等）可留空。") {
                VStack(spacing: 8) {
                    labeledField("Base URL（API 網址）", text: $store.aiBaseURL,
                                 placeholder: "http://127.0.0.1:11434/v1")
                    labeledField("模型名稱", text: $store.aiModel,
                                 placeholder: modelPlaceholder)
                    SecureField("API key（雲端必填，本機可留空；存本機 plist）", text: $store.aiAPIKey)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal, 12)
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var providerFootnote: String {
        "連接 AI 對話服務的網址與帳號。雲端服務商（OpenAI、Anthropic 等）選下面「服務商」自動帶入；自己架的 ollama、LM Studio、`fm serve` 選「自訂」手填網址。"
    }

    private var modelPlaceholder: String {
        if let p = catalog.first(where: { $0.id == providerID }),
           !p.modelIDs.isEmpty {
            return "例：\(p.modelIDs.prefix(3).joined(separator: "、"))"
        }
        return "例：llama3、gpt-4o（看服務支援的型號）"
    }

    private func labeledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(Typo.caption).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
        }
        .padding(.horizontal, 12)
    }

    private func fetchCatalog() {
        guard catalog.isEmpty else { return }
        let url = URL(string: "https://models.dev/api.json")!
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                if let error { catalogError = error.localizedDescription; return }
                guard let data,
                      let dict = try? JSONDecoder().decode([String: ProviderDTO].self, from: data)
                else { catalogError = "解碼失敗"; return }
                // dict key 才是 provider id——entry 內沒有 id 欄位
                catalog = dict.map { k, v in
                    Provider(id: k, name: v.name, api: v.api, doc: v.doc,
                             modelIDs: v.models?.keys.sorted() ?? [])
                }.sorted { $0.name < $1.name }
                // 進頁時 providerID 是 "custom"——若 aiBaseURL 命中 catalog 裡某家
                // 就把 picker 回選到那家（使用者不用再手動挑）。
                if providerID == "custom",
                   let hit = catalog.first(where: { $0.api == store.aiBaseURL }) {
                    // 回選是程式化改值——抑住 onChange，不蓋掉使用者已存的 aiModel
                    suppressProviderWrite = true
                    providerID = hit.id
                    suppressProviderWrite = false
                }
            }
        }.resume()
    }

    // MARK: - Preset section

    private var presetSection: some View {
        SettingsSection(title: "Preset 自訂指令",
                        footnote: "在輸入法打 ,,加上觸發碼就直接執行（,,ig→IG 貼文）；打 ,,PR 會列出全部 preset 讓你挑。提示內容可用 {clip} 代剪貼簿、{input} 代觸發碼後面接著打的字。觸發碼不要用 pr/ai 開頭（會被 ,,PR／,,AI 佔用），也別撞內建碼（zh/p/v/c/to/pys…）。") {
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
                            TextField("ig", text: $row.key)
                                .textFieldStyle(.roundedBorder).frame(width: 90)
                            TextField("IG 貼文", text: $row.name)
                                .textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                presetRows.removeAll { $0.id == row.id }; presetDirty = true
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                        }
                        TextField("提示內容：要求 AI 做什麼，{clip}/{input} 會被代換", text: $row.prompt, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(3)
                    }
                    .onChange(of: row.prompt) { presetDirty = true }
                    .onChange(of: row.key) { presetDirty = true }
                    .onChange(of: row.name) { presetDirty = true }
                    if row.id != presetRows.last?.id { Divider() }
                }
                HStack {
                    Button {
                        presetRows.append(PresetRow()); presetDirty = true
                    } label: { Label("新增 preset", systemImage: "plus") }
                    Spacer()
                    Text(presetStatus).font(Typo.caption).foregroundStyle(.secondary)
                    Button("儲存") { savePresets() }.disabled(!presetDirty)
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            .padding(.top, 4)
        }
    }

    private var commandsPath: String {
        NSHomeDirectory() + "/Library/Application Support/\(store.dataDirName)/commands.json"
    }

    private func loadPresets() {
        guard let data = FileManager.default.contents(atPath: commandsPath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        else { presetRows = []; return }
        presetRows = dict.compactMap { k, v in
            guard v["type"] as? String == "preset" else { return nil }
            return PresetRow(key: k,
                             name: v["name"] as? String ?? k,
                             prompt: v["prompt"] as? String ?? "")
        }.sorted { $0.key < $1.key }
        presetDirty = false
    }

    private func savePresets() {
        var dict: [String: Any] = [:]
        if let data = FileManager.default.contents(atPath: commandsPath),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dict = existing
        }
        // 移除全部 preset 條目後重寫（其他 type 保留）
        for (k, v) in dict {
            if (v as? [String: Any])?["type"] as? String == "preset" { dict.removeValue(forKey: k) }
        }
        for row in presetRows where !row.key.isEmpty && !row.prompt.isEmpty {
            dict[row.key] = ["type": "preset", "name": row.name, "prompt": row.prompt]
        }
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
            (try? data.write(to: URL(fileURLWithPath: commandsPath), options: .atomic)) != nil
        else { presetStatus = "寫入失敗"; return }
        presetDirty = false
        presetStatus = "已儲存 — IM 端自動重讀"
        store.postChange()
    }
}
