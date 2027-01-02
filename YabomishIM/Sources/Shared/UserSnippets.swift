import Foundation

#if !MINIMAL
/// Plugin-style text snippets: short codes expand to long text.
/// Loads from five sources (later override earlier):
/// 1. Default bundle snippets in Resources/Plugins/
/// 2. Plugin folders in ~/Library/Application Support/Yabomish/Plugins/
/// 3. commands.json entries of type "text" (cross-platform sync contract)
/// 4. user_snippets.json in the shared directory
/// 5. user_shortcuts.txt——prefs 快捷碼頁的寫入目標,最高優先。
///    （架構漂移修復:IM 曾完全不讀此檔,prefs 寫入的快捷碼無處消費）
final class UserSnippets {
    static let shared = UserSnippets()
    private var snippets: [String: String] = [:]
    private var sourceByCode: [String: CandidateSnippetSource] = [:]

    private init() { reload() }

    /// Deterministic test/fixture loader. Entries are applied in order, so later
    /// entries override earlier ones (matching `reload()` source precedence).
    init(fixedSnippets: [(code: String, text: String, source: CandidateSnippetSource)]) {
        for entry in fixedSnippets {
            snippets[entry.code] = entry.text
            sourceByCode[entry.code] = entry.source
        }
    }

    /// Look up the full expansion for a snippet code.
    func expansion(for code: String) -> String? {
        snippets[code]
    }

    /// Return true if `code` is a prefix of any *longer* known snippet.
    /// This is used by the engine to decide whether to keep accepting keystrokes
    /// past the normal CIN maxCodeLength while the user is typing a long snippet.
    func hasPrefix(_ code: String) -> Bool {
        snippets.keys.contains { $0.count > code.count && $0.hasPrefix(code) }
    }

    /// Return a display label for the candidate panel.
    func display(for code: String) -> String? {
        guard let expansion = snippets[code] else { return nil }
        if expansion.count <= 32 { return "📝 \(expansion)" }
        let prefix = expansion.prefix(29)
        return "📝 \(prefix)..."
    }

    /// Provenance of the winning expansion for `code` (Tier 1 vs Tier 2).
    func source(for code: String) -> CandidateSnippetSource? {
        sourceByCode[code]
    }

    /// Reload all snippet sources.
    func reload() {
        var merged: [String: String] = [:]
        var mergedSources: [String: CandidateSnippetSource] = [:]

        func absorb(_ dict: [String: String], _ source: CandidateSnippetSource) {
            for (code, text) in dict {
                merged[code] = text
                mergedSources[code] = source
            }
        }

        absorb(defaultSnippets(), .builtin)
        absorb(pluginSnippets(), .plugin)
        absorb(commandSnippets(), .command)
        absorb(userSnippets(), .userSnippet)
        absorb(shortcutFileSnippets(), .userShortcut)

        snippets = merged
        sourceByCode = mergedSources
    }

    // MARK: - Sources

    private func userSnippetsPath() -> String {
        AppConstants.sharedDir + "/user_snippets.json"
    }

    private func pluginsDirectory() -> String {
        AppConstants.sharedDir + "/Plugins"
    }

    /// 1. Built-in default snippets shipped with the app bundle.
    ///    - Resources/Plugins/bosh-snippets.json (legacy)
    ///    - Resources/Plugins/<name>/snippets.json (new plugin bundles)
    private func defaultSnippets() -> [String: String] {
        var merged: [String: String] = [:]

        // Legacy single-file default snippets
        if let url = Bundle.main.url(forResource: "bosh-snippets", withExtension: "json", subdirectory: "Plugins"),
           let data = try? Data(contentsOf: url),
           let dict = decodeSnippets(data) {
            for (code, text) in dict { merged[code] = text }
        }

        // New plugin bundles: Plugins/<name>/snippets.json
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL,
           let entries = try? fm.contentsOfDirectory(at: resourceURL.appendingPathComponent("Plugins"), includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            for dir in entries where dir.hasDirectoryPath {
                let file = dir.appendingPathComponent("snippets.json")
                guard let data = try? Data(contentsOf: file),
                      let dict = decodeSnippets(data) else { continue }
                for (code, text) in dict { merged[code] = text }
            }
        }

        return merged
    }

    /// 2. Plugin folders: Plugins/<name>/snippets.json
    private func pluginSnippets() -> [String: String] {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: pluginsDirectory())
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else { return [:] }

        var merged: [String: String] = [:]
        for dir in entries where dir.hasDirectoryPath {
            let file = dir.appendingPathComponent("snippets.json")
            guard let data = try? Data(contentsOf: file),
                  let dict = decodeSnippets(data)
            else { continue }
            for (code, text) in dict {
                merged[code] = text
            }
        }
        return merged
    }

    /// 3. commands.json text entries (already synced cross-platform).
    private func commandSnippets() -> [String: String] {
        let path = AppConstants.sharedDir + "/commands.json"
        guard let data = FileManager.default.contents(atPath: path) else { return [:] }
        // 與 CommaCommandRunner 共用逐條解碼：單一壞條目不影響其他 snippet
        let commands = CommaCommandRunner.decodeCommands(data).commands
        return commands.compactMapValues { $0.type == "text" ? $0.text : nil }
    }

    /// 4. User's own snippets file.
    private func userSnippets() -> [String: String] {
        let path = userSnippetsPath()
        guard let data = FileManager.default.contents(atPath: path) else { return [:] }
        return decodeSnippets(data) ?? [:]
    }

    /// 5. prefs 快捷碼頁管理的 user_shortcuts.txt(tab 分隔,# 開頭註解行)。
    ///    文件承諾的工作流:手編此檔+輸入法 ,,RL 重載——此源即該承諾的兌現端。
    private func shortcutFileSnippets() -> [String: String] {
        let path = AppConstants.sharedDir + "/tables/user_shortcuts.txt"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let s = String(line)
            if s.hasPrefix("#") { continue }
            // 只在第一個 tab 切:內容本身可含 tab;無 tab 的行不是有效條目
            guard let tab = s.firstIndex(of: "\t") else { continue }
            let code = String(s[s.startIndex..<tab]).trimmingCharacters(in: .whitespaces)
            let content = String(s[s.index(after: tab)...])
            guard !code.isEmpty, !content.isEmpty else { continue }
            result[code] = content
        }
        return result
    }

    private func decodeSnippets(_ data: Data) -> [String: String]? {
        try? JSONDecoder().decode([String: String].self, from: data)
    }
}

extension UserSnippets: CandidateSnippetProviding {}
#endif
