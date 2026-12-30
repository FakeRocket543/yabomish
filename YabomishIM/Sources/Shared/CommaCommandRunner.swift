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
/// - `preset` → 預設 prompt：`,,IG` 或 `,,IG〈補打〉` 直接命中（最長 key 前綴比對，鍵大小寫不拘）。
///              `,,PR` 開選擇器、`,,PR〈碼〉` 亦可前綴比對啟用（僅 macOS）。
///              樣板 {clip}=開窗當下的剪貼簿快照（上限 8000 字）、{input}=碼後殘餘字；進浮動窗可再編輯
///
/// 保留字與優先序：內建碼與模式碼（如 SP、ZH、P）永遠優先，同名的自訂條目不會以 ,,碼 觸發。
/// 完整名精確命中的自訂 text、shell、open、hermes 條目，只優先於 pr 與 ai 兩個前綴（例如 prod）。
/// 內建碼、模式碼，以及 x、unpin 家族仍是內建先（例如 xs 不會蓋掉 ,,XS 存語境）。
/// 以 pr、ai、x、unpin 開頭的 preset 在完整版不能用 ,,碼 直接觸發（內建分支先處理），仍可用 ,,PR〈碼〉 啟用。
/// MINIMAL 編譯沒有 x 家族，x 開頭的自訂條目在該版照常派送。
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
        /// （見 effectiveAI）。
        let endpoint: String?
        /// 此 preset 專屬的 Keychain account（AIKeychain）——API key 不落檔。
        let keyAccount: String?
        /// mode "agent"：本機 agent 端點（loopback 限定，經 hermesEndpoint 閘門），
        /// 預設 http://127.0.0.1:8765/ask。
        let url: String?
        /// HTTP body 進階參數（各家 effort/reasoning/thinking 等）——原樣灌進
        /// chat.completions body，"model"/"messages" 保留鍵會被忽略。
        /// 逐鍵合併：全域 aiExtra（最底層）< endpoint.extra < preset.extra，同鍵以 preset 為準。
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
    /// 最近一次 reload 略過的條目或整檔（設定程式可讀取顯示）。
    private(set) static var skippedEntries: [SkippedEntry] = []

    /// Number of configured shell entries; surfaced after `,,RL` so a reload
    /// that introduced shell commands cannot happen silently.
    static var shellCommandCount: Int {
        commands.values.filter { $0.type == "shell" }.count
    }

    /// reload 略過的項目。file 為檔名，key 為條目鍵（整檔問題時為空字串），reason 為簡短原因。
    struct SkippedEntry: Equatable {
        let file: String
        let key: String
        let reason: String
    }

    static var configPath: String {
        AppConstants.sharedDir + "/commands.json"
    }
    static var endpointsPath: String {
        AppConstants.sharedDir + "/ai-endpoints.json"
    }
    static func reload() { reload(path: configPath) }

    /// Load commands from an explicit path (tests / sync import).
    /// endpoints 一併重讀：取與 path 同目錄的 ai-endpoints.json。
    /// 兩檔都逐條解碼：單一條目壞掉只略過該條（記入 skippedEntries），其餘照常載入。
    /// 檔案不存在 → 該檔視為空，不記錄；內容不是 JSON 物件 → 整檔略過並記錄。
    static func reload(path: String) {
        var skipped: [SkippedEntry] = []
        if let data = FileManager.default.contents(atPath: path) {
            let decoded = decodeCommands(data)
            commands = decoded.commands
            skipped += decoded.skipped
        } else {
            commands = [:]
        }
        let epPath = (path as NSString).deletingLastPathComponent + "/ai-endpoints.json"
        if let data = FileManager.default.contents(atPath: epPath) {
            let decoded = decodeEntries(AIEndpoint.self, from: data, file: "ai-endpoints.json")
            endpoints = decoded.entries
            skipped += decoded.skipped
        } else {
            endpoints = [:]
        }
        skippedEntries = skipped
    }

    /// commands.json 解碼。鍵統一小寫（比對時輸入也轉小寫，見 resolvePreset）。
    /// 大小寫不同的重複鍵只留已是小寫的那一條，其餘記為略過。
    static func decodeCommands(_ data: Data) -> (commands: [String: Command], skipped: [SkippedEntry]) {
        let decoded = decodeEntries(Command.self, from: data, file: "commands.json")
        var out: [String: Command] = [:]
        var skipped = decoded.skipped
        let ordered = decoded.entries.sorted { a, b in
            let aLower = a.key == a.key.lowercased()
            let bLower = b.key == b.key.lowercased()
            return aLower != bLower ? aLower : a.key < b.key
        }
        for (key, cmd) in ordered {
            let lower = key.lowercased()
            if lower.isEmpty {
                skipped.append(SkippedEntry(file: "commands.json", key: key, reason: "鍵為空，已略過"))
            } else if out[lower] == nil {
                out[lower] = cmd
            } else {
                skipped.append(SkippedEntry(file: "commands.json", key: key,
                                            reason: "與其他鍵大小寫相同，已略過"))
            }
        }
        return (out, skipped)
    }

    /// 逐條解碼 JSON 物件：每個值各自交給 JSONDecoder，失敗只略過該條。
    /// 整檔不是 JSON 物件時回傳空字典與一筆 key 為空字串的略過紀錄。
    static func decodeEntries<T: Decodable>(_ type: T.Type, from data: Data,
                                            file: String) -> (entries: [String: T], skipped: [SkippedEntry]) {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([:], [SkippedEntry(file: file, key: "", reason: "不是 JSON 物件，整檔略過")])
        }
        let decoder = JSONDecoder()
        var entries: [String: T] = [:]
        var skipped: [SkippedEntry] = []
        for (key, value) in raw {
            do {
                let itemData = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
                entries[key] = try decoder.decode(T.self, from: itemData)
            } catch DecodingError.keyNotFound(let missing, _) {
                skipped.append(SkippedEntry(file: file, key: key, reason: "缺少欄位 \(missing.stringValue)"))
            } catch {
                skipped.append(SkippedEntry(file: file, key: key, reason: "欄位格式錯誤"))
            }
        }
        return (entries, skipped)
    }

    /// 保留碼：內建指令與模式碼。自訂條目與 preset 不可覆蓋。
    /// sg 只在完整版有內建（InputEngine 的 sg 位於 #if !MINIMAL），所以 MINIMAL 不保留 sg，該版的 sg 條目照常派送。
    /// 設定程式不編譯本檔，驗證用的副本在 AIConfigValidation.reservedCodes，測試會比對兩者。
    static let reservedCodes: [String] = {
        var codes = ["rs", "lh", "rh", "rl", "pin", "rp"]
        #if !MINIMAL
        codes.append("sg")
        codes.append("fm")
        #endif
        codes += ["v", "vt", "vs", "va", "tr", "c", "b", "f", "p", "zh", "h",
                  "pys", "pyt", "to", "t", "s", "sp", "sl", "ts", "st", "j"]
        return codes
    }()
    /// 保留前綴：由內建分支處理。只有 pr、ai 讓位給完整名精確命中的 text／shell／open／hermes 條目（見 customOverridesBuiltin）。
    /// afm 家族（`,,AFM<文字>`／`,,AFMR`）與 tr 家族（`,,TR<lang>`）為內建前綴：GUI 驗證據此拒絕開頭的自訂鍵（見 AIConfigValidation 副本）。
    static let reservedPrefixes: [String] = ["pr", "ai", "x", "unpin", "afm", "tr"]

    /// token 是否恰為保留碼或保留前綴（精確比對；prod 這類以前綴開頭的自訂名不算）。
    static func isReservedToken(_ token: String) -> Bool {
        reservedCodes.contains(token) || reservedPrefixes.contains(token)
    }

    /// token 精確命中 commands.json 中型別為 text／shell／open／hermes 的條目。
    static func isExecutableEntry(_ token: String) -> Bool {
        guard let cmd = commands[token] else { return false }
        return ["text", "shell", "open", "hermes"].contains(cmd.type)
    }

    /// 完整名精確命中的自訂條目（text／shell／open／hermes）能否先於內建分支派送。
    /// 規則：只有 pr、ai 兩個前綴讓位，例如 text 條目 prod 與 aiwrite 會先於 pr、ai 前綴派送。
    /// 保留碼（內建指令與模式碼，見 reservedCodes）、精確的 pr 與 ai，以及 x、unpin、tr 開頭的名稱仍先於自訂條目，
    /// 所以 text 條目 xs 不會蓋掉 ,,XS 存語境，text 條目 t 不會蓋掉 ,,T，text 條目 trex 不會蓋掉 ,,TR 家族。
    static func customOverridesBuiltin(_ token: String) -> Bool {
        guard isExecutableEntry(token), !isReservedToken(token) else { return false }
        return !token.hasPrefix("x") && !token.hasPrefix("unpin") && !token.hasPrefix("tr")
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
    /// 輸入先轉小寫，commands 的鍵在 reload 時已轉小寫，所以大寫存檔的 key 也能命中。
    static func resolvePreset(_ sub: String) -> (command: Command, key: String, rest: String)? {
        let lower = sub.lowercased()
        var best: (Command, String)? = nil
        for (k, c) in commands where c.type == "preset" && lower.hasPrefix(k) {
            if best == nil || k.count > best!.1.count { best = (c, k) }
        }
        guard let (c, k) = best, c.prompt != nil else { return nil }
        return (command: c, key: k, rest: String(sub.dropFirst(k.count)))
    }

    /// preset 的 ai.endpoint 指向 ai-endpoints.json 的條目時，缺的欄位由端點補上。
    /// 欄位優先序：preset 明寫 > 端點 > 全域設定（全域 fallback 由 runAIHTTP、runAICLI 處理）。
    /// extra 逐鍵合併：端點 extra 為底，preset extra 同鍵覆寫。查不到端點時原樣回傳。
    /// AIEndpoint 沒有 mode、command 欄，cli 樣板不會從端點補。
    static func effectiveAI(_ ai: PresetAI?) -> PresetAI? {
        guard let ai, let name = ai.endpoint, let ep = endpoints[name] else { return ai }
        let extra: [String: JSONValue]? = (ai.extra == nil && ep.extra == nil)
            ? nil
            : (ep.extra ?? [:]).merging(ai.extra ?? [:]) { _, preset in preset }
        return PresetAI(mode: ai.mode, command: ai.command,
                        baseURL: ai.baseURL ?? ep.baseURL,
                        model: ai.model ?? ep.model,
                        apiKey: ai.apiKey, endpoint: ai.endpoint,
                        keyAccount: ai.keyAccount ?? ep.keyAccount,
                        url: ai.url, extra: extra)
    }

    /// Normalize a base URL for credential-target matching (case/trailing slash/whitespace).
    static func normalizedBaseURL(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
    }

    /// Keychain accounts are bound to their endpoint: `endpoint/<name>` is usable only
    /// when the target base URL matches that endpoint, and `default` only for the global
    /// base URL. This prevents a tampered preset in commands.json from sending a stored
    /// API key to an attacker-controlled server. Explicit plaintext `apiKey` remains the
    /// caller's own choice.
    static func authorizedKeyAccount(_ account: String?, forBaseURL baseURL: String,
                                     globalBaseURL: String) -> String? {
        guard let account, !account.isEmpty else { return nil }
        let target = normalizedBaseURL(baseURL)
        if account == "default" {
            return target == normalizedBaseURL(globalBaseURL) ? account : nil
        }
        guard account.hasPrefix("endpoint/") else { return nil }
        let name = String(account.dropFirst("endpoint/".count))
        guard !name.isEmpty, let ep = endpoints[name], let epURL = ep.baseURL,
              normalizedBaseURL(epURL) == target else { return nil }
        return account
    }

    /// aiCommand 樣板 → argv（純函式，runAICLI 與測試共用）。
    /// 樣板以空白切欄；{prompt} 與 {clip} 只在樣板內代入，代入的文字不會再被替換。
    /// 樣板沒有 {prompt} 時，prompt 追加為最後一欄。空白樣板回傳空陣列。
    static func buildCLIArgv(template: String, prompt: String, clip: String) -> [String] {
        let tmpl = template.trimmingCharacters(in: .whitespaces)
        guard !tmpl.isEmpty else { return [] }
        var argv = tmpl.split(separator: " ").map { token -> String in
            token.components(separatedBy: "{prompt}")
                .map { $0.replacingOccurrences(of: "{clip}", with: clip) }
                .joined(separator: prompt)
        }
        if !tmpl.contains("{prompt}") { argv.append(prompt) }
        return argv
    }

    /// Try to execute a platform command (shell/open/hermes, macOS-only).
    /// Returns true only when something was actually dispatched — 殘缺項目
    /// （open 無 app、shell 無 run、hermes 無 send、未知型別）回傳 false，
    /// 讓呼叫端的「未知命令」fallback 接手。
    static func tryExecute(_ cmd: String,
                           toast: @escaping (String) -> Void,
                           error: ((String) -> Void)? = nil,
                           deliver: @escaping (String) -> Void = { _ in }) -> Bool {
        #if os(macOS)
        guard let command = commands[cmd] else { return false }
        let fail: (String) -> Void = { message in
            if let error { error(message) } else { toast(message) }
        }
        switch command.type {
        case "open":
            // Process+argv，不經 shell：commands.json 為同步來源，app 名含引號
            // 曾可逃出單引號執行任意指令（cf. InputEngine `,,P` 的寫法）。
            // bundle（open -b）比 app 名稱（open -a）穩：不受系統語系影響。
            if let bundle = command.bundle {
                _runProcessAsync(executable: "/usr/bin/open", args: ["-b", bundle],
                                 toast: fail, reportExit: true)
            } else if let app = command.app {
                _runProcessAsync(executable: "/usr/bin/open", args: ["-a", app],
                                 toast: fail, reportExit: true)
            } else {
                return false
            }
        case "shell":
            guard let script = command.run else { return false }
            _runShellAsync(script, toast: fail)
        case "hermes":
            guard let payload = command.send else { return false }
            _askHermes(payload: payload, url: command.url, toast: toast, onError: fail, deliver: deliver)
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
                                   onError: @escaping (String) -> Void,
                                   deliver: @escaping (String) -> Void) {
        guard let endpoint = Self.hermesEndpoint(url) else {
            onError("Hermes 僅允許本機位址（127.0.0.1 / localhost / ::1）"); return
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
                    onError("Hermes 失敗: \(error.localizedDescription)")
                    return
                }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let data, let body = String(data: data, encoding: .utf8),
                      !body.isEmpty else {
                    onError("Hermes 無回應"); return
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
        _runProcessAsync(executable: "/bin/zsh", args: ["-c", script], toast: toast, reportExit: true)
    }
    #endif
}
