import SwiftUI

/// 翻譯分頁的「自定義翻譯指令」編輯器。
/// 每列是 `,,TR<別名>` → 目標語言；存成 `translationCustomCommands` JSON 字串，
/// 由 IM 的 CommaCommandDispatcher 在 `,,TR` 分支解析（使用者別名優先於內建別名）。
struct TranslationCommandsSection: View {
    @Bindable var store: PrefsStore

    @State private var rows: [TranslationCommandRow] = []
    @State private var loaded = false
    @State private var savedCanonical = ""
    @State private var lastLoadedRows: [TranslationCommandRow] = []
    @State private var status = ""

    var body: some View {
        SettingsSection(
            title: "自定義翻譯指令",
            footnote: "在 ,,TR 後直接接別名使用：例如別名 hk、目標繁體中文 → 打 ,,TRhk + Space 翻譯。別名限 1–16 個英文字母，同名會覆蓋內建 ,,TR 別名；目標可選常用語言或自訂 BCP-47 代碼（如 ru、en-GB），仍需 macOS 26 以上的系統翻譯與已安裝語言包。存檔後 IM 會自動重讀設定。"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if !rows.isEmpty {
                    HStack(spacing: 8) {
                        Text("別名（,,TR…）")
                            .font(Typo.caption).foregroundStyle(.secondary)
                            .frame(width: 170, alignment: .leading)
                        Text("目標語言")
                            .font(Typo.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                }
                ForEach($rows) { $row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(",,TR")
                                    .font(Typo.bodyMono)
                                    .foregroundStyle(.secondary)
                                TextField("hk", text: $row.alias)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 118)
                                    .accessibilityLabel("翻譯指令別名")
                            }
                            .frame(width: 170, alignment: .leading)
                            Picker("", selection: targetSelection(for: $row)) {
                                ForEach(TranslationSupport.targets, id: \.code) { target in
                                    Text(target.label).tag(target.code)
                                }
                                Text("自訂語言代碼…").tag(Self.customTargetTag)
                            }
                            .labelsHidden()
                            .frame(width: 170)
                            .accessibilityLabel("翻譯目標語言")
                            Button(role: .destructive) {
                                rows.removeAll { $0.id == row.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("刪除自定義翻譯指令")
                            Spacer(minLength: 0)
                        }
                        if !isCuratedTarget(row.target) {
                            HStack(spacing: 6) {
                                Text("語言代碼")
                                    .font(Typo.caption).foregroundStyle(.secondary)
                                TextField("例如 ru、it、en-GB", text: $row.target)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 160)
                                    .accessibilityLabel("自訂目標語言代碼")
                                Text("BCP-47，需系統翻譯支援")
                                    .font(Typo.caption).foregroundStyle(.secondary)
                            }
                            .padding(.leading, 178)
                        }
                        if let issue = issue(for: row) {
                            Text(issue)
                                .font(Typo.caption)
                                .foregroundStyle(Typo.error)
                                .padding(.leading, 178)
                        } else if let override = overrideNote(for: row) {
                            Text(override)
                                .font(Typo.caption)
                                .foregroundStyle(Typo.warning)
                                .padding(.leading, 178)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    if row.id != rows.last?.id { InsetDivider() }
                }
                if let countIssue {
                    Text(countIssue)
                        .font(Typo.caption)
                        .foregroundStyle(Typo.error)
                        .padding(.horizontal, 12)
                }
                HStack(spacing: 8) {
                    Button {
                        rows.append(TranslationCommandRow(target: store.translationTargetLanguage))
                    } label: {
                        Label("新增指令", systemImage: "plus")
                    }
                    Spacer()
                    Text(status)
                        .font(Typo.caption)
                        .foregroundStyle(.secondary)
                    Button("儲存") { save() }
                        .disabled(!isDirty || hasProblems)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .padding(.top, 4)
        }
        .onAppear { if !loaded { load() } }
        .onChange(of: rows) {
            if loaded, rows != lastLoadedRows {
                status = ""
            }
        }
        .onChange(of: store.generation) {
            guard loaded, !isDirty else { return }
            let raw = store.translationCustomCommands.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw != savedCanonical { load() }
        }
    }

    private static let customTargetTag = "__custom__"

    // MARK: - State helpers

    private var aliasCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for row in rows {
            if let alias = TranslationSupport.normalizedAlias(row.alias) {
                counts[alias, default: 0] += 1
            }
        }
        return counts
    }

    private var hasProblems: Bool {
        countIssue != nil || rows.contains { issue(for: $0) != nil }
    }

    private var countIssue: String? {
        let validCount = rows.filter { TranslationSupport.normalizedAlias($0.alias) != nil }.count
        guard validCount > TranslationSupport.maxCustomCommandCount else { return nil }
        return "最多 \(TranslationSupport.maxCustomCommandCount) 筆自定義指令"
    }

    private func issue(for row: TranslationCommandRow) -> String? {
        let rawAlias = row.alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawAlias.isEmpty { return "別名不可為空" }
        guard let alias = TranslationSupport.normalizedAlias(rawAlias) else {
            return "別名限 1–16 個英文字母"
        }
        if aliasCounts[alias, default: 0] > 1 {
            return "別名「\(alias)」重複"
        }
        guard TranslationSupport.normalizedResolvedTarget(row.target) != nil else {
            return "目標語言代碼無效"
        }
        return nil
    }

    private func overrideNote(for row: TranslationCommandRow) -> String? {
        guard let alias = TranslationSupport.normalizedAlias(row.alias),
              TranslationSupport.commandTarget(for: alias) != nil else { return nil }
        return "會覆蓋內建 ,,TR\(alias)"
    }

    private func curatedCode(for target: String) -> String? {
        TranslationSupport.targets.first { $0.code.caseInsensitiveCompare(target) == .orderedSame }?.code
    }

    private func isCuratedTarget(_ target: String) -> Bool {
        curatedCode(for: target) != nil
    }

    /// 常用語言直接綁 Picker；非清單內（含正在輸入的自訂代碼）綁「自訂語言代碼…」，
    /// 下方另外顯示可編輯的 TextField。
    private func targetSelection(for row: Binding<TranslationCommandRow>) -> Binding<String> {
        Binding(
            get: { curatedCode(for: row.wrappedValue.target) ?? Self.customTargetTag },
            set: { newValue in
                if newValue == Self.customTargetTag {
                    if isCuratedTarget(row.wrappedValue.target) { row.wrappedValue.target = "" }
                } else {
                    row.wrappedValue.target = newValue
                }
            }
        )
    }

    /// 目前列可序列化的 canonical JSON（略過尚未修正的列；有錯誤時儲存已停用）。
    private var currentCanonical: String {
        var commands: [String: String] = [:]
        for row in rows {
            guard let alias = TranslationSupport.normalizedAlias(row.alias),
                  let target = TranslationSupport.normalizedResolvedTarget(row.target) else { continue }
            commands[alias] = target
        }
        return TranslationSupport.encodeCustomCommands(commands)
    }

    private var isDirty: Bool {
        currentCanonical != savedCanonical
    }

    private func load() {
        let raw = store.translationCustomCommands.trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded = TranslationSupport.decodeCustomCommands(raw)
        rows = decoded.commands
            .sorted { $0.key < $1.key }
            .map { TranslationCommandRow(alias: $0.key, target: $0.value) }
        let canonical = TranslationSupport.encodeCustomCommands(decoded.commands)
        // 原值不是 canonical（含格式錯誤、無效條目、非標準排列）時保留原值比較，
        // 讓「儲存」可清掉／修正損壞的設定，而不是卡在不可編輯狀態。
        savedCanonical = raw.isEmpty ? "" : (raw == canonical ? canonical : raw)
        lastLoadedRows = rows
        status = decoded.problems.first ?? ""
        loaded = true
    }

    private func save() {
        guard !hasProblems else { return }
        let canonical = currentCanonical
        store.translationCustomCommands = canonical
        savedCanonical = canonical
        status = rows.isEmpty ? "已清除自定義指令" : "已儲存 \(rows.count) 筆，IM 會自動重讀"
    }
}

struct TranslationCommandRow: Identifiable, Equatable {
    let id: UUID
    var alias: String
    var target: String

    init(id: UUID = UUID(), alias: String = "", target: String = TranslationSupport.defaultTarget) {
        self.id = id
        self.alias = alias
        self.target = target
    }
}
