import Foundation

/// 外部指令 commands.json — v2 schema（三平台共用契約）
///
/// ```json
/// {
///   "auau": { "type": "text",  "text": "sudo apt update && sudo apt upgrade" },
///   "ss":   { "type": "shell", "run": "~/.../yabomish_capture.sh screen" },
///   "saf":  { "type": "open",  "app": "Safari" },
///   "tg":   { "type": "open",  "bundle": "com.tdesktop.Telegram" },
///   "ask":  { "type": "hermes", "send": "幫我總結這篇" },
///   "ig":   { "type": "preset", "name": "IG 貼文",
///             "prompt": "把以下改寫成繁中 IG 貼文：\n{clip}\n要求：{input}" }
/// }
/// ```
///
/// - `text`   → 展開成文字直接送出（macOS/iOS/Android 三平台）
/// - `shell`  → 執行 shell 指令（僅 macOS）
/// - `open`   → 開啟 app（僅 macOS）；`bundle`（open -b）優先於 `app`（open -a），
///              bundle ID 不受系統語系影響；非零退出時 toast stderr 首行
/// - `hermes` → POST 明確觸發的字串到本機 Hermes agent，回覆插入游標處（僅 macOS）
/// - `preset` → 預設 prompt：`,,IG` 或 `,,IG〈補打〉` 直接命中（最長 key 前綴比對，
///              內建指令優先——preset 命名 ai/pr/p/v/c/to… 會被內建吃掉）；
///              `,,PR` 開選擇器、`,,PR〈碼〉` 亦可前綴比對啟用（僅 macOS）。
///              樣板 {clip}=當下剪貼簿、{input}=碼後殘餘字；進浮動窗可再編輯
enum CommaCommandRunner {

    struct PresetAI: Decodable, Equatable {
        /// 覆寫 AI 來源：缺的欄位回落全域 YabomishPrefs 對應值。
        /// mode "cli" 用 command；"http" 用 baseURL/model/apiKey；"agent" 用 url。
        let mode: String?
        let command: String?
        let baseURL: String?
        let model: String?
        let apiKey: String?
        /// 命名端點（ai-endpoints.json key）：preset 缺的欄位由該端點補
        /// （runFM 端 effectiveAI 合併）。
        let endpoint: String?
        /// 此 preset 專屬的 Keychain account（AIKeychain）——API key 不落檔。
        let keyAccount: String?
        /// mode "agent"：本機 agent 端點（loopback 限定，經 hermesEndpoint 閘門），
        /// 預設 http://127.0.0.1:8765/ask。
        let url: String?
        /// HTTP body 進階參數（各家 effort/reasoning/thinking 等）——原樣灌進
        /// chat.completions body，"model"/"messages" 保留鍵會被忽略。
        /// preset.extra > endpoint.extra > 全域 aiExtra。
        let extra: [String: JSONValue]?

