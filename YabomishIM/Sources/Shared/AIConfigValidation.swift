import Foundation

/// 設定程式（YabomishPrefs）的 AI 設定驗證與設定包檢查。純函式，只依賴 Foundation，
/// 不含 SwiftUI／AppKit，測試執行檔（YabomishIM/Tests）也能直接驗證。
enum AIConfigValidation {

    /// 與 CommaCommandRunner.reservedCodes 相同。Prefs 不編譯 CommaCommandRunner.swift，
    /// 所以這裡保留一份副本；testAIConfigReservedCopyMatchesRunner 會比對兩份是否一致。
    /// MINIMAL 版沒有 sg／fm 內建，與 CommaCommandRunner 一樣不保留兩者。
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
    /// 與 CommaCommandRunner.reservedPrefixes 相同（同樣由測試比對）。
    static let reservedPrefixes: [String] = ["pr", "ai", "x", "unpin", "afm", "tr"]

    /// 一鍵指令觸發碼長度：4 至 16 個小寫英文字母。
    static let presetKeyLength = 4...16
    /// 內建摘要範本 `sum` 是唯一的 3 碼例外：它只在 `,,` 命名空間觸發，
    /// 不會與直接打字的字表碼 `sum` 混淆；其餘自訂觸發碼維持 4–16 碼空碼規則。
    static let builtinSummaryKey = "sum"
    /// 可由「匯入預設範本」加入、且未匯入時仍以內建 prompt 提供的摘要指令。
    static let summaryTemplateKeys: Set<String> = ["sum", "sumtw", "sumus", "sumjp"]
    /// 舊版固定 4 碼（Boshiamy）；保留供既有呼叫端/測試。
    static let shortcutCodeLength = 4...4

    /// 依字表實際最長碼決定快捷碼長度（最短 4 碼；Cangjie/Array30 可到 5 碼）。
    static func shortcutCodeLength(for cinCodes: Set<String>?) -> ClosedRange<Int> {
        let tableMax = cinCodes?.map(\.count).max() ?? 4
        return 4...max(4, tableMax)
    }

    /// 一個碼的檢查結果。usable 以外都會擋存檔，overridesShortcut 只顯示警告。
    enum CodeStatus: Equatable {
        case tooShort
        case tooLong
        case invalidCharacters
        case reserved
        case occupiedShortcut
        case occupiedByOtherCommand
        case occupiedCIN
        case cannotVerify
        case overridesShortcut
        case usable

        /// true 表示存檔前必須修正。
        var blocksSave: Bool { self != .usable && self != .overridesShortcut }

        /// 顯示給使用者的文字。usable 回傳 nil。
        func message(code: String, maxLength: Int) -> String? {
            switch self {
            case .tooShort: return "至少 4 碼（1 至 3 碼與單字母一律不用）"
            case .tooLong: return "最多 \(maxLength) 碼"
            case .invalidCharacters: return "只能用小寫英文字母 a-z"
            case .reserved: return "「\(code)」是內建指令或保留前綴，不能使用"
            case .occupiedShortcut: return "「\(code)」已是快捷碼，請換一個空碼"
            case .occupiedByOtherCommand: return "「\(code)」已被其他指令使用"
            case .occupiedCIN: return "「\(code)」是字表編碼（或較長字表編碼的前綴），不是空碼"
            case .cannotVerify: return "找不到字表（liu.cin），無法確認是否為空碼"
            case .overridesShortcut: return "「\(code)」已有快捷碼，儲存會覆蓋它"
            case .usable: return nil
            }
        }
    }

    /// 長度與字元檢查。回傳 nil 表示通過。
    static func formatStatus(_ code: String, length: ClosedRange<Int>) -> CodeStatus? {
        if code.count < length.lowerBound { return .tooShort }
        if code.count > length.upperBound { return .tooLong }
        let letters = code.allSatisfy { $0 >= "a" && $0 <= "z" }
        return letters ? nil : .invalidCharacters
    }

