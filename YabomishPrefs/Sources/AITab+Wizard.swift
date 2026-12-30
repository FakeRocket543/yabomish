import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

// AI 精靈模組——自 AITab.swift 拆出（issue #1 P3）。
// 狀態（wizardActive 等 @State、AIOption、Provider/ProviderDTO）仍在主結構本體：
// Swift extension 不得含 stored property。此檔只放精靈操作的方法；
// providerSelection 綁模型目錄緩衝（wizBaseURL/wizModel/WizAPIKey）。

extension AITab {
    // MARK: - 精靈

    var wizardIntro: some View {
        SettingsSection(footnote: "打 ,,AI 可以向 AI 提問；下面的「一鍵指令」能把剪貼簿內容一鍵翻譯、改寫。先花 30 秒選好要用的 AI。", footnoteInline: true) {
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

    var wizardTitle: String {
        switch wizardStep {
        case .detect: return "偵測可用的 AI…"
        case .choose: return "選一個要用的 AI"
        case .configure: return "設定\(chosen.map { "「\($0.title)」" } ?? "")"
        case .test: return "測試連線"
        }
    }

    func stepDot(_ label: String, reached: Bool, current: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(current ? Typo.accent : (reached ? Color.secondary : Color.secondary.opacity(0.4)))
                .font(Typo.caption)
            Text(label).font(Typo.caption)
                .foregroundStyle(current ? Color.primary : .secondary)
        }
    }

    @ViewBuilder
    var wizardStepSection: some View {
        switch wizardStep {
        case .detect:
            SettingsSection {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在偵測 Apple Intelligence 與本機服務（Ollama、LM Studio、oMLX）…")
                        .font(Typo.body).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 14)
            }
        case .choose:
            SettingsSection(footnote: "只列偵測到的；沒有的話選「雲端服務商」（需要該服務的 API key）。", footnoteInline: true) {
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

    func optionRow(_ opt: AIOption) -> some View {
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

    func icon(_ kind: AIOption.Kind) -> String {
        switch kind {
        case .builtin: return "apple.logo"
        case .local: return "desktopcomputer"
        case .cloud: return "cloud"
        }
    }

    func detect() {
        probing = true
        options = []
        Task { @MainActor in
            // 本機服務兩埠並行（async let 走 child task，不佔 main）；
            // 狀態寫回必須在 MainActor——否則 @State 更新會被丟掉、spinner 卡死。
            let fmOK = FileManager.default.isExecutableFile(atPath: "/usr/bin/fm")
            async let ollama = Self.probe(port: 11434, title: "Ollama（本機）")
            async let lmstudio = Self.probe(port: 1234, title: "LM Studio（本機）")
            async let omlx = Self.probe(port: 8000, title: "oMLX（本機）")
            var found: [AIOption] = []
            if fmOK {
                found.append(AIOption(id: "builtin", kind: .builtin,
                                      title: "Apple Intelligence（內建）",
                                      subtitle: "免金鑰、離線可用，macOS 內建"))
            }
            found.append(contentsOf: await [ollama, lmstudio, omlx].compactMap { $0 })
            found.append(AIOption(id: "cloud", kind: .cloud, title: "雲端服務商",
                                  subtitle: "OpenAI、Anthropic、Gemini 等（需 API key）"))
            options = found
            // 需要驗證或模型的 oMLX 不放進一鍵指令的 local:N；
            // preset 只能帶 baseURL，無法安全帶入金鑰／模型；改用「已存端點」參照。
            detectedLocals = found.filter {
                $0.kind == .local && !$0.requiresAuth && !$0.baseURL.contains(":8000")
            }.compactMap { o in
                o.baseURL.contains(":11434") ? (11434, o.title)
                    : o.baseURL.contains(":1234") ? (1234, o.title) : nil
            }
            probing = false
            wizardStep = .choose   // 偵測完成 → 進選擇步驟（沒這行 spinner 永卡）
        }
    }

    /// 本機/雲端目標切換比較用：trim、去尾斜線、小寫，localhost 與 127.0.0.1 視為同址。
    static func normalizedBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasPrefix("http://localhost") {
            s = "http://127.0.0.1" + s.dropFirst("http://localhost".count)
        } else if s.hasPrefix("https://localhost") {
            s = "https://127.0.0.1" + s.dropFirst("https://localhost".count)
        }
        return s
    }

    static func isLocalBaseURL(_ raw: String) -> Bool {
        let s = normalizedBaseURL(raw)
        return s.hasPrefix("http://127.0.0.1") || s.hasPrefix("http://localhost")
            || s.hasPrefix("https://127.0.0.1") || s.hasPrefix("https://localhost")
            || s.hasPrefix("http://[::1]") || s.hasPrefix("https://[::1]")
    }

    /// ollama 沒 pull 過模型時 /v1/models 回 data=[]——回 nil 之前先看 models：
    /// 有端點沒模型也列出（subtitle 退化），讓使用者知道服務在。
    /// oMLX 之類需要 API key 的服務無 key 探測會回 401；仍列出端點並提示，
    /// 由使用者在下一步填 key。
    static func probe(port: Int, title: String) async -> AIOption? {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/models")!)
        req.timeoutInterval = 0.7
        guard let (data, response) = try? await URLSession.shared.data(for: req) else { return nil }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            // 8000 是常見開發埠，401/403 不足以證明是 oMLX；用中性標題，
            // 並提醒使用者先確認服務身分再填金鑰。
            let displayTitle = port == 8000 ? "本機服務 :8000（可能是 oMLX）" : title
            return AIOption(id: "port\(port)", kind: .local, title: displayTitle,
                            subtitle: "需要 API key；請確認服務身分",
                            baseURL: "http://127.0.0.1:\(port)/v1", models: [],
                            requiresAuth: true)
        }
        guard status == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let rows = (obj["data"] as? [[String: Any]]) ?? []
        let models = rows.compactMap { $0["id"] as? String }.sorted()
        let isOmlx = rows.contains { (($0["owned_by"] as? String) ?? "").lowercased() == "omlx" }
        let displayTitle = port == 8000 ? (isOmlx ? title : "本機服務 :8000") : title
        let sub = models.isEmpty ? "偵測到端點（尚未安裝模型）"
                                 : "本機服務，偵測到 \(models.count) 個模型"
        return AIOption(id: "port\(port)", kind: .local, title: displayTitle, subtitle: sub,
                        baseURL: "http://127.0.0.1:\(port)/v1", models: models)
    }

    /// 使用者在服務商選單挑選時，才帶入該服務商的網址與第一個模型。
    /// 程式化改 providerID（精靈起點、目錄比對）直接寫 providerID，不經過這個 Binding，
    /// 所以不會覆寫已拷進緩衝的已存網址與模型。用 Binding 而非 onChange：onChange 在賦值之後才執行，
    /// 靠賦值前後設旗標包住的做法擋不住。
    var providerSelection: Binding<String> {
        Binding(
            get: { providerID },
            set: { id in
                if id != providerID { wizAPIKey = "" }
                providerID = id
                guard let p = catalog.first(where: { $0.id == id }) else { return }
                if let api = p.api { wizBaseURL = api }
                if let first = p.modelIDs.first { wizModel = first }
            })
    }

    func choose(_ opt: AIOption) {
        chosen = opt
        switch opt.kind {
        case .builtin:
            break
        case .local:
            // 同一個本機端點重跑精靈時保留既有模型與 key；切換目標時清空，
            // 避免把舊雲端 key 帶到 localhost，或把舊模型殘值帶到新服務。
            let sameTarget = Self.normalizedBaseURL(opt.baseURL) == Self.normalizedBaseURL(store.aiBaseURL)
            if sameTarget, !store.aiModel.isEmpty,
               opt.models.isEmpty || opt.models.contains(store.aiModel) {
                localModel = store.aiModel
            } else if opt.models.contains(store.aiModel) {
                localModel = store.aiModel
            } else {
                localModel = opt.models.first ?? ""
            }
            wizAPIKey = sameTarget ? store.aiAPIKey : ""
        case .cloud:
            // 進步驟前把現有設定拷進緩衝——之後全部走 wiz*，applyChoice 才落盤
            let storedIsLocal = Self.isLocalBaseURL(store.aiBaseURL)
            if storedIsLocal {
                // 從本機轉雲端：清掉本機 URL/model/key，避免把雲端 key 或
                // 表單殘值帶回 localhost；有目錄就用第一個雲端服務商，否則空白自訂。
                wizBaseURL = ""
                wizModel = ""
                wizAPIKey = ""
                if let hit = catalog.first(where: { $0.id != "custom" }) {
                    providerID = hit.id
                    wizBaseURL = hit.api ?? ""
                    wizModel = hit.modelIDs.first ?? ""
                } else {
                    providerID = "custom"
                }
            } else {
                wizBaseURL = store.aiBaseURL
                wizModel = store.aiModel
                wizAPIKey = store.aiAPIKey
                if !catalog.isEmpty, providerID != "custom",
                   !catalog.contains(where: { $0.id == providerID }) {
                    providerID = "custom"
                }
            }
        }
        wizardStep = .configure
    }

    // MARK: 精靈－設定步驟

    @ViewBuilder
    var configureSection: some View {
        switch chosen?.kind {
        case .builtin:
            SettingsSection(footnote: "使用 macOS 內建的 Apple Intelligence，不需要金鑰、離線可用。", footnoteInline: true) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("將使用 /usr/bin/fm respond")
                        .font(Typo.caption).foregroundStyle(.secondary)
                    HStack { Button("上一步") { wizardStep = .choose }; Spacer(); nextButton }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        case .local:
            SettingsSection(footnote: "選一個模型；之後隨時可以在下方手動區改。oMLX 等服務可能需要 API key。", footnoteInline: true) {
                VStack(alignment: .leading, spacing: 8) {
                    if chosen?.models.isEmpty == true {
                        Text("服務沒回報模型清單（可能需要 API key）；請輸入模型名稱。")
                            .font(Typo.caption).foregroundStyle(Typo.warning)
                        TextField("模型名稱（必填，例如 qwen2.5-0.5b）", text: $localModel)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Picker("模型", selection: $localModel) {
                            ForEach(chosen?.models ?? [], id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    SecureField("API key（本機服務需要時填；存系統鑰匙圈）", text: $wizAPIKey)
                        .textFieldStyle(.roundedBorder)
                    if chosen?.requiresAuth == true {
                        Text("此服務要求 API key；請確認服務身分後填入，避免把金鑰送給非預期的服務。")
                            .font(Typo.caption).foregroundStyle(Typo.warning)
                    }
                    HStack {
                        Button("上一步") { wizardStep = .choose }
                        Spacer()
                        nextButton.disabled(localModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        case .cloud:
            // ⚠️ 精靈步驟全部綁本地 @State——直接綁 store 的話
            // 「跳過，直接手動設定」也會把半套設定寫進全域。
            SettingsSection(footnote: "選服務商會自動帶入網址與預設模型；API key 到服務商後台複製。", footnoteInline: true) {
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

    var nextButton: some View {
        Button("下一步：測試") { applyChoice(); wizardStep = .test }
    }

    /// 把精靈選擇寫入 store（postChange → IM 即時生效），進入測試步驟
    func applyChoice() {
        switch chosen?.kind {
        case .builtin:
            store.aiMode = "cli"
            store.aiCommand = "/usr/bin/fm respond {prompt}"
        case .local:
            store.aiMode = "http"
            store.aiBaseURL = chosen?.baseURL ?? store.aiBaseURL
            store.aiModel = localModel.trimmingCharacters(in: .whitespacesAndNewlines)
            // 本機目標可能不帶 key；一律以這次緩衝值取代舊 key，避免把
            // 其他端點（例如雲端）的金鑰送給 localhost 服務。
            store.aiAPIKey = wizAPIKey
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

    var testSection: some View {
        SettingsSection(footnote: "送一句「請只回覆：OK」給 AI，確認設定可用。失敗的話可以回上一步調整。", footnoteInline: true) {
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

    var configSummary: some View {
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

    func runTest() {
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

    func runCLITest(_ command: String, completion: @escaping (String, Bool) -> Void) {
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

    func runHTTPTest(completion: @escaping (String, Bool) -> Void) {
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

}
#endif
