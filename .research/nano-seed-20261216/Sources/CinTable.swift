import Foundation

/// 直接解析 .cin 純文字的極簡字表。無 bin、無編譯步驟——
/// 啟動或匯入時解析一次（嘸蝦米約兩萬條，數十 ms），之後全部記憶體查詢。
///
/// .cin 是各作者的著作（嘸蝦米為行易所有），本專案不附帶字表，
/// 由使用者在機器上自行匯入。
final class CinTable {
    /// code（小寫）→ 候選字序列（字表原序）
    private(set) var entries: [String: [String]] = [:]
    /// 字 → 所有拆碼（查碼提示用）
    private(set) var reverse: [String: [String]] = [:]
    /// 所有 code 的所有真前綴（auto-commit 的 canExtend 判斷用）
    private(set) var prefixes: Set<String> = []
    /// 合法輸入鍵（%keyname 區段的鍵，小寫）：字母＋,.'[] 等
    private(set) var inputKeys: Set<Character> = []
    private(set) var selKeys: [Character] = Array("0123456789")
    private(set) var tableName = ""
    private(set) var maxCodeLength = 4

    var isEmpty: Bool { entries.isEmpty }

    /// 解析 .cin（UTF-8 優先，失敗退回 Big5——舊式字表常見）。
    /// 回傳載入條目數；檔案不存在或無有效條目回 0。
    @discardableResult
    func load(path: String) -> Int {
        entries = [:]; reverse = [:]; prefixes = []
        inputKeys = []; maxCodeLength = 4
        selKeys = Array("0123456789"); tableName = ""
        guard let data = FileManager.default.contents(atPath: path) else { return 0 }
        let content = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: String.Encoding(
                rawValue: UInt(CFStringConvertEncodingToNSStringEncoding(
                    CFStringEncoding(CFStringEncodings.big5.rawValue))))) ?? ""
        guard !content.isEmpty else { return 0 }

        var inChardef = false, inKeyname = false
        var keynameSeen = false
        var parsedKeys: Set<Character> = []
        content.enumerateLines { line, _ in
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("%selkey ") {
                let keys = String(t.dropFirst(8)).trimmingCharacters(in: .whitespaces)
                if !keys.isEmpty { self.selKeys = Array(keys) }
                return
            }
            if t.hasPrefix("%cname ") {
                self.tableName = String(t.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                return
            }
            if t == "%keyname begin" { inKeyname = true; keynameSeen = true; return }
            if t == "%keyname end" { inKeyname = false; return }
            if t == "%chardef begin" { inChardef = true; return }
            if t == "%chardef end" { inChardef = false; return }
            if inKeyname {
                // 格式：`<鍵> <顯示字>`，只取第一欄的鍵
                if let first = t.split(separator: " ").first, let ch = first.first {
                    parsedKeys.insert(Character(String(ch)).lowercased().first!)
                }
                return
            }
            guard inChardef else { return }
            let parts: [String]
            if t.contains("\t") { parts = t.split(separator: "\t", maxSplits: 1).map(String.init) }
            else { parts = t.split(separator: " ", maxSplits: 1).map(String.init) }
            guard parts.count == 2 else { return }
            let code = parts[0].lowercased()
            let char = parts[1].trimmingCharacters(in: .whitespaces)
            guard !code.isEmpty, !char.isEmpty else { return }
            self.entries[code, default: []].append(char)
        }
        // 無 keyname 區段的字表：預設英文字母
        inputKeys = keynameSeen ? parsedKeys : Set("abcdefghijklmnopqrstuvwxyz")
        // 反查表、前綴集、最長碼（由資料衍生——初始 4 只作空表 fallback，不可只增不減）
        var derived = 0
        for (code, chars) in entries {
            if code.count > derived { derived = code.count }
            for i in 1..<code.count { prefixes.insert(String(code.prefix(i))) }
            for char in chars {
                for scalar in char.unicodeScalars {
                    let ch = String(scalar)
                    reverse[ch, default: []].append(code)
                }
            }
        }
        maxCodeLength = entries.isEmpty ? 4 : derived
        return entries.count
    }

    /// 精確碼查候選（字表原序）
    func lookup(_ code: String) -> [String] {
        entries[code.lowercased()] ?? []
    }

    /// 是否還能加長（有更長的 code 以目前組字為前綴）
    func canExtend(_ code: String) -> Bool {
        prefixes.contains(code.lowercased())
    }

    /// 鍵是否為字表合法輸入鍵
    func isInputKey(_ ch: Character) -> Bool {
        inputKeys.contains(Character(ch.lowercased()))
    }

    /// 查碼提示：`字 → 碼1 / 碼2`（限 3 組，短的在前）
    func codeHint(for char: String) -> String? {
        guard let codes = reverse[char], !codes.isEmpty else { return nil }
        let sorted = codes.sorted { $0.count < $1.count }
        return "\(char) → \(sorted.prefix(3).joined(separator: " / "))"
    }
}