    /// token 是否為保留碼或以保留前綴開頭。
    static func isReserved(_ code: String) -> Bool {
        reservedCodes.contains(code) || reservedPrefixes.contains(where: { code.hasPrefix($0) })
    }

    /// 字表占用：code 本身是字表編碼，或是某個較長字表編碼的前綴。
    /// 前綴規則是保守判斷；多字表（Cangjie/Array30 最長 5 碼）可能產生前綴占用。
    static func cinOccupies(_ code: String, cinCodes: Set<String>) -> Bool {
        if cinCodes.contains(code) { return true }
        return cinCodes.contains { $0.count > code.count && $0.hasPrefix(code) }
    }

    /// 一鍵指令觸發碼的狀態（純函式，設定程式與測試共用）。
    /// - cinCodes: 字表編碼（小寫）。nil 表示找不到字表，狀態為 cannotVerify。
    /// - shortcutCodes: 目前 user_shortcuts.txt 的快捷碼。
    /// - otherCommandKeys: commands.json 中其他條目的鍵（不含這一列自己的鍵）。
    /// 判斷順序：格式、保留碼、快捷碼、其他指令、字表。
    static func presetKeyStatus(_ key: String, cinCodes: Set<String>?,
                                shortcutCodes: Set<String>, otherCommandKeys: Set<String>) -> CodeStatus {
        // 內建摘要 `sum`：3 碼保留例外；仍要避開快捷碼與其他指令衝突。
        if key == builtinSummaryKey {
            if shortcutCodes.contains(key) { return .occupiedShortcut }
            if otherCommandKeys.contains(key) { return .occupiedByOtherCommand }
            return .usable
        }
        if let s = formatStatus(key, length: presetKeyLength) { return s }
        if isReserved(key) { return .reserved }
        if shortcutCodes.contains(key) { return .occupiedShortcut }
        if otherCommandKeys.contains(key) { return .occupiedByOtherCommand }
        guard let cin = cinCodes else { return .cannotVerify }
        return cinOccupies(key, cinCodes: cin) ? .occupiedCIN : .usable
    }

    /// 快捷碼的狀態（純函式）。
    /// - commandKeys: commands.json 的所有鍵（一鍵指令與其他指令），快捷碼不可與它們相同。
    /// - existingShortcut: 這個碼已在 user_shortcuts.txt 中，儲存會覆蓋。
    static func shortcutCodeStatus(_ code: String, cinCodes: Set<String>?,
                                   commandKeys: Set<String>, existingShortcut: Bool) -> CodeStatus {
        let allowed = shortcutCodeLength(for: cinCodes)
        if let s = formatStatus(code, length: allowed) { return s }
        if commandKeys.contains(code) { return .occupiedByOtherCommand }
        guard let cin = cinCodes else { return .cannotVerify }
        if cinOccupies(code, cinCodes: cin) { return .occupiedCIN }
        return existingShortcut ? .overridesShortcut : .usable
    }

    /// 同一個碼同時出現在快捷碼與 commands.json 鍵中的清單（已排序）。載入兩邊時用來顯示衝突。
    static func crossAreaConflicts(shortcutCodes: Set<String>, commandKeys: Set<String>) -> [String] {
        shortcutCodes.intersection(commandKeys).sorted()
    }

    /// 只檢查格式與保留碼（不需字表）。
    static func presetKeyProblem(_ key: String) -> String? {
        if key == builtinSummaryKey { return nil }
        if let s = formatStatus(key, length: presetKeyLength) {
            return s.message(code: key, maxLength: presetKeyLength.upperBound)
        }
        if isReserved(key) { return CodeStatus.reserved.message(code: key, maxLength: 0) }
        return nil
    }

