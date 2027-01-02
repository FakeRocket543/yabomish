import SwiftUI
import UniformTypeIdentifiers

struct ShortcutTab: View {
    @Bindable var store: PrefsStore
    @State private var code = ""
    @State private var content = ""
    @State private var shortcuts: [ShortcutItem] = []
    @State private var search = ""
    @State private var codeStatus: AIConfigValidation.CodeStatus?
    @State private var freeCount = 0
    @State private var importAlert: String?

    var body: some View {
        SettingsPage {

                #if !MINIMAL
                SettingsSection(title: "詞庫查詢") {
                    ShortcutCorpusSection(shortcuts: shortcuts)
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
                                footnote: "檔案路徑：~/Library/Application Support/\(ShortcutFileStore.commandsDataDir().components(separatedBy: "/").last ?? "Yabomish")/tables/user_shortcuts.txt\n# 開頭為註解，可用來分類。修改後輸入 ,,RL + 空白鍵 即時重載。",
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

    private var wordQuickPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent(PrefsStore.currentDataDirName, isDirectory: true)
            .appendingPathComponent("word_quick.tsv").path
    }

    /// 單一快捷碼的狀態。validateCode、addShortcut、canAddShortcut 共用，避免按鈕與實際新增的判斷不一致。
    private func shortcutStatus(for c: String) -> AIConfigValidation.CodeStatus {
        AIConfigValidation.shortcutCodeStatus(
            c,
            cinCodes: ShortcutFileStore.cinCodesIfAvailable(),
            commandKeys: ShortcutFileStore.commandKeysOnDisk(),
            existingShortcut: shortcuts.contains { $0.code == c })
    }

    @ViewBuilder
    private var statusView: some View {
        if let status = codeStatus {
            let cin = ShortcutFileStore.cinCodesIfAvailable()
            let maxLength = AIConfigValidation.shortcutCodeLength(for: cin).upperBound
            if let msg = status.message(code: normalizedCode, maxLength: maxLength) {
                Text(msg)
                    .foregroundStyle(status.blocksSave ? Typo.error : Typo.warning)
                    .font(Typo.caption)
            } else {
                Text("✓ 可用（空碼）").foregroundStyle(Typo.success).font(Typo.caption)
            }
            let wqConflicts = ShortcutWordQuickConflicts.conflicts(
                shortcutCodes: [normalizedCode], wordQuickPath: wordQuickPath)
            if !wqConflicts.isEmpty {
                Text("與詞快拼同碼（快捷碼優先、不阻擋新增）：\(wqConflicts.joined(separator: "、"))")
                    .foregroundStyle(Typo.warning).font(Typo.caption)
            }
        }
    }

    /// 載入時的衝突提示：快捷碼與一鍵指令同碼，或快捷碼本身落在字表中（手動編輯檔案造成）。
    private var conflictNote: String? {
        let codes = Set(shortcuts.map(\.code))
        var lines: [String] = []
        // 既有的短碼（不足 4 碼／超過字表最長碼或含非字母）只標示，不自動刪除
        let cinForFormat = ShortcutFileStore.cinCodesIfAvailable()
        let allowedLength = AIConfigValidation.shortcutCodeLength(for: cinForFormat)
        let badFormat = codes.filter { AIConfigValidation.formatStatus($0, length: allowedLength) != nil }
        if !badFormat.isEmpty {
            let rule = allowedLength.lowerBound == allowedLength.upperBound
                ? "\(allowedLength.lowerBound) 碼"
                : "\(allowedLength.lowerBound)–\(allowedLength.upperBound) 碼"
            lines.append("不符 \(rule)規則（請修正或刪除，未自動刪除）：\(badFormat.sorted().joined(separator: "、"))")
        }
        let cmd = AIConfigValidation.crossAreaConflicts(shortcutCodes: codes, commandKeys: ShortcutFileStore.commandKeysOnDisk())
        if !cmd.isEmpty { lines.append("與一鍵指令同碼（指令與快捷碼只能擇一）：\(cmd.joined(separator: "、"))") }
        if let cin = ShortcutFileStore.cinCodesIfAvailable() {
            let inCIN = codes.filter { AIConfigValidation.cinOccupies($0, cinCodes: cin) }.sorted()
            if !inCIN.isEmpty { lines.append("與字表重複：\(inCIN.joined(separator: "、"))") }
        }
        let wq = ShortcutWordQuickConflicts.conflicts(shortcutCodes: Array(codes), wordQuickPath: wordQuickPath)
        if !wq.isEmpty { lines.append("與詞快拼同碼（快捷碼優先、不阻擋）：\(wq.joined(separator: "、"))") }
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

    private var filtered: [ShortcutItem] {
        guard !search.isEmpty else { return shortcuts }
        let q = search.lowercased()
        return shortcuts.filter { $0.code.lowercased().contains(q) || $0.content.contains(q) }
    }

    // MARK: - Data

    private func loadShortcuts() {
        shortcuts = ShortcutFileStore.loadShortcuts()
    }

    /// 寫入 user_shortcuts.txt，回傳是否成功。失敗時顯示訊息，並從磁碟重讀，讓畫面與檔案一致。
    @discardableResult
    private func saveShortcuts() -> Bool {
        if let error = ShortcutFileStore.saveShortcuts(shortcuts) {
            importAlert = "快捷碼寫入失敗，檔案未更新：\(error)"
            shortcuts = []
            loadShortcuts()
            return false
        }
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

    private func countFreeCodes() {
        freeCount = ShortcutFileStore.countFreeCodes(shortcutCodes: shortcuts.map(\.code))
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
        let parsed = ShortcutFileStore.parseImportText(text)
        // 沒有字表就無法檢查字表衝突，整批不匯入（不能假設沒有衝突）
        guard let cin = ShortcutFileStore.cinCodesIfAvailable() else {
            importAlert = "找不到字表 liu.cin，無法檢查字表衝突，未匯入。"
            return
        }
        let outcome = ShortcutFileStore.classifyImport(
            parsed.entries,
            existing: shortcuts,
            cinCodes: cin,
            commandKeys: ShortcutFileStore.commandKeysOnDisk(),
            skippedNL: parsed.skippedNL)
        shortcuts = outcome.shortcuts
        guard saveShortcuts() else { countFreeCodes(); return }
        countFreeCodes()
        importAlert = ShortcutFileStore.importSummary(outcome)
    }

    private func exportShortcuts() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "yabomish_快捷碼.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = ShortcutFileStore.exportText(shortcuts)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            importAlert = "匯出失敗：\(error.localizedDescription)"
        }
    }

}
