import Foundation

/// user_shortcuts.txt 的一筆快捷碼（編碼→內容）。
typealias ShortcutItem = (code: String, content: String)

/// 快捷碼檔（user_shortcuts.txt）的讀寫、字表／指令鍵查詢與匯入匯出資料處理。
/// 不碰任何 NS panel 或 UI 狀態；失敗訊息以字串回傳給呼叫端顯示。
enum ShortcutFileStore {
    /// 字表編碼快取，依檔案路徑與修改時間失效（匯入新字表後自動重讀）。
    private static var cinCache: (path: String, mtime: Date, codes: Set<String>?)?

    // dev-aware:prefs 寫死 stable 時,dev IM(依 bundle id 讀 YabomishDev)永遠看不到快捷碼
    static var dir: String {
        commandsDataDir() + "/tables/"
    }
    static var filePath: String { dir + "user_shortcuts.txt" }

    /// 與 PrefsStore.dataDirName 同規則：dev→YabomishDev、nano→YabomishNano、正式版→Yabomish。
    static func commandsDataDir() -> String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(PrefsStore.currentDataDirName).path
    }

    /// 讀取快捷碼。舊路徑 ~/Library/YabomishIM/tables/user_shortcuts.txt 會先搬遷到新路徑。
    static func loadShortcuts() -> [ShortcutItem] {
        // Migrate from old path if needed
        let oldPath = NSHomeDirectory() + "/Library/YabomishIM/tables/user_shortcuts.txt"
        if !FileManager.default.fileExists(atPath: filePath),
           FileManager.default.fileExists(atPath: oldPath) {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(atPath: oldPath, toPath: filePath)
        }
        guard let text = try? String(contentsOfFile: filePath, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { return nil }
            let parts = s.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return (code: String(parts[0]), content: String(parts[1]))
        }
    }

    /// 寫入 user_shortcuts.txt，回傳錯誤訊息（nil 表示成功）。
    static func saveShortcuts(_ shortcuts: [ShortcutItem]) -> String? {
        // 保留既有檔案的註解、空行與非快捷碼行在原位，只替換快捷碼列並把新增列接在檔尾；
        // 不再把所有註解搬到最上面（會拆散分類標題）或漏掉縮排註解。
        var lines: [String] = []
        var remaining = shortcuts
        if let existing = try? String(contentsOfFile: filePath, encoding: .utf8) {
            let existingLines = existing.components(separatedBy: "\n")
            for line in existingLines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") {
                    lines.append(line)
                    continue
                }
                let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    let key = parts[0].trimmingCharacters(in: .whitespaces)
                    if let idx = remaining.firstIndex(where: { $0.code == key }) {
                        lines.append("\(remaining[idx].code)\t\(remaining[idx].content)")
                        remaining.remove(at: idx)
                    }
                } else {
                    lines.append(line)
                }
            }
        }
        lines.append(contentsOf: remaining.map { "\($0.code)\t\($0.content)" })
        // 移除檔尾多餘空行（現有檔尾換行會造成一個空元素）
        while lines.last?.isEmpty == true { lines.removeLast() }
        let text = lines.joined(separator: "\n")
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try text.write(toFile: filePath, atomically: true, encoding: .utf8)
        } catch {
            return error.localizedDescription
        }
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
        return nil
    }

    /// 字表編碼（小寫）。選擇規則與輸入法一致：liu.bin 不比 liu.cin 舊就讀 bin，否則讀 liu.cin 原文。
    /// liu.cin 找 sharedDir，再找舊路徑 ~/Library/YabomishIM/liu.cin。沒有任何字表回傳 nil（無法驗證，不等於空表）。
    static func cinCodesIfAvailable() -> Set<String>? {
        let fm = FileManager.default
        let binPath = commandsDataDir() + "/liu.bin"
        let cinCandidates = [commandsDataDir() + "/liu.cin", NSHomeDirectory() + "/Library/YabomishIM/liu.cin"]
        let cinPath = cinCandidates.first(where: { fm.fileExists(atPath: $0) })
        func mtime(_ p: String) -> Date {
            (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date ?? Date.distantPast
        }
        // 與輸入法一致（CINTable.ensureFreshCompiledBin）：liu.bin 不比 liu.cin 舊就用 bin，否則用 cin 原文重編的結果。
        let useBin = fm.fileExists(atPath: binPath) && (cinPath == nil || mtime(binPath) >= mtime(cinPath!))
        if useBin {
            let m = mtime(binPath)
            if let cache = cinCache, cache.path == binPath, cache.mtime == m { return cache.codes }
            let codes = loadBinCodes(path: binPath)
            cinCache = (binPath, m, codes)
            return codes
        }
        guard let cin = cinPath else { return nil }
        let m = mtime(cin)
        if let cache = cinCache, cache.path == cin, cache.mtime == m { return cache.codes }
        let codes = parseCINCodes(path: cin)
        cinCache = (cin, m, codes)
        return codes
    }

    /// 讀 liu.cin 的 %chardef begin…end 區段，取每列第一欄（編碼）並轉小寫。
    private static func parseCINCodes(path: String) -> Set<String>? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var codes = Set<String>()
        var inChardef = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t == "%chardef begin" { inChardef = true; continue }
            if t == "%chardef end" { break }
            guard inChardef, let first = t.split(whereSeparator: { $0 == " " || $0 == "\t" }).first else { continue }
            codes.insert(first.lowercased())
        }
        return codes
    }

    /// 讀 liu.bin（CINCompiler 輸出的二進位表）。格式錯誤回傳 nil。
    private static func loadBinCodes(path: String) -> Set<String>? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
              data.count >= 128,
              data[0] == 0x43, data[1] == 0x49, data[2] == 0x4E, data[3] == 0x4D
        else { return nil }
        // byte 7 與 binVersion 重疊:v1 bin 不遮罩會多算 1<<24 條,遍歷全讀垃圾
        // (IM 端 CINTable 同款修正 82a5cf6;PinnedOrderSection 同步此修)
        let entryCount = Int(PrefsBinaryReader.u32(data, 4) & 0x00FF_FFFF)
        let codesOff = Int(PrefsBinaryReader.u32(data, 96))
        let stringsOff = Int(PrefsBinaryReader.u32(data, 104))
        var codes = Set<String>()
        for i in 0..<entryCount {
            let eo = codesOff + i * 6
            guard eo + 6 <= data.count else { break }
            let so = stringsOff + Int(PrefsBinaryReader.u32(data, eo))
            let sl = Int(PrefsBinaryReader.u16(data, eo + 4))
            guard so + sl <= data.count else { continue }
            if let s = String(data: data[so..<so+sl], encoding: .ascii) {
                codes.insert(s.lowercased())
            }
        }
        return codes
    }

    /// 4 碼空碼 = 26^4 減去字表、快捷碼與一鍵指令已用的 4 碼（一鍵指令與快捷碼不可同碼）。
    static func countFreeCodes(shortcutCodes: [String]) -> Int {
        let total = 26 * 26 * 26 * 26 // 26^4
        let used = (cinCodesIfAvailable() ?? [])
            .union(shortcutCodes)
            .union(commandKeysOnDisk())
            .filter { $0.count == 4 }
        return max(0, total - used.count)
    }

    /// commands.json 的所有鍵（一鍵指令與其他指令）。讀取失敗或檔案不存在回傳空集合。
    static func commandKeysOnDisk() -> Set<String> {
        let path = commandsDataDir() + "/commands.json"
        guard let data = FileManager.default.contents(atPath: path),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return Set(dict.keys)
    }

    /// user_shortcuts.txt 的快捷碼（小寫）。與列表讀寫使用同一路徑。
    static func shortcutCodesOnDisk() -> Set<String> {
        guard let text = try? String(contentsOfFile: filePath, encoding: .utf8) else { return [] }
        var codes = Set<String>()
        for line in text.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { continue }
            if let tab = s.firstIndex(of: "\t") { codes.insert(String(s[..<tab]).lowercased()) }
        }
        return codes
    }

    // MARK: - Import / Export

    /// 解析匯入檔文字：每列「編碼<Tab>內容」，忽略空行與 # 註解；
    /// 內容含換行（CRLF 殘留或純 CR 斷行）的列整列略過。
    static func parseImportText(_ text: String) -> (entries: [(code: String, content: String)], skippedNL: Int) {
        var skippedNL = 0
        let entries = text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line -> (String, String)? in
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || s.hasPrefix("#") { return nil }
            let parts = s.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let v = String(parts[1])
            // CRLF 殘留或純 CR 斷行的檔案：內容含換行會寫壞 user_shortcuts.txt，整列略過
            if v.contains("\n") || v.contains("\r") { skippedNL += 1; return nil }
            return (String(parts[0]).lowercased(), v)
        }
        return (entries, skippedNL)
    }

    struct ImportOutcome {
        var shortcuts: [ShortcutItem]
        var added: Int
        var updated: Int
        var skippedLen: [String]
        var skippedCIN: [String]
        var skippedCmd: [String]
        var skippedNL: Int
    }

    /// 匯入分類：沿用快捷碼字表與指令衝突規則，回傳合併後清單與略過統計。
    /// 呼叫端先確認 cinCodesIfAvailable() != nil（沒有字表不得匯入）。
    static func classifyImport(_ incoming: [(code: String, content: String)],
                               existing: [ShortcutItem],
                               cinCodes: Set<String>,
                               commandKeys: Set<String>,
                               skippedNL: Int) -> ImportOutcome {
        var merged = existing
        var added = 0, updated = 0
        var skippedLen: [String] = [], skippedCIN: [String] = [], skippedCmd: [String] = []
        for (c, v) in incoming {
            let isExisting = merged.contains { $0.code == c }
            let status = AIConfigValidation.shortcutCodeStatus(c, cinCodes: cinCodes, commandKeys: commandKeys,
                                                              existingShortcut: isExisting)
            switch status {
            case .tooShort, .tooLong, .invalidCharacters: skippedLen.append(c); continue
            case .occupiedCIN, .cannotVerify: skippedCIN.append(c); continue
            case .occupiedByOtherCommand, .occupiedShortcut, .reserved: skippedCmd.append(c); continue
            case .usable, .overridesShortcut: break
            }
            if let idx = merged.firstIndex(where: { $0.code == c }) {
                merged[idx] = (code: c, content: v); updated += 1
            } else {
                merged.append((code: c, content: v)); added += 1
            }
        }
        return ImportOutcome(shortcuts: merged, added: added, updated: updated,
                             skippedLen: skippedLen, skippedCIN: skippedCIN, skippedCmd: skippedCmd,
                             skippedNL: skippedNL)
    }

    /// 匯入結果摘要文字（供提示框顯示）。
    static func importSummary(_ outcome: ImportOutcome) -> String {
        var msg = "新增 \(outcome.added) 筆、覆蓋 \(outcome.updated) 筆"
        if !outcome.skippedLen.isEmpty {
            msg += "\n略過（長度或字元不符）：\(outcome.skippedLen.prefix(5).joined(separator: "、"))"
            if outcome.skippedLen.count > 5 { msg += " 等 \(outcome.skippedLen.count) 筆" }
        }
        if !outcome.skippedCIN.isEmpty {
            msg += "\n略過（字表衝突）：\(outcome.skippedCIN.prefix(5).joined(separator: "、"))"
            if outcome.skippedCIN.count > 5 { msg += " 等 \(outcome.skippedCIN.count) 筆" }
        }
        if !outcome.skippedCmd.isEmpty {
            msg += "\n略過（與一鍵指令同碼）：\(outcome.skippedCmd.prefix(5).joined(separator: "、"))"
            if outcome.skippedCmd.count > 5 { msg += " 等 \(outcome.skippedCmd.count) 筆" }
        }
        if outcome.skippedNL > 0 {
            msg += "\n略過（含換行的列）：\(outcome.skippedNL) 筆"
        }
        return msg
    }

    /// 匯出檔內容：標頭註解 + 每筆「編碼<Tab>內容」。
    static func exportText(_ shortcuts: [ShortcutItem]) -> String {
        var lines = [
            "# Yabomish 快捷碼",
            "# 格式：編碼<Tab>內容（# 開頭為註解，可用來分類）",
            "#",
        ]
        lines.append(contentsOf: shortcuts.map { "\($0.code)\t\($0.content)" })
        return lines.joined(separator: "\n")
    }
}