        enum CodingKeys: String, CodingKey {
            case mode, command, baseURL, model, apiKey, endpoint, keyAccount, url, extra
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            mode = try c.decodeIfPresent(String.self, forKey: .mode)
            command = try c.decodeIfPresent(String.self, forKey: .command)
            baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL)
            model = try c.decodeIfPresent(String.self, forKey: .model)
            apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey)
            endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint)
            keyAccount = try c.decodeIfPresent(String.self, forKey: .keyAccount)
            url = try c.decodeIfPresent(String.self, forKey: .url)
            extra = try c.decodeIfPresent([String: JSONValue].self, forKey: .extra)
        }
        /// memberwise init（effectiveAI 合併用；Decodable init 已存在才需顯式補）
        init(mode: String?, command: String?, baseURL: String?, model: String?,
             apiKey: String?, endpoint: String?, keyAccount: String?, url: String?,
             extra: [String: JSONValue]?) {
            self.mode = mode; self.command = command; self.baseURL = baseURL
            self.model = model; self.apiKey = apiKey; self.endpoint = endpoint
            self.keyAccount = keyAccount; self.url = url; self.extra = extra
        }
    }

    /// 通用 JSON 值（extra 參數用）：bool/int/double/string/array/object/null。
    /// Foundation JSONDecoder 下 Bool 先解、再 Double——true 不會變 1.0。
    enum JSONValue: Decodable, Equatable {
        case bool(Bool), double(Double), string(String)
        case array([JSONValue]), object([String: JSONValue]), null
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let v = try? c.decode(Bool.self) { self = .bool(v); return }
            if let v = try? c.decode(Double.self) { self = .double(v); return }
            if let v = try? c.decode(String.self) { self = .string(v); return }
            if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
            if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
            if c.decodeNil() { self = .null; return }
            throw DecodingError.typeMismatch(JSONValue.self, .init(
                codingPath: decoder.codingPath, debugDescription: "unsupported JSON"))
        }
        /// 轉回 Foundation 值供 JSONSerialization 組 body。
        var foundation: Any {
            switch self {
            case .bool(let v): return v
            case .double(let v): return v
            case .string(let v): return v
            case .array(let v): return v.map { $0.foundation }
            case .object(let v): return v.mapValues { $0.foundation }
            case .null: return NSNull()
            }
        }
    }

    /// ai-endpoints.json 單一命名端點：
    /// `{ "<name>": {"baseURL":…, "model":…, "keyAccount":…} }`。
    /// 無 mode/command——cli 端點不支援；keyAccount 指向 Keychain，
    /// API key 本身永不出現在這個檔案裡。
    struct AIEndpoint: Decodable, Equatable {
        let baseURL: String?
        let model: String?
        let keyAccount: String?
        /// 此端點的進階 body 參數（preset.extra 覆寫）。
        let extra: [String: JSONValue]?
    }

    struct Command: Decodable {
        let type: String
        let app: String?
        let bundle: String?
        let run: String?
        let text: String?
        let send: String?
        let url: String?
        /// preset 型別專用：選單顯示名（預設用 dict key）與 prompt 樣板。
        /// 樣板支援 {clip}（送當時的剪貼簿全文）與 {input}（使用者補打的內容）。
        let name: String?
        let prompt: String?
        /// preset 型別專用：此指令專屬的 AI 來源（缺欄位回落全域設定）。
        let ai: PresetAI?
    }
    private(set) static var commands: [String: Command] = [:]
    /// 命名 AI 端點（PresetAI.endpoint 指向這裡的 key）。
    private(set) static var endpoints: [String: AIEndpoint] = [:]

    static var configPath: String {
        AppConstants.sharedDir + "/commands.json"
    }
    static var endpointsPath: String {
        AppConstants.sharedDir + "/ai-endpoints.json"
    }
    static func reload() { reload(path: configPath) }

    /// Load commands from an explicit path (tests / sync import).
    /// endpoints 一併重讀：取與 path 同目錄的 ai-endpoints.json；
    /// 檔案不存在或 decode 失敗 → endpoints 清空。
    static func reload(path: String) {
        if let data = FileManager.default.contents(atPath: path),
           let dict = try? JSONDecoder().decode([String: Command].self, from: data) {
            commands = dict
        } else {
            commands = [:]
        }
        let epPath = (path as NSString).deletingLastPathComponent + "/ai-endpoints.json"
        if let data = FileManager.default.contents(atPath: epPath),
           let dict = try? JSONDecoder().decode([String: AIEndpoint].self, from: data) {
            endpoints = dict
        } else {
            endpoints = [:]
        }
    }

    /// 純文字展開（跨平台）：``,,auau`` → 展開文字。無需處理程序、沙盒內零風險。
    /// 回傳 nil 表示此指令不是 text 型別（或不存在），交由後續 pipeline 處理。
    static func expandText(_ cmd: String) -> String? {
        guard let command = commands[cmd], command.type == "text" else { return nil }
        return command.text
    }

    /// type=="preset" 的指令集（供 ,,PR 使用）。dict key 即為快捷碼。
    /// 空字串 name 視同未填——回落 key（GUI 允許名稱欄留空）。
    static var presets: [(key: String, name: String, prompt: String, ai: PresetAI?)] {
        commands.compactMap { k, c in
            guard c.type == "preset", let p = c.prompt else { return nil }
            let n = (c.name?.isEmpty == false) ? c.name! : k
            return (key: k, name: n, prompt: p, ai: c.ai)
        }.sorted { $0.key < $1.key }
    }

    /// ,,PR<key> 直接解析：key 前綴比對（最長優先，例如 "tw" 吃 "tw發文"）。
    /// 回傳該 preset 與殘餘文字（供 {input} 取代）；沒中回 nil。
    static func resolvePreset(_ sub: String) -> (command: Command, key: String, rest: String)? {
        let lower = sub.lowercased()
        var best: (Command, String)? = nil
        for (k, c) in commands where c.type == "preset" && lower.hasPrefix(k) {
            if best == nil || k.count > best!.1.count { best = (c, k) }
        }
        guard let (c, k) = best, c.prompt != nil else { return nil }
        return (command: c, key: k, rest: String(sub.dropFirst(k.count)))
    }

    /// Try to execute a platform command (shell/open/hermes, macOS-only).
    /// Returns true only when something was actually dispatched — 殘缺項目
    /// （open 無 app、shell 無 run、hermes 無 send、未知型別）回傳 false，
    /// 讓呼叫端的「未知命令」fallback 接手。
    static func tryExecute(_ cmd: String,
                           toast: @escaping (String) -> Void,
                           deliver: @escaping (String) -> Void = { _ in }) -> Bool {
        #if os(macOS)
        guard let command = commands[cmd] else { return false }
        switch command.type {
        case "open":
            // Process+argv，不經 shell：commands.json 為同步來源，app 名含引號
            // 曾可逃出單引號執行任意指令（cf. InputEngine `,,P` 的寫法）。
            // bundle（open -b）比 app 名稱（open -a）穩：不受系統語系影響。
            if let bundle = command.bundle {
                _runProcessAsync(executable: "/usr/bin/open", args: ["-b", bundle],
                                 toast: toast, reportExit: true)
            } else if let app = command.app {
                _runProcessAsync(executable: "/usr/bin/open", args: ["-a", app],
                                 toast: toast, reportExit: true)
            } else {
                return false
            }
        case "shell":
            guard let script = command.run else { return false }
            _runShellAsync(script, toast: toast)
        case "hermes":
            guard let payload = command.send else { return false }
            _askHermes(payload: payload, url: command.url, toast: toast, deliver: deliver)
        default:
            return false // "text" 由 expandText 處理；未知型別交回未知命令 fallback
        }
        return true
        #else
        return false
        #endif
    }

    #if os(macOS)
    /// Localhost-only Hermes bridge. Sends ONLY the explicitly configured
    /// `send` string — never keystrokes or context — to a local agent listener;
    /// the reply is delivered to the cursor. This is the same trust shape as
    /// ,,v clipboard processing: user-triggered, single payload, no background
    /// telemetry of any kind.
    private static func _askHermes(payload: String, url: String?,
                                   toast: @escaping (String) -> Void,
                                   deliver: @escaping (String) -> Void) {
        guard let endpoint = Self.hermesEndpoint(url) else {
            toast("Hermes 僅允許本機位址（127.0.0.1 / localhost / ::1）"); return
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["text": payload])
        toast("Hermes …")
        URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error {
                    toast("Hermes 失敗: \(error.localizedDescription)")
                    return
                }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let data, let body = String(data: data, encoding: .utf8),
                      !body.isEmpty else {
                    toast("Hermes 無回應"); return
                }
                deliver(Self._hermesReplyText(body))
            }
        }.resume()
    }

    /// preset `"ai": {"mode":"agent"}` 走同一條 loopback 橋：POST {"text": payload}
    /// 到 url（預設 127.0.0.1:8765/ask），等回覆文字。與 requestLLM 的同步
    /// 呼叫點銜接（背景佇列 + semaphore），逾時 60s。
    /// 回傳 "AGENT_BAD_ENDPOINT" 哨兵=端點不合法；nil=網路失敗/無回應。
    static func agentReply(payload: String, url: String?) -> String? {
        guard let endpoint = Self.hermesEndpoint(url) else {
            return "AGENT_BAD_ENDPOINT"
        }
        var req = URLRequest(url: endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["text": payload])
        let sem = DispatchSemaphore(value: 0)
        var result: String? = nil
        URLSession.shared.dataTask(with: req) { data, response, error in
            defer { sem.signal() }
            guard error == nil,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data, let body = String(data: data, encoding: .utf8),
                  !body.isEmpty
            else { return }
            result = Self._hermesReplyText(body)
        }.resume()
        _ = sem.wait(timeout: .now() + 60)
        return result
    }
    /// Hermes endpoints are loopback-only. commands.json is a sync-sourced
    /// file; without this gate a tampered entry could exfiltrate the payload
    /// (or probe) to an arbitrary host. Host must be 127.0.0.1, localhost,
    /// or ::1 — no DNS names, no LAN IPs, no schemes other than http.
    static func hermesEndpoint(_ url: String?) -> URL? {
        guard let endpoint = URL(string: url ?? "http://127.0.0.1:8765/ask"),
              endpoint.scheme == "http",
              let host = endpoint.host?.lowercased()
        else { return nil }
        guard host == "127.0.0.1" || host == "localhost" || host == "[::1]" || host == "::1" else {
            return nil
        }
        return endpoint
    }

    /// Accept plain text or `{"text"|"reply"|"response": "..."}` JSON bodies.
    static func _hermesReplyText(_ body: String) -> String {
        if let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["text", "reply", "response", "content"] {
                if let s = obj[key] as? String, !s.isEmpty { return s }
            }
        }
        return body
    }

    /// 共用執行核心（Process+argv，無 shell）。watchdog：5 秒後 SIGTERM，
    /// 再 1 秒仍未退出則 SIGKILL 升級；stdout/stderr 導向 /dev/null——
    /// 未讀取的 pipe 會讓寫超過 64KB 的子程序卡死，waitUntilExit 永不返回。
    /// reportExit=true 時 stderr 改接 Pipe 背景 drain，非零退出 toast 首行錯誤。
    private static func _runProcessAsync(executable: String,
                                         args: [String],
                                         toast: @escaping (String) -> Void,
                                         reportExit: Bool = false) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: executable)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            let errPipe = reportExit ? Pipe() : nil
            p.standardError = errPipe ?? FileHandle.nullDevice
            do {
                try p.run()
            } catch {
                DispatchQueue.main.async { toast("執行失敗: \(error.localizedDescription)") }
                return
            }
            // 背景 drain：pipe 緩衝寫滿會卡住子程序，waitUntilExit 永不返回
            var errText = ""
            let drained = DispatchGroup()
            if let errPipe {
                drained.enter()
                DispatchQueue.global().async {
                    errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(),
                                     encoding: .utf8) ?? ""
                    drained.leave()
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                guard p.isRunning else { return }
                p.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    if p.isRunning { kill(p.processIdentifier, SIGKILL) }
                }
            }
            p.waitUntilExit() // 有 SIGKILL 升級把關，最長約 6 秒必返回
            drained.wait()
            if reportExit, p.terminationStatus != 0 {
                let firstLine = errText.components(separatedBy: .newlines)
                    .first?.trimmingCharacters(in: .whitespaces) ?? ""
                let msg = firstLine.isEmpty ? "指令失敗（exit \(p.terminationStatus)）" : firstLine
                DispatchQueue.main.async { toast(msg) }
            }
        }
    }

    private static func _runShellAsync(_ script: String, toast: @escaping (String) -> Void) {
        _runProcessAsync(executable: "/bin/zsh", args: ["-c", script], toast: toast)
    }
    #endif
}
