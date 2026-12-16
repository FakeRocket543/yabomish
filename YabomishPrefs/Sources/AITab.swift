import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

/// AI 分頁：,,AI／,,PR（一鍵指令）的 AI 來源設定。
///
/// 一般使用者走「設定精靈」：自動偵測可用的 AI（macOS 內建 fm／本機
/// ollama、LM Studio／雲端服務商），選一個、填最少欄位、送一句實測。
/// 進階使用者按「跳過精靈」直接編編輯指令／API 欄位（cli/http 兩種模式）。
///
/// cli ：spawn aiCommand（預設 /usr/bin/fm respond，Apple Intelligence）。
/// http ：OpenAI Chat Completions 相容端點（服務商下拉由 models.dev
///        catalog 帶 base URL 與模型清單；自訂端點手填）。
///
/// preset 區塊直接編輯 commands.json 的 type:"preset" 條目——
/// key 本身就是指令（,,ig），name 是顯示名，prompt 支援 {clip}/{input}。
struct AITab: View {
    @Bindable var store: PrefsStore

    // MARK: 精靈狀態
    private enum WizardStep { case detect, choose, configure, test }
    @State private var wizardActive = false          // 已設定過的使用者點「重新執行」
    @State private var wizardStep: WizardStep = .detect
    @State private var probing = true
    @State private var options: [AIOption] = []
    /// 偵測到的本機端點（一鍵指令每列的 AI 來源 picker 用）
    @State private var detectedLocals: [(port: Int, title: String)] = []
    @State private var chosen: AIOption?
    @State private var localModel = ""
    /// 雲端步驟的本地緩衝——直接綁 store 的話「跳過精靈」也會半套寫進全域。
    @State private var wizBaseURL = ""
    @State private var wizModel = ""
    @State private var wizAPIKey = ""
    @State private var testing = false
    @State private var testOutput = ""
    @State private var testOK: Bool? = nil

    private struct AIOption: Identifiable {
        enum Kind { case builtin, local, cloud }
        let id: String
        let kind: Kind
        let title: String
        let subtitle: String
        var baseURL: String = ""
        var models: [String] = []
    }

    // MARK: 手動模式狀態（models.dev catalog）
    private struct Provider: Identifiable {
        let id: String
        let name: String
        let api: String?
        let doc: String?
        let modelIDs: [String]
    }
    private struct ProviderDTO: Decodable {
        let name: String
        let api: String?
        let doc: String?
        let models: [String: ModelMeta]?
        struct ModelMeta: Decodable { let name: String? }
    }
    @State private var catalog: [Provider] = []
    @State private var catalogError: String? = nil
    @State private var providerID: String = "custom"

    // MARK: Preset 狀態
    @State private var presetRows: [PresetRow] = []
    @State private var presetDirty = false
    @State private var presetStatus = ""
    private struct PresetRow: Identifiable {
        var id = UUID()
        var key = ""
        var name = ""
        var prompt = ""
        /// ""=跟隨預設；builtin；local:<port>；cloud；ep:<名稱>（已存端點）；custom-keep（無法辨識的原 ai dict）
        var aiTarget = ""
        var aiRaw: [String: Any]? = nil
    }

    // MARK: 端點管理（ai-endpoints.json；preset 以名稱參照）
    @State private var endpointRows: [EndpointRow] = []
    @State private var endpointDirty = false
    @State private var endpointStatus = ""
    private struct EndpointRow: Identifiable {
        var id = UUID()
        var name = ""
        var baseURL = ""
        var model = ""
        /// 輸入框的值：存檔時寫進 Keychain（account endpoint/<名稱>），JSON 只存參照。
        var apiKey = ""
    }

    /// 內建範本（技能包）：「匯入預設範本」按 key 去重補齊，已存在的不覆寫。
    /// 清單本體在 AIConfigValidation.defaultPresets（可測試：數量、ig、key 合法）。
    private let defaultPresets: [PresetRow] = AIConfigValidation.defaultPresets.map {
        PresetRow(key: $0.key, name: $0.name, prompt: $0.prompt)
    }

    private var wizardVisible: Bool { !store.aiSetupDone || wizardActive }

    var body: some View {
        SettingsPage {
            if wizardVisible {
                wizardIntro
                wizardStepSection
            } else {
                aiSourceSection
                if store.aiMode == "cli" { cliSection } else { httpSection }
                endpointSection
            }
            SectionDivider()
            presetSection
            backupSection
        }
        .onAppear {
            loadPresets(); loadEndpoints(); fetchCatalog()
            if options.isEmpty && probing { detect() }
        }
    }

