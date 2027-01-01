import SwiftUI
import UniformTypeIdentifiers

private extension Data {
    func u32(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        // loadUnaligned：.bin 的 offset 不保證 4-byte 對齊，對齊讀取會 trap
        // （與 IM 端 WikiCorpus.swift 同款）
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self).littleEndian }
    }
    func u16(_ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self).littleEndian }
    }
}

struct ShortcutTab: View {
    @Bindable var store: PrefsStore
    @State private var code = ""
    @State private var content = ""
    @State private var shortcuts: [(code: String, content: String)] = []
    @State private var search = ""
    @State private var codeStatus: AIConfigValidation.CodeStatus?
    @State private var freeCount = 0
    #if !MINIMAL
    @State private var corpusQuery = ""
    @State private var corpusResults: [CorpusHit] = []
    #endif
    @State private var importAlert: String?

    /// 字表編碼快取，依檔案路徑與修改時間失效（匯入新字表後自動重讀）。
    private static var cinCache: (path: String, mtime: Date, codes: Set<String>?)?
    // dev-aware:prefs 寫死 stable 時,dev IM(依 bundle id 讀 YabomishDev)永遠看不到快捷碼
    private static var dir: String {
        commandsDataDir() + "/tables/"
    }
    private static var filePath: String { dir + "user_shortcuts.txt" }

    var body: some View {
        SettingsPage {

                #if !MINIMAL
                SettingsSection(title: "詞庫查詢") {
                    corpusSearchSection
                }
                #endif

                // 頁面說明併入範例 section 的 inline 註腳——全 app 統一 SettingsSection
                // 盒式 idiom,不再用平鋪 SettingsHeader(其餘 8 頁早已是盒式)。
                SettingsSection(title: "範例",
                                footnote: "把空碼變成你的快捷碼——打 4 碼直接輸出整段文字。適合綁定 agent 指令、prompt template、常用片語、簽名檔。點一下範例填入下方新增表單。",
                                footnoteInline: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        demoRow("agpt", "請用繁體中文回答，並附上參考來源")
                        demoRow("amtg", "@channel 今天的 standup 更新如下：")
                        demoRow("acmd", "cd ~/Projects && git status")
                        demoRow("asig", "Best regards, — your name")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }

                SettingsSection(title: "新增快捷碼") {
                    addSection
                }

                SettingsSection(title: "已建立",
                                footnote: "檔案路徑：~/Library/Application Support/\(Self.commandsDataDir().components(separatedBy: "/").last ?? "Yabomish")/tables/user_shortcuts.txt\n# 開頭為註解，可用來分類。修改後輸入 ,,RL + 空白鍵 即時重載。",
                                footnoteInline: true) {
                    listSection
                }
        }
        .onAppear {
            loadShortcuts()
            countFreeCodes()
        }
        .alert("訊息", isPresented: Binding(get: { importAlert != nil }, set: { if !$0 { importAlert = nil } })) {
            Button("好") { importAlert = nil }
        } message: {
            Text(importAlert ?? "")
        }
    }

    // MARK: - Add Section