    /// AI 端點檢查：名稱不可為空（唯一性由呼叫端判斷），Base URL 必須是 http 或 https 網址。
    static func endpointProblem(name: String, baseURL: String) -> String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "端點名稱不可為空" }
        let raw = baseURL.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return "Base URL 不可為空" }
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty
        else { return "Base URL 必須是 http:// 或 https:// 開頭的網址" }
        return nil
    }

    /// 進階參數（aiExtra）檢查：空字串合法；否則必須是 JSON 物件，且不含 model、messages 保留鍵。
    /// 值照輸入原樣儲存，輸入法遇到格式錯誤時會以提示略過該值。
    static func extraJSONProblem(_ text: String) -> String? {
        if text.isEmpty { return nil }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return "格式錯誤：需要 JSON 物件（{…}），輸入法會略過這個值" }
        if obj["model"] != nil || obj["messages"] != nil {
            return "不可包含 model 或 messages，輸入法會忽略這兩個鍵"
        }
        return nil
    }

    /// 匯出前移除 commands 內每個 ai 物件的明文 apiKey。
    /// removedPlaintextKeys 只計入非空字串的 key；其他欄位原樣保留。輸入字典不會被改動。
    static func sanitizeForExport(_ commands: [String: Any])
        -> (commands: [String: Any], removedPlaintextKeys: Int) {
        var out = commands
        var removed = 0
        for (name, value) in commands {
            guard var entry = value as? [String: Any],
                  var ai = entry["ai"] as? [String: Any],
                  ai["apiKey"] != nil
            else { continue }
            if let s = ai["apiKey"] as? String, !s.isEmpty { removed += 1 }
            ai["apiKey"] = nil
            entry["ai"] = ai
            out[name] = entry
        }
        return (out, removed)
    }

    /// 匯出前移除 ai-endpoints.json 內每個端點的明文 apiKey。端點的 key 應只存鑰匙圈，
    /// 這裡防的是使用者手寫進檔案的 key，避免匯出檔含 key。
    static func sanitizeEndpointsForExport(_ endpoints: [String: Any])
        -> (endpoints: [String: Any], removedPlaintextKeys: Int) {
        var out = endpoints
        var removed = 0
        for (name, value) in endpoints {
            guard var entry = value as? [String: Any], entry["apiKey"] != nil else { continue }
            if let s = entry["apiKey"] as? String, !s.isEmpty { removed += 1 }
            entry["apiKey"] = nil
            out[name] = entry
        }
        return (out, removed)
    }

    /// 設定包匯入前的檢查：版本必須是 1，commands 與 endpoints 必須是物件且其值也是物件。
    /// 回傳 nil 表示通過；否則回傳原因。呼叫端在通過前不得寫入任何檔案。
    static func bundleProblem(_ bundle: [String: Any]) -> String? {
        guard let version = bundle["version"] as? Int, version == 1 else {
            return "設定包版本不是 1，無法辨識"
        }
        guard let commands = bundle["commands"] as? [String: Any] else {
            return "commands 不是 JSON 物件"
        }
        if let bad = commands.first(where: { ($0.value as? [String: Any]) == nil })?.key {
            return "指令「\(bad)」不是 JSON 物件"
        }
        guard let endpoints = bundle["endpoints"] as? [String: Any] else {
            return "endpoints 不是 JSON 物件"
        }
        if let bad = endpoints.first(where: { ($0.value as? [String: Any]) == nil })?.key {
            return "端點「\(bad)」不是 JSON 物件"
        }
        return nil
    }

    /// 設定包匯入的鍵檢查（純函式，D-4）。匯入會整檔取代 commands.json，所以寫入前先檢查：
    /// - 每個鍵都不可與快捷碼相同（與快捷碼存檔的規則一致）。
    /// - type 為 preset 的鍵套用 presetKeyStatus 的全部規則（4 至 16 字母、非保留、不與其他指令同碼、非字表）。
    ///   字表讀不到（cinCodes 為 nil）時，preset 鍵是 cannotVerify，與存檔規則一致。
    /// 回傳最多 5 筆「鍵：原因」（依鍵排序）。空陣列表示可以匯入。呼叫端在結果非空時不得寫入任何檔案。
    static func bundleKeyProblems(_ commands: [String: Any], cinCodes: Set<String>?,
                                  shortcutCodes: Set<String>) -> [String] {
        let maxShown = 5
        let nonPresetKeys = Set(commands.compactMap { k, v -> String? in
            (v as? [String: Any])?["type"] as? String == "preset" ? nil : k
        })
        var problems: [(key: String, msg: String)] = []
        for key in commands.keys.sorted() {
            let isPreset = (commands[key] as? [String: Any])?["type"] as? String == "preset"
            if isPreset {
                let status = presetKeyStatus(key, cinCodes: cinCodes, shortcutCodes: shortcutCodes,
                                             otherCommandKeys: nonPresetKeys)
                if status.blocksSave, let m = status.message(code: key, maxLength: presetKeyLength.upperBound) {
                    problems.append((key, m))
                }
            } else if shortcutCodes.contains(key) {
                let m = CodeStatus.occupiedShortcut.message(code: key, maxLength: 0) ?? ""
                problems.append((key, m))
            }
        }
        return problems.prefix(maxShown).map { "\($0.key)：\($0.msg)" }
    }

    /// commands 中 type 為 shell 的條目數。這些條目會經 /bin/zsh -c 執行，匯入前要使用者確認。
    static func shellEntryCount(_ commands: [String: Any]) -> Int {
        commands.values.filter { (($0 as? [String: Any])?["type"] as? String) == "shell" }.count
    }

    /// 內建一鍵指令範本（「匯入預設範本」用）。key 皆為小寫、彼此不重複；
    /// 除了摘要 `sum` 是 3 碼刻意例外，其餘皆是 4 碼以上空碼（已對照 liu.cin 與 user_shortcuts.txt）。
    /// 摘要家族（`sum`／`sumtw`／`sumus`／`sumjp`）未匯入時也以相同 prompt 內建提供，
    /// 匯入後可在設定程式改寫並覆蓋內建版本。
    static let defaultPresets: [(key: String, name: String, prompt: String)] = [
        // 翻譯／查詢（最常用）
        (key: "fany", name: "英翻中",
         prompt: "把以下英文翻譯成繁體中文：\n{clip}"),
        (key: "zhen", name: "中翻英",
         prompt: "把以下中文翻譯成自然英文：\n{clip}"),
        (key: "jpzh", name: "日翻中",
         prompt: "把以下日文翻譯成繁體中文：\n{clip}"),
        (key: "defn", name: "找詞釋義",
         prompt: "解釋以下詞語或成語的意思與用法（繁中，簡短）：\n{input}\n{clip}"),
        // 寫作改寫
        (key: "wenb", name: "文言→白話",
         prompt: "把以下文言文改寫成現代繁體中文白話，保留原意：\n{clip}"),
        (key: "gwen", name: "公文書體",
         prompt: "把以下內容改寫成正式公文用語（主旨／說明／辦法三段式）：\n{clip}\n補充：{input}"),
        (key: "sum", name: "摘要（預設）",
         prompt: "請將以下內容摘要成三行重點（繁體中文）：\n{clip}"),
        (key: "sumtw", name: "摘要（繁體中文）",
         prompt: "把以下內容濃縮成三行重點（繁體中文）：\n{clip}"),
        (key: "sumus", name: "摘要（English）",
         prompt: "Summarize the following content into three key points in English:\n{clip}"),
        (key: "sumjp", name: "摘要（日本語）",
         prompt: "以下の内容を日本語で3行の要点にまとめてください：\n{clip}"),
        // 社群／工程
        (key: "insg", name: "IG 貼文",
         prompt: "把以下內容改寫成 Instagram 貼文（繁中）：開頭一句吸睛的話，中段條列重點，結尾附 3 至 5 個主題標籤。\n{clip}\n補充：{input}"),
        (key: "thrd", name: "Threads 短文",
         prompt: "把以下內容改寫成 Threads 短文（一句重點 + tag）：\n{clip}"),
        (key: "code", name: "看程式碼",
         prompt: "解釋這段程式碼做什麼、有沒有問題：\n{clip}\n{input}"),
    ]
}