    // MARK: - 精靈

    private var wizardIntro: some View {
        SettingsSection(footnote: "打 ,,AI 可以向 AI 提問；下面的「一鍵指令」能把剪貼簿內容一鍵翻譯、改寫。先花 30 秒選好要用的 AI。") {
            VStack(alignment: .leading, spacing: 8) {
                Text(wizardTitle).font(Typo.body.weight(.semibold))
                HStack(spacing: 4) {
                    stepDot("偵測", reached: true, current: wizardStep == .detect)
                    Image(systemName: "chevron.right").font(Typo.caption).foregroundStyle(.tertiary)
                    stepDot("選擇", reached: wizardStep != .detect, current: wizardStep == .choose)
                    Image(systemName: "chevron.right").font(Typo.caption).foregroundStyle(.tertiary)
                    stepDot("設定", reached: wizardStep == .configure || wizardStep == .test,
                            current: wizardStep == .configure)
                    Image(systemName: "chevron.right").font(Typo.caption).foregroundStyle(.tertiary)
                    stepDot("測試", reached: wizardStep == .test, current: wizardStep == .test)
                    Spacer()
                    Button("跳過，直接手動設定") {
                        store.aiSetupDone = true; wizardActive = false
                    }
                    .buttonStyle(.link).font(Typo.caption)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private var wizardTitle: String {
        switch wizardStep {
        case .detect: return "偵測可用的 AI…"
        case .choose: return "選一個要用的 AI"
        case .configure: return "設定\(chosen.map { "「\($0.title)」" } ?? "")"
        case .test: return "測試連線"
        }
    }

    private func stepDot(_ label: String, reached: Bool, current: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(current ? Typo.accent : (reached ? Color.secondary : Color.secondary.opacity(0.4)))
                .font(Typo.caption)
            Text(label).font(Typo.caption)
                .foregroundStyle(current ? Color.primary : .secondary)
        }
    }

    @ViewBuilder
    private var wizardStepSection: some View {
        switch wizardStep {
        case .detect:
            SettingsSection {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在偵測 Apple Intelligence 與本機服務（ollama、LM Studio）…")
                        .font(Typo.body).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 14)
            }
        case .choose:
            SettingsSection(footnote: "只列偵測到的；沒有的話選「雲端服務商」（需要該服務的 API key）。") {
                VStack(spacing: 8) {
                    ForEach(options) { opt in
                        Button {
                            choose(opt)
                        } label: { optionRow(opt) }
                        .buttonStyle(.plain)
                    }
                    if options.isEmpty && !probing {
                        Text("沒有偵測到本機 AI。可以直接選雲端服務商，或跳過先手動設定。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        case .configure:
            configureSection
        case .test:
            testSection
        }
    }

    private func optionRow(_ opt: AIOption) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(opt.kind))
                .font(.title3).foregroundStyle(Typo.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(opt.title).font(Typo.body)
                Text(opt.subtitle).font(Typo.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(Typo.caption).foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.4)))
        .contentShape(Rectangle())
    }

    private func icon(_ kind: AIOption.Kind) -> String {
        switch kind {
        case .builtin: return "apple.logo"
        case .local: return "desktopcomputer"
        case .cloud: return "cloud"
        }
    }

    private func detect() {
        probing = true
        options = []
        Task { @MainActor in
            // 本機服務兩埠並行（async let 走 child task，不佔 main）；
            // 狀態寫回必須在 MainActor——否則 @State 更新會被丟掉、spinner 卡死。
            let fmOK = FileManager.default.isExecutableFile(atPath: "/usr/bin/fm")
            async let ollama = Self.probe(port: 11434, title: "Ollama（本機）")
            async let lmstudio = Self.probe(port: 1234, title: "LM Studio（本機）")
            var found: [AIOption] = []
            if fmOK {
                found.append(AIOption(id: "builtin", kind: .builtin,
                                      title: "Apple Intelligence（內建）",
                                      subtitle: "免金鑰、離線可用，macOS 內建"))
            }
            found.append(contentsOf: await [ollama, lmstudio].compactMap { $0 })
            found.append(AIOption(id: "cloud", kind: .cloud, title: "雲端服務商",
                                  subtitle: "OpenAI、Anthropic、Gemini 等（需 API key）"))
            options = found
            detectedLocals = found.filter { $0.kind == .local }.compactMap { o in
                o.baseURL.contains(":11434") ? (11434, o.title)
                    : o.baseURL.contains(":1234") ? (1234, o.title) : nil
            }
            probing = false
            wizardStep = .choose   // 偵測完成 → 進選擇步驟（沒這行 spinner 永卡）
        }
    }

    /// ollama 沒 pull 過模型時 /v1/models 回 data=[]——回 nil 之前先看 models：
    /// 有端點沒模型也列出（subtitle 退化），讓使用者知道服務在。
    private static func probe(port: Int, title: String) async -> AIOption? {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/models")!)
        req.timeoutInterval = 0.7
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let models = ((obj["data"] as? [[String: Any]]) ?? [])
            .compactMap { $0["id"] as? String }.sorted()
        let sub = models.isEmpty ? "偵測到端點（尚未安裝模型）"
                                 : "本機服務，偵測到 \(models.count) 個模型"
        return AIOption(id: "port\(port)", kind: .local, title: title, subtitle: sub,
                        baseURL: "http://127.0.0.1:\(port)/v1", models: models)
    }

    /// 使用者在服務商選單挑選時，才帶入該服務商的網址與第一個模型。
    /// 程式化改 providerID（精靈起點、目錄比對）直接寫 providerID，不經過這個 Binding，
    /// 所以不會覆寫已拷進緩衝的已存網址與模型。用 Binding 而非 onChange：onChange 在賦值之後才執行，
    /// 靠賦值前後設旗標包住的做法擋不住。
    private var providerSelection: Binding<String> {
        Binding(
            get: { providerID },
            set: { id in
                providerID = id
                guard let p = catalog.first(where: { $0.id == id }) else { return }
                if let api = p.api { wizBaseURL = api }
                if let first = p.modelIDs.first { wizModel = first }
            })
    }

    private func choose(_ opt: AIOption) {
        chosen = opt
        switch opt.kind {
        case .builtin:
            break
        case .local:
            localModel = opt.models.contains(store.aiModel) ? store.aiModel
                        : (opt.models.first ?? "")
        case .cloud:
            // 進步驟前把現有設定拷進緩衝——之後全部走 wiz*，applyChoice 才落盤
            wizBaseURL = store.aiBaseURL
            wizModel = store.aiModel
            wizAPIKey = store.aiAPIKey
            // 從本機轉雲端時給個起點：只有儲存的網址是本機時，才連同網址與第一個模型一起換成起點服務商的值。
            // 非本機的儲存網址保持原樣，避免覆寫使用者已設定的雲端連線。
            let storedIsLocal = store.aiBaseURL.hasPrefix("http://127.0.0.1")
                || store.aiBaseURL.hasPrefix("http://localhost")
            if providerID == "custom", storedIsLocal,
               let hit = catalog.first(where: { $0.id != "custom" }) {
                providerID = hit.id
                wizBaseURL = hit.api ?? ""
                wizModel = hit.modelIDs.first ?? ""
            }
            if !catalog.isEmpty, providerID != "custom",
               !catalog.contains(where: { $0.id == providerID }) {
                providerID = "custom"
            }
        }
        wizardStep = .configure
    }

    // MARK: 精靈－設定步驟

    @ViewBuilder
    private var configureSection: some View {
        switch chosen?.kind {
        case .builtin:
            SettingsSection(footnote: "使用 macOS 內建的 Apple Intelligence，不需要金鑰、離線可用。") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("將使用 /usr/bin/fm respond")
                        .font(Typo.caption).foregroundStyle(.secondary)
                    HStack { Button("上一步") { wizardStep = .choose }; Spacer(); nextButton }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        case .local:
            SettingsSection(footnote: "選一個模型；之後隨時可以在下方手動區改。") {
                VStack(alignment: .leading, spacing: 8) {
                    if chosen?.models.isEmpty == true {
                        Text("服務沒回報模型清單，請稍後在手動區填模型名稱。")
                            .font(Typo.caption).foregroundStyle(Typo.warning)
                    } else {
                        Picker("模型", selection: $localModel) {
                            ForEach(chosen?.models ?? [], id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    HStack {
                        Button("上一步") { wizardStep = .choose }
                        Spacer(); nextButton
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        case .cloud:
            // ⚠️ 精靈步驟全部綁本地 @State——直接綁 store 的話
            // 「跳過，直接手動設定」也會把半套設定寫進全域。
            SettingsSection(footnote: "選服務商會自動帶入網址與預設模型；API key 到服務商後台複製。") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("服務商", selection: providerSelection) {
                        Text("自訂").tag("custom")
                        ForEach(catalog) { p in Text(p.name).tag(p.id) }
                    }
                    if providerID == "custom" {
                        TextField("Base URL（http://…）", text: $wizBaseURL)
                            .textFieldStyle(.roundedBorder)
                    }
                    SecureField("API key（必填）", text: $wizAPIKey)
                        .textFieldStyle(.roundedBorder)
                    if let p = catalog.first(where: { $0.id == providerID }),
                       let doc = p.doc, let url = URL(string: doc) {
                        Link("取得 API key（服務商官網）", destination: url)
                            .font(Typo.caption)
                    }
                    HStack {
                        Button("上一步") { wizardStep = .choose }
                        Spacer()
                        nextButton.disabled(providerID != "custom" && wizAPIKey.isEmpty)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        default:
            EmptyView()
        }
    }

    private var nextButton: some View {
        Button("下一步：測試") { applyChoice(); wizardStep = .test }
    }

    /// 把精靈選擇寫入 store（postChange → IM 即時生效），進入測試步驟
    private func applyChoice() {
        switch chosen?.kind {
        case .builtin:
            store.aiMode = "cli"
            store.aiCommand = "/usr/bin/fm respond {prompt}"
        case .local:
            store.aiMode = "http"
            store.aiBaseURL = chosen?.baseURL ?? store.aiBaseURL
            store.aiModel = localModel
            // aiAPIKey 刻意不動：本機服務收到 Bearer 無害，清掉反而
            // 讓使用者哪天切回雲端時失去已存的 key。
        case .cloud:
            store.aiMode = "http"
            store.aiBaseURL = wizBaseURL
            store.aiModel = wizModel
            store.aiAPIKey = wizAPIKey
        default:
            break
        }
    }

    // MARK: 精靈－測試步驟

    private var testSection: some View {
        SettingsSection(footnote: "送一句「請只回覆：OK」給 AI，確認設定可用。失敗的話可以回上一步調整。") {
            VStack(alignment: .leading, spacing: 10) {
                configSummary
                HStack {
                    Button("上一步") { wizardStep = .configure }
                    Spacer()
                    Button { runTest() } label: {
                        if testing { ProgressView().controlSize(.small) }
                        else { Text(testOutput.isEmpty ? "送出測試" : "再測一次") }
                    }
                    .disabled(testing)
                    Button("完成") {
                        store.aiSetupDone = true
                        wizardActive = false
                        wizardStep = .detect
                        chosen = nil
                        options = []
                        probing = true
                    }
                }
                if !testOutput.isEmpty {
                    Text(testOutput)
                        .font(Typo.caption)
                        .foregroundStyle(testOK == true ? Color.secondary : Typo.warning)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private var configSummary: some View {
        VStack(alignment: .leading, spacing: 2) {
            if store.aiMode == "cli" {
                Text("指令：\(store.aiCommand)").font(Typo.caption).textSelection(.enabled)
            } else {
                Text("網址：\(store.aiBaseURL)").font(Typo.caption).textSelection(.enabled)
                if !store.aiModel.isEmpty {
                    Text("模型：\(store.aiModel)").font(Typo.caption).textSelection(.enabled)
                }
                Text(store.aiAPIKey.isEmpty ? "金鑰：未填（本機服務可留空）" : "金鑰：已填")
                    .font(Typo.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func runTest() {
        testing = true
        testOutput = ""
        testOK = nil
        let done: (String, Bool) -> Void = { msg, ok in
            DispatchQueue.main.async {
                testing = false
                testOutput = msg
                testOK = ok
            }
        }
        if store.aiMode == "cli" {
            runCLITest(store.aiCommand, completion: done)
        } else {
            runHTTPTest(completion: done)
        }
    }

    private func runCLITest(_ command: String, completion: @escaping (String, Bool) -> Void) {
        // 與 IM 的 runAICLI 同形：{clip} 以空串代換（測試不動剪貼簿）、
        // 模板沒寫 {prompt} 時 prompt 追加為最後一欄——否則
        // `/usr/bin/fm respond` 這類模板沒輸入會卡 30s 逾時誤判失敗。
        let filled = command.replacingOccurrences(of: "{prompt}", with: "請只回覆：OK")
                            .replacingOccurrences(of: "{clip}", with: "")
        var parts = filled.split(separator: " ").map(String.init)
        if !command.contains("{prompt}") { parts.append("請只回覆：OK") }
        guard !parts.isEmpty else { completion("指令空白", false); return }
        let exe = parts.removeFirst()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = parts
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let output = OutputBuffer()
        do { try p.run() } catch {
            completion("無法啟動 \(exe)：\(error.localizedDescription)", false)
            return
        }
        // readability handler 與 termination handler 會在不同執行緒碰緩衝，全部經 OutputBuffer 的鎖
        pipe.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil } else { output.append(chunk) }
        }
        let watchdog = DispatchSource.makeTimerSource(queue: .global())
        watchdog.schedule(deadline: .now() + 30)
        watchdog.setEventHandler { if p.isRunning { p.terminate() } }
        watchdog.resume()
        p.terminationHandler = { proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            watchdog.cancel()
            let trimmed = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                if proc.terminationStatus == 0, !trimmed.isEmpty {
                    let preview = trimmed.prefix(160)
                    completion("✅ 回覆：\(preview)", true)
                } else {
                    completion("❌ 結束碼 \(proc.terminationStatus)：\(trimmed.prefix(200))", false)
                }
            }
        }
    }

    private func runHTTPTest(completion: @escaping (String, Bool) -> Void) {
        // 與 IM 的 runAIHTTP 同形：URLComponents 接路徑、model 空不送、不帶 max_tokens——
        // 照抄才能「測過 = 實機可用」；之前送空 model + max_tokens 會誤判本機服務失敗。
        let baseURL = store.aiBaseURL.trimmingCharacters(in: .whitespaces)
        guard let base = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))),
              var comp = URLComponents(url: base, resolvingAgainstBaseURL: false)
        else { completion("Base URL 無效：\(store.aiBaseURL)", false); return }
        comp.path = base.path + "/chat/completions"
        guard let url = comp.url else { completion("Base URL 無效：\(store.aiBaseURL)", false); return }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if !store.aiAPIKey.isEmpty {
            req.setValue("Bearer \(store.aiAPIKey)", forHTTPHeaderField: "Authorization")
        }
        var body: [String: Any] = [
            "messages": [["role": "user", "content": "請只回覆：OK"]],
        ]
        if !store.aiModel.isEmpty { body["model"] = store.aiModel }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, resp, error in
            DispatchQueue.main.async {
                if let error { completion("❌ \(error.localizedDescription)", false); return }
                guard let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion("❌ 回應不是 JSON（HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)）", false)
                    return
                }
                if let err = obj["error"] as? [String: Any],
                   let msg = err["message"] as? String {
                    completion("❌ 服務回錯：\(msg)", false)
                    return
                }
                let choices = obj["choices"] as? [[String: Any]]
                let message = choices?.first?["message"] as? [String: Any]
                let content = message?["content"] as? String
                if let content, !content.isEmpty {
                    completion("✅ 回覆：\(content.prefix(160))", true)
                } else {
                    completion("❌ 回應裡沒有內容：\(String(data: data, encoding: .utf8)?.prefix(200) ?? "")", false)
                }
            }
        }.resume()
    }

    // MARK: - 手動區（跳過精靈／進階）

    private var aiSourceSection: some View {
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

    private var httpSection: some View {
        SettingsSection(title: "預設 API 連線",
                        footnote: providerFootnote) {
            VStack(spacing: 8) {
                labeledField("Base URL（API 網址）", text: $store.aiBaseURL,
                             placeholder: "http://127.0.0.1:11434/v1")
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
                SecureField("API key（雲端必填，本機可留空；存系統鑰匙圈）", text: $store.aiAPIKey)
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

    private var providerFootnote: String {
        """
        Base URL 填服務提供的網址（本機自架通常 http://127.0.0.1:11434/v1，雲端可從下方「已存端點 → 從服務商目錄新增」再「套用為連線」；這組是 ,,AI 與「跟隨預設」一鍵指令用的預設連線）。API key 到服務商後台複製——接本機服務可留空。
        ⚠️ 風險提醒：本輸入法送出的 prompt／{clip} 剪貼簿內容會經過對方伺服器。雲端（尤其中國端點的 LLM 與服務商）有記錄與監管風險——敏感文字請用 Apple Intelligence 或本機自架，第三方端點自行評估後再綁定。
        建議：文字場景挑平價模型（gpt-5-mini、gemini-2.5-flash、claude-haiku 級），並在服務商後台設定每月上限與 key 到期日。
        """
    }

    private var modelPlaceholder: String {
        if let p = catalog.first(where: { $0.id == providerID }),
           !p.modelIDs.isEmpty {
            return "例：\(p.modelIDs.prefix(3).joined(separator: "、"))"
        }
        return "例：qwen3、gpt-5-mini（看服務支援的型號）"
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

    // MARK: - 一鍵指令（Preset）

    private var presetSection: some View {
        SettingsSection(title: "一鍵指令",
                        footnote: "在輸入法打 ,,加上觸發碼就直接執行（,,ig→IG 貼文）；打 ,,PR 會列出全部一鍵指令讓你挑。提示內容可用 {clip} 代剪貼簿、{input} 代觸發碼後面接著打的字。觸發碼為 4 至 16 個小寫英文字母，1 至 3 碼一律不用，而且必須是空碼：不能與字表編碼、快捷碼或其他指令相同，也不能用內建碼（zh/p/v/c/to/pys…）或 pr、ai、x、unpin 開頭（會被內建指令攔截）。每列下方會即時顯示這個觸發碼是否可用，不可用時不能儲存。每列可指定專屬 AI 來源（跟隨預設／內建／本機服務／雲端／已存端點）。敏感內容建議綁 Apple Intelligence 或本機端點。") {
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
                            Text("✓ 空碼，可用").font(Typo.caption).foregroundStyle(Typo.success)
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
    private var presetProblems: [UUID: String] {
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
    private func presetKeyStatus(for row: PresetRow) -> AIConfigValidation.CodeStatus {
        let others = Self.nonPresetCommandKeys(path: commandsPath)
            .union(presetRows.filter { $0.id != row.id }.map(\.key))
        return AIConfigValidation.presetKeyStatus(
            row.key,
            cinCodes: ShortcutTab.cinCodesIfAvailable(),
            shortcutCodes: ShortcutTab.shortcutCodesOnDisk(),
            otherCommandKeys: others)
    }

    /// commands.json 中 type 不是 preset 的鍵。這些鍵由別的功能使用，觸發碼不可與它們相同。
    private static func nonPresetCommandKeys(path: String) -> Set<String> {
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

    private var commandsPath: String {
        NSHomeDirectory() + "/Library/Application Support/\(store.dataDirName)/commands.json"
    }

    private func loadPresets() {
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
    private static func resolveAITarget(_ ai: [String: Any]?) -> String {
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
            if base.isEmpty { return "cloud" }
        }
        if mode == "agent",
           ai.keys.allSatisfy({ ["mode", "url"].contains($0) }) { return "agent" }
        return "custom-keep"
    }


    private func savePresets() {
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
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
            (try? data.write(to: URL(fileURLWithPath: commandsPath), options: .atomic)) != nil
        else { presetStatus = "寫入失敗"; return }
        presetDirty = false
        presetStatus = "已儲存 \(presetRows.count) 筆，IM 端會自動重讀"
        store.postChange()
    }

    // MARK: - 端點管理

    private var endpointSection: some View {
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
                                if !row.name.isEmpty { AIKeychain.delete(account: "endpoint/\(row.name)") }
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
    private var endpointProblems: [UUID: String] {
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

    private var endpointsPath: String {
        NSHomeDirectory() + "/Library/Application Support/\(store.dataDirName)/ai-endpoints.json"
    }

    private func loadEndpoints() {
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
    private func saveEndpoints() {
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
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
            (try? data.write(to: URL(fileURLWithPath: endpointsPath), options: .atomic)) != nil
        else { endpointStatus = "寫入失敗"; return }
        endpointDirty = false
        endpointStatus = "已儲存 \(endpointRows.count) 筆，IM 端會自動重讀"
        store.postChange()
    }

    // MARK: - 設定包（不含 key——key 在鑰匙圈不落檔）

    @State private var backupStatus = ""

    private var backupSection: some View {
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

    private func exportBundle() {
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
    private static func readObjectFile(_ path: String) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: path) else { return [:] }
        guard let d = FileManager.default.contents(atPath: path),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return nil }
        return obj
    }

    private func importBundle() {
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
            cinCodes: ShortcutTab.cinCodesIfAvailable(),
            shortcutCodes: ShortcutTab.shortcutCodesOnDisk())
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

/// runCLITest 的輸出緩衝。readability handler 與 termination handler 在不同執行緒寫入，以鎖保護。
/// 以 Data 累積、最後才解碼，避免多位元組 UTF-8 字元被切在兩個 chunk 之間時遺失。
private final class OutputBuffer {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