    @ViewBuilder
    private func demoRow(_ code: String, _ content: String) -> some View {
        Button {
            self.code = code; self.content = content; validateCode()
        } label: {
            HStack(spacing: 8) {
                Text(code).font(Typo.bodyMono)
                    .frame(width: 50, alignment: .leading)
                Text("→").foregroundStyle(.tertiary).font(Typo.cardDesc)
                Text(content).font(Typo.body).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Image(systemName: "plus.circle").font(Typo.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("點一下填入新增表單")
    }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("編碼")
                TextField("4 碼", text: $code)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .font(Typo.bodyMono)
                    .onChange(of: code) { validateCode() }
                statusView
            }
            Text("內容")
            TextEditor(text: $content)
                .font(.body)
                .frame(height: 60)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor))))
                .overlay(alignment: .topLeading) {
                    if content.isEmpty {
                        Text("支援 \\n 換行⋯")
                            .font(.body).foregroundStyle(.tertiary)
                            .padding(.horizontal, 8).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Spacer()
                Button("＋ 新增") { addShortcut() }
                    .disabled(!canAddShortcut)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    /// 編碼正規化：與 validateCode、addShortcut 共用，避免按鈕與實際新增的判斷不一致。
    private var normalizedCode: String {
        code.lowercased().trimmingCharacters(in: .whitespaces)
    }

    /// 可否新增：碼通過 AIConfigValidation.shortcutCodeStatus（4 碼、不在字表、不與一鍵指令同碼）且內容非空。
    private var canAddShortcut: Bool {
        let hasContent = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasContent && !shortcutStatus(for: normalizedCode).blocksSave
    }

    /// 單一快捷碼的狀態。validateCode、addShortcut、canAddShortcut 共用，避免按鈕與實際新增的判斷不一致。
    private func shortcutStatus(for c: String) -> AIConfigValidation.CodeStatus {
        AIConfigValidation.shortcutCodeStatus(
            c,
            cinCodes: Self.cinCodesIfAvailable(),
            commandKeys: Self.commandKeysOnDisk(),
            existingShortcut: shortcuts.contains { $0.code == c })
    }

    @ViewBuilder
    private var statusView: some View {
        if let status = codeStatus {
            if let msg = status.message(code: normalizedCode, maxLength: 4) {
                Text(msg)
                    .foregroundStyle(status.blocksSave ? Typo.error : Typo.warning)
                    .font(Typo.caption)
            } else {
                Text("✓ 可用（空碼）").foregroundStyle(Typo.success).font(Typo.caption)
            }
        }
    }

    /// 載入時的衝突提示：快捷碼與一鍵指令同碼，或快捷碼本身落在字表中（手動編輯檔案造成）。
    private var conflictNote: String? {
        let codes = Set(shortcuts.map(\.code))
        var lines: [String] = []
        // 既有的短碼（不足 4 碼或含非字母）只標示，不自動刪除
        let badFormat = codes.filter { AIConfigValidation.formatStatus($0, length: AIConfigValidation.shortcutCodeLength) != nil }
        if !badFormat.isEmpty { lines.append("不符 4 碼規則（請修正或刪除，未自動刪除）：\(badFormat.sorted().joined(separator: "、"))") }
        let cmd = AIConfigValidation.crossAreaConflicts(shortcutCodes: codes, commandKeys: Self.commandKeysOnDisk())
        if !cmd.isEmpty { lines.append("與一鍵指令同碼（指令與快捷碼只能擇一）：\(cmd.joined(separator: "、"))") }
        if let cin = Self.cinCodesIfAvailable() {
            let inCIN = codes.filter { AIConfigValidation.cinOccupies($0, cinCodes: cin) }.sorted()
            if !inCIN.isEmpty { lines.append("與字表重複：\(inCIN.joined(separator: "、"))") }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: - List Section

    private var listSection: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋", text: $search)
                    .textFieldStyle(.roundedBorder)
                Spacer()
                Button("匯入⋯") { importShortcuts() }
                Button("匯出⋯") { exportShortcuts() }
            }
            List {
                ForEach(filtered, id: \.code) { sc in
                    HStack {
                        Text(sc.code)
                            .font(Typo.bodyMono)
                            .frame(width: 80, alignment: .leading)
                        Text(sc.content).lineLimit(1)
                        Spacer()
                        Button {
                            code = sc.code; content = sc.content
                        } label: {
                            Image(systemName: "pencil")
                                .accessibilityLabel("編輯")
                        }
                        .buttonStyle(.borderless)
                        Button {
                            deleteShortcut(code: sc.code)
                        } label: {
                            Image(systemName: "trash")
                                .accessibilityLabel("刪除")
                        }
                        .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { code = sc.code; content = sc.content }
                }
            }
            .frame(minHeight: 200)
            HStack {
                Text("\(shortcuts.count) 筆快捷碼")
                Spacer()
                Text("4碼空碼剩餘 \(freeCount)")
            }
            .font(Typo.caption).foregroundStyle(.secondary)
            if let note = conflictNote {
                Text(note).font(Typo.caption).foregroundStyle(Typo.warning)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var filtered: [(code: String, content: String)] {
        guard !search.isEmpty else { return shortcuts }
        let q = search.lowercased()
        return shortcuts.filter { $0.code.lowercased().contains(q) || $0.content.contains(q) }
    }

    // MARK: - Data

    private func loadShortcuts() {
        // Migrate from old path if needed
        let oldPath = NSHomeDirectory() + "/Library/YabomishIM/tables/user_shortcuts.txt"
        if !FileManager.default.fileExists(atPath: Self.filePath),
           FileManager.default.fileExists(atPath: oldPath) {
            try? FileManager.default.createDirectory(atPath: Self.dir, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(atPath: oldPath, toPath: Self.filePath)
        }
        guard let text = try? String(contentsOfFile: Self.filePath, encoding: .utf8) else { return }
        shortcuts = text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { return nil }
            let parts = s.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return (code: String(parts[0]), content: String(parts[1]))
        }
    }

    /// 寫入 user_shortcuts.txt，回傳是否成功。失敗時顯示訊息，並從磁碟重讀，讓畫面與檔案一致。
    @discardableResult
    private func saveShortcuts() -> Bool {
        // 保留既有檔案的註解、空行與非快捷碼行在原位，只替換快捷碼列並把新增列接在檔尾；
        // 不再把所有註解搬到最上面（會拆散分類標題）或漏掉縮排註解。
        var lines: [String] = []
        var remaining = shortcuts
        if let existing = try? String(contentsOfFile: Self.filePath, encoding: .utf8) {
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
            try FileManager.default.createDirectory(atPath: Self.dir, withIntermediateDirectories: true)
            try text.write(toFile: Self.filePath, atomically: true, encoding: .utf8)
        } catch {
            importAlert = "快捷碼寫入失敗，檔案未更新：\(error.localizedDescription)"
            shortcuts = []
            loadShortcuts()
            return false
        }
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
        return true
    }

    private func addShortcut() {
        let c = normalizedCode
        let v = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        // 字表編碼、一鍵指令同碼、長度不符都不能新增（與匯入的略過規則一致）
        let status = shortcutStatus(for: c)
        if status.blocksSave {
            importAlert = (status.message(code: c, maxLength: 4) ?? "編碼不可用") + "，未新增。"
            return
        }
        // user_shortcuts.txt 一行一條 code→content；內嵌換行會把一條拆成兩條
        // 實體行（IM 端逐行解析，續行含 tab 時甚至被當成假快捷碼）
        guard !v.contains("\n"), !v.contains("\r") else {
            importAlert = "內容不可包含換行。請移除換行符，或改用單行文字。"
            return
        }
        if let idx = shortcuts.firstIndex(where: { $0.code == c }) {
            shortcuts[idx] = (code: c, content: v)
        } else {
            shortcuts.append((code: c, content: v))
        }
        // 寫入失敗時保留表單內容，方便重試
        guard saveShortcuts() else { countFreeCodes(); return }
        code = ""
        content = ""
        codeStatus = nil
        countFreeCodes()
    }

    private func deleteShortcut(code: String) {
        shortcuts.removeAll { $0.code == code }
        saveShortcuts()
        countFreeCodes()
    }

    private func validateCode() {
        let c = normalizedCode
        codeStatus = c.isEmpty ? nil : shortcutStatus(for: c)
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
        let entryCount = Int(data.u32(4) & 0x00FF_FFFF)
        let codesOff = Int(data.u32(96))
        let stringsOff = Int(data.u32(104))
        var codes = Set<String>()
        for i in 0..<entryCount {
            let eo = codesOff + i * 6
            guard eo + 6 <= data.count else { break }
            let so = stringsOff + Int(data.u32(eo))
            let sl = Int(data.u16(eo + 4))
            guard so + sl <= data.count else { continue }
            if let s = String(data: data[so..<so+sl], encoding: .ascii) {
                codes.insert(s.lowercased())
            }
        }
        return codes
    }

    /// 4 碼空碼 = 26^4 減去字表、快捷碼與一鍵指令已用的 4 碼（一鍵指令與快捷碼不可同碼）。
    private func countFreeCodes() {
        let total = 26 * 26 * 26 * 26 // 26^4
        let used = (Self.cinCodesIfAvailable() ?? [])
            .union(shortcuts.map(\.code))
            .union(Self.commandKeysOnDisk())
            .filter { $0.count == 4 }
        freeCount = max(0, total - used.count)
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

    /// 與 PrefsStore.dataDirName 同規則：dev→YabomishDev、nano→YabomishNano、正式版→Yabomish。
    static func commandsDataDir() -> String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(PrefsStore.currentDataDirName).path
    }

    // MARK: - Import / Export

    private func importShortcuts() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .data]
        panel.allowsOtherFileTypes = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            importAlert = "無法以 UTF-8 讀取檔案：\(url.lastPathComponent)"
            return
        }
        var skippedNL = 0
        let incoming = text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line -> (String, String)? in
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || s.hasPrefix("#") { return nil }
            let parts = s.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let v = String(parts[1])
            // CRLF 殘留或純 CR 斷行的檔案：內容含換行會寫壞 user_shortcuts.txt，整列略過
            if v.contains("\n") || v.contains("\r") { skippedNL += 1; return nil }
            return (String(parts[0]).lowercased(), v)
        }
        // 沒有字表就無法檢查字表衝突，整批不匯入（不能假設沒有衝突）
        guard let cin = Self.cinCodesIfAvailable() else {
            importAlert = "找不到字表 liu.cin，無法檢查字表衝突，未匯入。"
            return
        }
        let commandKeys = Self.commandKeysOnDisk()
        var added = 0, updated = 0, skippedLen: [String] = [], skippedCIN: [String] = [], skippedCmd: [String] = []
        for (c, v) in incoming {
            let existing = shortcuts.contains { $0.code == c }
            let status = AIConfigValidation.shortcutCodeStatus(c, cinCodes: cin, commandKeys: commandKeys,
                                                              existingShortcut: existing)
            switch status {
            case .tooShort, .tooLong, .invalidCharacters: skippedLen.append(c); continue
            case .occupiedCIN, .cannotVerify: skippedCIN.append(c); continue
            case .occupiedByOtherCommand, .occupiedShortcut, .reserved: skippedCmd.append(c); continue
            case .usable, .overridesShortcut: break
            }
            if let idx = shortcuts.firstIndex(where: { $0.code == c }) {
                shortcuts[idx] = (code: c, content: v); updated += 1
            } else {
                shortcuts.append((code: c, content: v)); added += 1
            }
        }
        guard saveShortcuts() else { countFreeCodes(); return }
        countFreeCodes()
        // Build summary
        var msg = "新增 \(added) 筆、覆蓋 \(updated) 筆"
        if !skippedLen.isEmpty {
            msg += "\n略過（長度或字元不符）：\(skippedLen.prefix(5).joined(separator: "、"))"
            if skippedLen.count > 5 { msg += " 等 \(skippedLen.count) 筆" }
        }
        if !skippedCIN.isEmpty {
            msg += "\n略過（字表衝突）：\(skippedCIN.prefix(5).joined(separator: "、"))"
            if skippedCIN.count > 5 { msg += " 等 \(skippedCIN.count) 筆" }
        }
        if !skippedCmd.isEmpty {
            msg += "\n略過（與一鍵指令同碼）：\(skippedCmd.prefix(5).joined(separator: "、"))"
            if skippedCmd.count > 5 { msg += " 等 \(skippedCmd.count) 筆" }
        }
        if skippedNL > 0 {
            msg += "\n略過（含換行的列）：\(skippedNL) 筆"
        }
        importAlert = msg
    }

    private func exportShortcuts() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "yabomish_快捷碼.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = [
            "# Yabomish 快捷碼",
            "# 格式：編碼<Tab>內容（# 開頭為註解，可用來分類）",
            "#",
        ]
        lines.append(contentsOf: shortcuts.map { "\($0.code)\t\($0.content)" })
        let text = lines.joined(separator: "\n")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            importAlert = "匯出失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - Corpus Search

    #if !MINIMAL
    private var corpusSearchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("輸入中文詞查詢是否已收錄", text: $corpusQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { searchCorpus() }
                Button("查詢") { searchCorpus() }
                    .disabled(corpusQuery.count < 2)
            }
            if corpusQuery.trimmingCharacters(in: .whitespaces).count >= 2,
               !corpusQueryTokens.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("斷詞：")
                        .font(Typo.caption)
                        .foregroundStyle(.secondary)
                    Text(corpusQueryTokens.joined(separator: " ／ "))
                        .font(Typo.body)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("corpusSegmentationPreview")
                .accessibilityLabel("斷詞預覽：\(corpusQueryTokens.joined(separator: "、"))")
            }
            if !corpusResults.isEmpty {
                let found = corpusResults.filter { !$0.words.isEmpty }
                if found.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle").foregroundStyle(Typo.error)
                        Text("未在任何詞庫中找到「\(corpusQuery)」").font(Typo.body).foregroundStyle(Typo.error)
                    }
                } else {
                    HStack {
                        Text("✓ 在 \(found.count) 個詞庫中找到").font(Typo.caption).foregroundStyle(Typo.success)
                        Spacer()
                        Button("匯出 CSV⋯") { exportCorpusCSV(found) }
                            .font(Typo.caption)
                    }
                    // Table
                    VStack(spacing: 0) {
                        // Header
                        HStack(spacing: 0) {
                            Text("詞庫").font(Typo.caption).bold().frame(width: 120, alignment: .leading)
                            Text("匹配詞條").font(Typo.caption).bold().frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06))
                        Divider()
                        // Rows
                        ForEach(found, id: \.label) { item in
                            HStack(alignment: .top, spacing: 0) {
                                Text(item.label).font(Typo.caption).frame(width: 120, alignment: .leading).lineLimit(1)
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(item.words, id: \.self) { w in
                                        Text(w).font(Typo.body)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            Divider()
                        }
                    }
                    .background(Color.primary.opacity(0.03))
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.1)))
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    /// 查詢文字的繁中斷詞預覽（NLTokenizer；純本機，無模型下載）。
    private var corpusQueryTokens: [String] {
        ChineseWordSegmenter.words(in: corpusQuery.trimmingCharacters(in: .whitespaces))
    }

    private func exportCorpusCSV(_ hits: [CorpusHit]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "詞庫查詢_\(corpusQuery).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = ["詞庫,詞條"]
        for hit in hits {
            for word in hit.words {
                lines.append("\(csvEscape(hit.label)),\(csvEscape(word))")
            }
        }
        // UTF-8 BOM：讓 Excel 直接開啟中文不亂碼（與查字歷史匯出一致）
        let text = "\u{FEFF}" + lines.joined(separator: "\n") + "\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private struct CorpusHit: Equatable {
        let label: String
        let words: [String]
    }

    private func searchCorpus() {
        let q = corpusQuery.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        var results: [CorpusHit] = []

        let resDirs = PrefsStore.imResourcesCandidates
        let bins: [(String, String)] = DomainData.allDomains.map { ($0.file, $0.label) } + [
            ("chengyu", "成語"), ("phrases", "萌典詞組"), ("ner_phrases", "NER 詞組"),
            ("word_ngram", "維基詞頻"), ("word_news", "新聞詞頻"), ("yoji", "日本熟語"),
        ]
        for (file, label) in bins {
            guard let resDir = resDirs.first(where: {
                FileManager.default.fileExists(atPath: $0 + "/\(file).bin")
            }) else { continue }
            let path = resDir + "/\(file).bin"
            let words = wbmmMatch(path: path, query: q)
            if !words.isEmpty {
                results.append(CorpusHit(label: label, words: words))
            }
        }

        if shortcuts.contains(where: { $0.content.contains(q) || $0.code == q }) {
            let matched = shortcuts.filter { $0.content.contains(q) }.map(\.content)
            results.append(CorpusHit(label: "使用者快捷碼", words: matched.isEmpty ? [q] : Array(matched.prefix(5))))
        }

        if results.isEmpty {
            results.append(CorpusHit(label: "", words: []))
        }
        corpusResults = results
    }

    /// Return matched words from a WBMM bin for the given query.
    /// All bins use suffix format: key + value = full word.
    private func wbmmMatch(path: String, query: String) -> [String] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
              data.count >= 16, data[0] == 0x57, data[1] == 0x42, data[2] == 0x4D, data[3] == 0x4D
        else { return [] }
        let kc = Int(data.u32(4))
        let ki = Int(data.u32(8))
        let vi = Int(data.u32(12))
        var found = Set<String>()

        for plen in 1...query.count {
            let prefix = String(query.prefix(plen))
            let prefixBytes = Array(prefix.utf8)
            var lo = 0, hi = kc - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let eo = ki + mid * 12
                guard eo + 12 <= data.count else { break }
                let so = Int(data.u32(eo))
                let sl = Int(data.u16(eo + 4))
                guard so + sl <= data.count else { break }
                let key = Array(data[so..<(so + sl)])
                if key == prefixBytes {
                    let vs = Int(data.u32(eo + 6))
                    let vc = Int(data.u16(eo + 10))
                    for j in 0..<vc {
                        let vo = vi + (vs + j) * 6
                        guard vo + 6 <= data.count else { break }
                        let vso = Int(data.u32(vo))
                        let vsl = Int(data.u16(vo + 4))
                        guard vso + vsl <= data.count else { continue }
                        if let v = String(data: data[vso..<(vso + vsl)], encoding: .utf8) {
                            let full = prefix + v
                            if full.hasPrefix(query) { found.insert(full) }
                        }
                    }
                    break
                }
                if key.lexicographicallyPrecedes(prefixBytes) { lo = mid + 1 } else { hi = mid - 1 }
            }
            if found.count >= 8 { break }
        }
        return Array(found.sorted().prefix(8))
    }
    #endif
}
