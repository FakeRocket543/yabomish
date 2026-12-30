#if !MINIMAL
import Cocoa
import InputMethodKit

// LLM 指令模組(,,AI/,,PR/preset/runFM/runAI)——自 YabomishInputController 拆出。
// 整檔 #if !MINIMAL 編譯期剔除:nano 離線承諾,不編入可達網路或 spawn 行程的 LLM 路徑。

/// LLM 指令流程與 IMK controller 之間的最小介面。
/// 協調器只透過 host 取當前 client 與發 toast，不強持 controller。
protocol LLMCommandHost: AnyObject {
    var engineClient: (NSObjectProtocol & IMKTextInput)? { get }
    func showModeToast(_ text: String)
    func engineDidShowToast(_ text: String)
    func llmCommandPlayErrorSound()
}

final class LLMCommandCoordinator {
    // MARK: - ,,AI prompt mode

    /// 產生中的 fm 工作代次：切 app / deactivate / 新 prompt 會讓舊結果作廢。
    /// static 全 app 共享——per-instance 計數器各算各的，兩個 controller 互不作廢。
    private static var _llmGeneration = 0
    var llmGeneration: Int {
        get { Self._llmGeneration }
        set { Self._llmGeneration = newValue }
    }

    // variant-matrix llm-commands: LLM 浮窗/preset/runFM/runAI 家族整區編譯期剔除——
    // nano 離線承諾,不編入可達網路或 spawn 行程的 LLM 路徑(protocol 有預設 no-op)。
    /// `,,AI` 裸指令：開獨立浮動輸入窗（nonactivating，client 焦點不動），
    /// 可打中文/空白/任意輸入法內容；Enter 送出 → requestLLM。
    /// prefill 為 preset 樣板展開結果。開窗當下讀一次剪貼簿快照，窗內 {clip} 與送出共用它。
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?, host: LLMCommandHost) {
        let clip = Self.clipboardSnapshot()
        let filled = prefill.replacingOccurrences(of: "{clip}", with: clip.text)
        LLMPromptPanel.shared.show(prefill: filled) { [weak self, weak host] prompt in
            // 送出沿用開窗時的快照，窗內 {clip} 與 CLI 模板的 {clip} 是同一份，送出時不再讀剪貼簿。
            guard let self, let host else { return }
            self.requestLLM(prompt, clip: clip, ai: ai, host: host)
        }
    }

    /// `,,PR` 裸指令：開 preset 選擇器；選中後把樣板送進 LLM 輸入窗讓使用者修改。
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)],
                                   host: LLMCommandHost) {
        guard !items.isEmpty else {
            DebugLog.log("engineDidOpenPresetPicker: empty")
            host.engineDidShowToast("無 preset — AI 分頁（設定程式）新增 type:preset 條目")
            return
        }
        PresetPickerPanel.shared.show(items: items) { [weak self, weak host] prompt, ai in
            guard let self, let host else { return }
            self.engineDidOpenLLMPrompt(prefill: prompt, ai: ai, host: host)
        }
    }

    /// `,,AI<prompt>`（protocol 入口）：無樣板 → 剪貼簿只供 CLI 的 {clip} 佔位符。
    /// 直送沒有輸入窗，剪貼簿在這次呼叫時讀一次。
    func engineDidRequestLLM(_ prompt: String, host: LLMCommandHost) {
        requestLLM(prompt, clip: Self.clipboardSnapshot(), ai: nil, host: host)
    }

    /// 非同步呼叫 aiCommand 或 HTTP provider。完成時若當初觸發的 client
    /// 仍有效且代次未過期 → commit 到游標；否則寫入剪貼簿 + toast。
    /// 逾時 CLI 30s / HTTP 60s。
    /// clip 是開窗（或直送）當下的剪貼簿快照，CLI 模板的 {clip} 用的就是它。
    /// 送出時不再讀取剪貼簿。
    /// ⚠️ HTTP 一律不自動附加剪貼簿——{clip} 佔位符是唯一的剪貼簿入口，
    /// 避免裸 ,,AI 把剪貼簿全文送上第三方 API。
    private func requestLLM(_ prompt: String, clip: (text: String, truncated: Bool),
                            ai: CommaCommandRunner.PresetAI?, host: LLMCommandHost) {
        llmGeneration += 1
        let gen = llmGeneration
        let client = host.engineClient   // weak 參考先取強引用快照
        DebugLog.log("requestLLM: gen=\(gen) prompt=\(prompt.prefix(40))")
        // 生成中提示依有效來源分流（與 runFM 相同），不看全域模式。
        let mode = CommaCommandRunner.effectiveAI(ai)?.mode ?? YabomishPrefs.aiMode
        var label = (mode == "http" || mode == "agent") ? "AI 生成中…" : "fm 生成中…"
        if clip.truncated {
            label += "（剪貼簿超過 \(ClipboardProcessor.promptClipLimit) 字，已截斷）"
        }
        host.showModeToast(label)

        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak host] in
            let result = Self.runFM(prompt: prompt, clip: clip.text, ai: ai) { msg in
                DispatchQueue.main.async { host?.showModeToast(msg) }
            }
            DispatchQueue.main.async {
                guard let self, let host else {
                    // controller 已釋放（例如切換輸入法）：結果仍放進剪貼簿，不靜默丟棄
                    if case .success(let text) = result { Self.putOnClipboard(text) }
                    return
                }
                let stale = self.llmGeneration != gen
                if stale {
                    DebugLog.log("engineDidRequestLLM: stale gen (app 已切換)")
                }
                switch result {
                case .success(let text):
                    // 觸發時的 client 仍是當前 session 的 client 才直接送到游標；
                    // 換欄位/換 app（含 stale）後寫入舊 client 會插錯地方 → 改放剪貼簿。
                    // 注意：stale 不是丟棄——結果是使用者要的，靜默吞掉最糟。
                    if !stale, let client, host.engineClient === client {
                        let range = client.markedRange()
                        client.insertText(text, replacementRange: range)
                    } else {
                        Self.putOnClipboard(text)
                        host.showModeToast("焦點已切換：LLM 結果已放入剪貼簿")
                    }
                case .failure(let msg):
                    // stale 時失敗訊息仍要給——使用者至少知道為什麼沒結果。
                    host.showModeToast("LLM 失敗：\(msg)")
                    host.llmCommandPlayErrorSound()
                }
            }
        }
    }

    /// 讀剪貼簿並截到 promptClipLimit 字元。開窗或直送時呼叫一次，之後不再讀取。
    private static func clipboardSnapshot() -> (text: String, truncated: Bool) {
        ClipboardProcessor.capForPrompt(ClipboardProcessor.plainText() ?? "",
                                        limit: ClipboardProcessor.promptClipLimit)
    }

    /// 把結果放進剪貼簿：焦點已離開或 controller 已釋放時的出口。
    private static func putOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private enum FMResult { case success(String), failure(String) }

    /// 依有效 aiMode 分流：agent → runAIAgent；http → runAIHTTP；其餘（cli）→ runAICLI。
    /// cli = spawn aiCommand（可帶 {clip} 剪貼簿 argv）；
    /// http = POST aiBaseURL（只送 prompt——剪貼簿經 {clip} 佔位符已內嵌）。
    /// notify 只用於非致命提示（例如進階參數 JSON 無效），在背景執行緒呼叫，由呼叫端轉到主執行緒。
    private static func runFM(prompt: String, clip: String,
                              ai: CommaCommandRunner.PresetAI?,
                              notify: (String) -> Void) -> FMResult {
        let effective = CommaCommandRunner.effectiveAI(ai)
        let mode = effective?.mode ?? YabomishPrefs.aiMode
        if mode == "agent" { return runAIAgent(prompt: prompt, ai: effective) }
        if mode == "http" { return runAIHTTP(prompt: prompt, ai: effective, notify: notify) }
        return runAICLI(prompt: prompt, clip: clip, ai: effective)
    }

    /// preset ai.mode "agent"：送到本機 agent（loopback 限定），回覆當成 LLM 結果。
    /// url 由 preset 覆寫；clip 不送（agent 端點不吃模板，剪貼簿已在 prompt 層代換）。
    private static func runAIAgent(prompt: String,
                                   ai: CommaCommandRunner.PresetAI?) -> FMResult {
        switch CommaCommandRunner.agentReply(payload: prompt, url: ai?.url) {
        case "AGENT_BAD_ENDPOINT":
            return .failure("agent 端點僅允許本機位址（127.0.0.1 / localhost / ::1）")
        case .some(let reply):
            return .success(reply)
        case .none:
            return .failure("agent 無回應（確認本機服務在跑：127.0.0.1:8765/ask）")
        }
    }

    /// POST OpenAI Chat Completions：{base_url}/chat/completions，
    /// body {model, messages:[{role:user, content: prompt}]}，回 choices[0].message.content。
    /// api_key 有值才帶 Bearer。目前只實作 chat_completions——
    /// codex_responses/anthropic_messages 第二期。
    /// ⚠️ 剪貼簿絕不進 HTTP body：{clip} 只由 prompt 層的佔位符代換，
    /// 使用者在浮動窗親眼看過才送。
    private static func runAIHTTP(prompt: String, ai: CommaCommandRunner.PresetAI?,
                                  notify: (String) -> Void) -> FMResult {
        // api_mode 目前只實作 chat_completions；其他 mode 寫死送錯 shape 會
        // 靜默 4xx——先回「尚未支援」比 debug HTTP dump 友善。
        guard YabomishPrefs.aiAPIMode == "chat_completions" else {
            return .failure("api_mode=\(YabomishPrefs.aiAPIMode) 尚未支援——目前只有 chat_completions")
        }
        let baseURL = ai?.baseURL ?? YabomishPrefs.aiBaseURL
        guard let base = URL(string: baseURL
                                   .trimmingCharacters(in: .whitespaces)
                                   .trimmingCharacters(in: CharacterSet(charactersIn: "/"))),
              var comp = URLComponents(url: base, resolvingAgainstBaseURL: false)
        else { return .failure("aiBaseURL 不是合法 URL") }
        comp.path = base.path + "/chat/completions"
        guard let url = comp.url else { return .failure("aiBaseURL 組合失敗") }

        let content = prompt
        var body: [String: Any] = [
            "messages": [["role": "user", "content": content]],
        ]
        let model = ai?.model ?? YabomishPrefs.aiModel
        if !model.isEmpty { body["model"] = model }
        // 進階參數（逐鍵合併）：全域 aiExtra 最底層 < 端點 extra < preset extra（同鍵覆寫）。
        // 端點與 preset 的合併已在 effectiveAI 完成。保留鍵 model/messages 不許覆寫，
        // extra 只補 effort/reasoning/thinking 之類。全域 aiExtra 格式錯誤時仍送出請求，只提示並略過。
        var extras: [String: CommaCommandRunner.JSONValue] = [:]
        if !YabomishPrefs.aiExtra.isEmpty {
            if let d = YabomishPrefs.aiExtra.data(using: .utf8),
               let g = try? JSONDecoder().decode([String: CommaCommandRunner.JSONValue].self, from: d) {
                extras = g
            } else {
                notify("進階參數（JSON）格式錯誤，已略過")
            }
        }
        if let p = ai?.extra { for (k, v) in p { extras[k] = v } }
        for (k, v) in extras where k != "model" && k != "messages" {
            body[k] = v.foundation
        }
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure("request body 編碼失敗")
        }

        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        // API key 解析順序：preset 明寫 → 合併後 keyAccount 指定的
        // Keychain 項目 → "default" account → 舊版 plist 殘值（aiAPIKey）。
        // 機密正規來源是 Keychain（AIKeychain），plist 僅殘值相容。
        // ⚠️ 全域 key（default/plist）只在目標網址等於全域 API 連線時才用——
        // endpoint/自訂 baseURL 綁到別的伺服器時，帶全域 key 等於把金鑰
        // 洩給第三方端點（正是「已存端點」要避免的事故）。
        let norm: (String) -> String = {
            $0.trimmingCharacters(in: .whitespaces)
              .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
              .lowercased()
        }
        let sameTarget = norm(baseURL) == norm(YabomishPrefs.aiBaseURL)
        let presetKey = ai?.apiKey.flatMap { $0.isEmpty ? nil : $0 }
        let accountKey = ai?.keyAccount.flatMap { AIKeychain.read(account: $0) }
        let apiKey = presetKey ?? accountKey
            ?? (sameTarget ? AIKeychain.read(account: "default") : nil)
            ?? (sameTarget ? YabomishPrefs.aiAPIKey : nil)
        if let apiKey, !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = bodyData

        let sem = DispatchSemaphore(value: 0)
        // 回呼在 URLSession 的執行緒寫入結果。逾時後回呼仍可能晚到，所以結果放在鎖內的 box。
        let outcome = LockedBox<FMResult>(.failure("無回應"))
        URLSession.shared.dataTask(with: req) { data, resp, error in
            defer { sem.signal() }
            if let error { outcome.value = .failure("HTTP 失敗：\(error.localizedDescription)"); return }
            guard let http = resp as? HTTPURLResponse else { outcome.value = .failure("非 HTTP 回應"); return }
            guard http.statusCode == 200, let data else {
                let msg = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                outcome.value = .failure("HTTP \(http.statusCode)：\(msg.prefix(120))")
                return
            }
            // OpenAI chat completions: choices[0].message.content
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let msg = choices.first?["message"] as? [String: Any],
                  let text = msg["content"] as? String, !text.isEmpty
            else { outcome.value = .failure("回應格式非 chat.completions"); return }
            outcome.value = .success(text)
        }.resume()
        // 逾時後不再讀 box：晚到的回呼只會寫進沒有人讀的值
        guard sem.wait(timeout: .now() + 60) == .success else { return .failure("逾時（60s）") }
        return outcome.value
    }

    /// 同步執行 `aiCommand` 樣板（預設 `/usr/bin/fm respond {prompt}`），
    /// 回傳 stdout 或錯誤描述。在背景佇列呼叫。
    /// 樣板以空白切 argv：第一欄是可執行檔，{prompt} 佔位符整欄替換；
    /// {clip} 佔位符同理（呼叫端已在 main thread 取好的剪貼簿快照——
    /// NSPasteboard 在背景執行緒讀不保證安全）。沒寫 {prompt} 時 prompt 追加為最後一欄。
    /// args 內不支援引號跳脫（MVP）。
    /// ⚠️ 注意：{prompt}/{clip} 內容會進 argv — ps auxww 看得到，不適合放機密。
    private static func runAICLI(prompt: String, clip: String,
                                  ai: CommaCommandRunner.PresetAI?) -> FMResult {
        // command 樣板：preset.command 優先，否則全域 aiCommand。
        // 端點合併已在 runFM 的 effectiveAI 完成；AIEndpoint 無 command 欄
        // ——cli 端點不支援，不會從 ai-endpoints.json 補樣板。
        let tmpl = ai?.command ?? YabomishPrefs.aiCommand
        let argv = CommaCommandRunner.buildCLIArgv(template: tmpl, prompt: prompt, clip: clip)
        guard let exec = argv.first, !exec.isEmpty else {
            return .failure("aiCommand 為空")
        }
        let execURL: URL
        if exec.contains("/") {
            execURL = URL(fileURLWithPath: exec)
        } else {
            // 無路徑 → 走 PATH：/usr/bin/env 做 lookup，與使用者在 shell 打的行為一致
            execURL = URL(fileURLWithPath: "/usr/bin/env")
        }
        if exec.contains("/"), !FileManager.default.isExecutableFile(atPath: exec) {
            return .failure("\(exec) 不存在或不可執行")
        }
        let p = Process()
        p.executableURL = execURL
        p.arguments = exec.contains("/") ? Array(argv.dropFirst()) : argv
        let out = Pipe(); let err = Pipe()
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch {
            return .failure("fm 啟動失敗：\(error.localizedDescription)")
        }
        // Watchdog：30 秒仍在執行 → SIGTERM；再過 2 秒仍未結束 → SIGKILL。
        // 只有 watchdog 設定的旗標才算逾時：子程序自行結束或被其他訊號終止，不會誤報，
        // 已結束的程序也不會再收到 SIGTERM。
        let timedOut = LockedBox(false)
        let watchdog = DispatchWorkItem {
            guard p.isRunning else { return }
            timedOut.value = true
            p.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: watchdog)
        // 兩條 pipe 各開一條 drain 執行緒：先 waitUntilExit 再讀會在
        // 輸出 >64KB（pipe buffer）時 deadlock——child 卡在 write 永不 exit。
        var outData = Data(); var errData = Data()
        let drain = DispatchGroup()
        drain.enter()
        DispatchQueue.global().async {
            outData = out.fileHandleForReading.readDataToEndOfFile(); drain.leave()
        }
        drain.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile(); drain.leave()
        }
        p.waitUntilExit()
        watchdog.cancel()
        drain.wait()
        let stdout = String(data: outData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stderr = String(data: errData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if timedOut.value { return .failure("逾時（30s）") }
        guard p.terminationStatus == 0 else {
            // fm 常見錯誤：license 未同意、模型未就緒、裝置不支援 → 把 stderr 給使用者
            let detail = stderr.isEmpty ? "exit \(p.terminationStatus)" : stderr
            return .failure(detail.count > 60 ? String(detail.prefix(60)) + "…" : detail)
        }
        guard !stdout.isEmpty else { return .failure("fm 無輸出") }
        return .success(stdout)
    }
}
#endif  // !MINIMAL (llm-commands)
