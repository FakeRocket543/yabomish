import SwiftUI

/// 輸入分頁的「自定義翻譯指令」編輯器。
/// 每列是 `,,TR<別名>` → 目標語言；存成 `translationCustomCommands` JSON 字串，
/// 由 IM 的 InputEngine 在 `,,TR` 分支解析（使用者別名優先於內建別名）。
struct TranslationCommandsSection: View {
    @Bindable var store: PrefsStore

    @State private var rows: [TranslationCommandRow] = []
    @State private var loaded = false
    @State private var savedCanonical = ""
    @State private var status = ""

    var body: some View {
        SettingsSection(
            title: "自定義翻譯指令",
            footnote: "在 ,,TR 後直接接別名使用：例如別名 hk、目標繁體中文 → 打 ,,TRhk + Space 翻譯。別名限 1–16 個英文字母，同名會覆蓋內建 ,,TR 別名；目標語言仍需 macOS 26 以上的系統翻譯與已安裝語言包。存檔後 IM 會自動重讀設定。"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if !rows.isEmpty {
                    HStack(spacing: 8) {
                        Text("別名（,,TR…）")
                            .font(Typo.caption).foregroundStyle(.secondary)
                            .frame(width: 152, alignment: .leading)
                        Text("目標語言")
                            .font(Typo.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                }
                ForEach($rows) { $row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(",,TR")
                                    .font(Typo.bodyMono)
                                    .foregroundStyle(.secondary)
                                TextField("hk", text: $row.alias)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                            }
                            .frame(width: 152, alignment: .leading)
                            Picker("", selection: $row.target) {
                                ForEach(targetOptions(for: row.target), id: \.code) { option in
                                    Text(option.label).tag(option.code)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 190)
                            Button(role: .destructive) {
                                rows.removeAll { $0.id == row.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("刪除自定義翻譯指令")
                            Spacer(minLength: 0)
                        }
                        if let issue = issue(for: row) {
                            Text(issue)
                                .font(Typo.caption)
                                .foregroundStyle(Typo.error)
                        } else if let override = overrideNote(for: row) {
                            Text(override)
                                .font(Typo.caption)
                                .foregroundStyle(Typo.warning)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    if row.id != rows.last?.id { InsetDivider() }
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
            if loaded, status.hasPrefix("已儲存") || status.hasPrefix("已清除") {
                status = ""
            }
        }
    }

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
        rows.contains { issue(for: $0) != nil }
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

    private func targetOptions(for current: String) -> [(code: String, label: String)] {
        var options = TranslationSupport.targets.map { (code: $0.code, label: $0.label) }
        if !current.isEmpty,
           !options.contains(where: { $0.code.caseInsensitiveCompare(current) == .orderedSame }) {
            options.append((code: current, label: "自訂：\(current)"))
        }
        return options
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
        let decoded = TranslationSupport.decodeCustomCommands(store.translationCustomCommands)
        rows = decoded.commands
            .sorted { $0.key < $1.key }
            .map { TranslationCommandRow(alias: $0.key, target: $0.value) }
        savedCanonical = TranslationSupport.encodeCustomCommands(decoded.commands)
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
