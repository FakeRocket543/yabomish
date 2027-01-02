import AppKit
import SwiftUI

/// 本機生成蝦米詞快拼詞碼表：使用 Swift 生成器，讀使用者的 liu.cin 與
/// 自選來源資料夾（本機自動下載路徑或 repo）自動偵測的開放語料；輸出
/// sharedDir/word_quick.tsv（0600）。全程不上傳、不內建、不打包衍生表。
struct WordQuickBuildSheet: View {
    @Bindable var store: PrefsStore
    let onFinished: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var sourceRoot = ""
    @State private var isBuilding = false
    @State private var errorMessage: String?
    @State private var result: WordQuickBuildResult?
    @State private var conflictWarning: String?

    private var sharedDir: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent(store.dataDirName, isDirectory: true).path
    }

    private var cinPath: String { sharedDir + "/liu.cin" }
    private var cinExists: Bool {
        FileManager.default.fileExists(atPath: cinPath)
            && ((try? FileManager.default.attributesOfItem(atPath: cinPath)[.size] as? NSNumber)?.int64Value ?? 0) > 0
    }

    private func find(_ relatives: [String]) -> String? {
        guard !sourceRoot.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let fm = FileManager.default
        for rel in relatives {
            let path = (sourceRoot as NSString).appendingPathComponent(rel)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue { return path }
        }
        return nil
    }

    private var moedictFile: String? {
        find(["dict-revised.json", "moedict.json", "data/dict-revised.json"])
    }
    private var newsFile: String? {
        find(["news_word_freq.tsv", "data/news_word_freq.tsv",
              "word_news/news_word_freq.tsv", "wordquick_sources/news_word_freq.tsv"])
    }
    private var wikiFile: String? {
        find(["wiki_freq.tsv", "wiki_2_3_4_freq.tsv", "wiki_2_3_4_freq.tsv",
              "data/wiki_freq.tsv", "data/wiki_2_3_4_freq.tsv",
              "word_news/wiki_freq.tsv", "wordquick_sources/wiki_freq.tsv"])
    }

    private var anyCorpusEnabled: Bool {
        store.wordQuickUseMoedict || store.wordQuickUseWiki || store.wordQuickUseNews
    }
    private var missingMoedict: Bool { store.wordQuickUseMoedict && moedictFile == nil }
    private var missingNews: Bool { store.wordQuickUseNews && newsFile == nil }
    private var missingWiki: Bool { store.wordQuickUseWiki && wikiFile == nil }

    /// WBMM 專業詞庫檔案：只取專業詞庫頁目前啟用的 domain。
    private var advPaths: [String] {
#if MINIMAL
        return []
#else
        guard store.wordQuickAdvEnabled else { return [] }
        let fm = FileManager.default
        return DomainData.proDomains.filter { store.domainEnabled($0.id) }.compactMap { entry in
            let candidates = PrefsStore.imResourcesCandidates.map { "\($0)/\(entry.file).bin" }
                + [NSHomeDirectory() + "/Library/YabomishIM/\(entry.file).bin"]
            return candidates.first { fm.fileExists(atPath: $0) }
        }
#endif
    }
    /// WBMM 一般詞庫檔案：只取一般詞庫頁目前啟用的 domain。
    private var generalPaths: [String] {
#if MINIMAL
        return []
#else
        guard store.wordQuickGeneralDictEnabled else { return [] }
        let fm = FileManager.default
        return DomainData.generalDomains.filter { store.domainEnabled($0.id) }.compactMap { entry in
            let candidates = PrefsStore.imResourcesCandidates.map { "\($0)/\(entry.file).bin" }
                + [NSHomeDirectory() + "/Library/YabomishIM/\(entry.file).bin"]
            return candidates.first { fm.fileExists(atPath: $0) }
        }
#endif
    }
    private var generalMissing: Bool { store.wordQuickGeneralDictEnabled && generalPaths.isEmpty }

    private var advMissing: Bool { store.wordQuickAdvEnabled && advPaths.isEmpty }

    private var canGenerate: Bool {
        !isBuilding && cinExists
            && (anyCorpusEnabled || !generalPaths.isEmpty || !advPaths.isEmpty)
            && !missingMoedict && !missingNews && !missingWiki && !generalMissing && !advMissing
            && !sourceRoot.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("生成蝦米詞快拼（本機 Swift）").font(.title2).bold()
                    Text("選語料與排列後按生成即可，不需自行匯入；全程在本機處理，不上傳、不內建、不打包散佈衍生詞碼表。")
                        .font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("關閉") { dismiss() }.disabled(isBuilding)
            }
            .padding(20)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsGroupBox {
                        HStack(spacing: 8) {
                            Image(systemName: cinExists ? "checkmark.circle.fill" : "exclamationmark.triangle")
                                .foregroundStyle(cinExists ? Typo.success : Color.orange)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("字表：\(cinPath)").font(Typo.body)
                                Text(cinExists ? "使用你本機的嘸蝦米字表（不複製、不上傳）" : "尚未匯入 liu.cin；請先在輸入頁匯入自己的字表")
                                    .font(Typo.caption).foregroundStyle(cinExists ? Color.secondary : Color.orange)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                    }

                    SettingsSection(title: "來源資料夾（本機自動下載路徑或 repo）",
                                    footnote: "只在本機讀取、不上傳。自動偵測根目錄或 data/、word_news/ 下的：萌典 dict-revised.json（.json.xz 請先解壓）、新聞 news_word_freq.tsv、Wiki wiki_freq.tsv／wiki_2_3_4_freq.tsv。") {
                        HStack(spacing: 8) {
                            TextField("例如 Application Support/…/wordquick_sources 或 repo 路徑", text: $sourceRoot)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                            Button("選擇資料夾⋯") {
                                if let dir = chooseFolder() { sourceRoot = dir }
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        InsetDivider()
                        detectedRow(title: "萌典", enabled: store.wordQuickUseMoedict, found: moedictFile, expected: "dict-revised.json")
                        InsetDivider()
                        detectedRow(title: "新聞", enabled: store.wordQuickUseNews, found: newsFile, expected: "news_word_freq.tsv")
                        InsetDivider()
                        detectedRow(title: "維基", enabled: store.wordQuickUseWiki, found: wikiFile, expected: "wiki_freq.tsv／wiki_2_3_4_freq.tsv")
                    }

                    SettingsGroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 16) {
                                Text("要開啟的語料").font(Typo.body)
                                Toggle("萌典", isOn: $store.wordQuickUseMoedict).toggleStyle(.checkbox)
                                Toggle("維基", isOn: $store.wordQuickUseWiki).toggleStyle(.checkbox)
                                Toggle("新聞", isOn: $store.wordQuickUseNews).toggleStyle(.checkbox)
                                Spacer()
                            }
                            Text("啟動蝦米詞快拼前先決定使用哪些語料；變更後需重新生成詞碼表。")
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        InsetDivider()
                        SegmentedRow("Wiki 詞頻門檻", selection: $store.wordQuickWikiThreshold,
                                     options: [(50, "50 廣"), (100, "100 精簡"), (200, "200 嚴")],
                                     disabledReason: store.wordQuickUseWiki ? nil : "需開啟維基語料")
                    }

                    SettingsGroupBox {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: store.wordQuickGeneralDictEnabled ? "checkmark.circle.fill" : "minus.circle")
                                    .foregroundStyle(store.wordQuickGeneralDictEnabled ? (generalMissing ? Color.orange : Typo.success) : Color.secondary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("一般詞庫（一般詞典）：\(store.wordQuickGeneralDictEnabled ? "已開啟" : "未開啟")")
                                        .font(Typo.body)
                                    if store.wordQuickGeneralDictEnabled {
                                        Text(generalMissing ? "一般詞庫頁尚未啟用任何詞庫，或找不到詞庫檔案；請到「一般詞庫」頁開啟至少一個。"
                                                            : "將納入一般詞庫頁已啟用的 \(generalPaths.count) 個詞典詞彙並優先排序。")
                                            .font(Typo.caption).foregroundStyle(generalMissing ? Color.orange : Color.secondary)
                                    } else {
                                        Text("可在「一般詞庫」頁開啟「詞快拼一般詞庫」。")
                                            .font(Typo.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                    }
                    SettingsGroupBox {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: store.wordQuickAdvEnabled ? "checkmark.circle.fill" : "minus.circle")
                                    .foregroundStyle(store.wordQuickAdvEnabled ? (advMissing ? Color.orange : Typo.success) : Color.secondary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("進階（adv）：\(store.wordQuickAdvEnabled ? "已開啟" : "未開啟")")
                                        .font(Typo.body)
                                    if store.wordQuickAdvEnabled {
                                        Text(advMissing ? "專業詞庫頁尚未啟用任何專業詞庫，或找不到詞庫檔案；請到「專業詞庫」頁開啟至少一個。"
                                                         : "將納入專業詞庫頁已啟用的 \(advPaths.count) 個詞庫詞彙並優先排序。")
                                            .font(Typo.caption).foregroundStyle(advMissing ? Color.orange : Color.secondary)
                                    } else {
                                        Text("可在「專業詞庫」頁開啟「詞快拼 adv」。")
                                            .font(Typo.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                    }

                    SettingsGroupBox {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("生成設定").font(Typo.body).fontWeight(.medium)
                            Text("4字：\(store.wordQuickPattern)（\(store.wordQuickPattern.count)碼）　3字：\(store.wordQuickPattern3)（\(store.wordQuickPattern3.count)碼）　2字：HTHT（4碼）　Wiki：≥\(store.wordQuickWikiThreshold)（\(store.wordQuickWikiThreshold == 50 ? "廣" : store.wordQuickWikiThreshold == 100 ? "精簡" : "嚴")）")
                                .font(Typo.caption).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text("排列取自輸入頁的 4字／3字欄位；2字固定 HTHT。4字可填 HHHHT（5碼）、3字可填 HHHT（4碼）作末字尾碼補碼。")
                                .font(Typo.caption).foregroundStyle(.secondary)
                            Text("輸出：\(sharedDir)/word_quick.tsv（0600，原子替換）；生成後自動通知輸入法重載。")
                                .font(Typo.caption).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                    }

                    if let result {
                        SettingsGroupBox {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("已在本機生成並寫入（不需自行匯入）", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Typo.success).font(Typo.body)
                                Text("\(result.wordCount) 詞／\(result.codeCount) 碼（2字 \(result.words2)、3字 \(result.words3)、4字 \(result.words4)；最大同碼 3字 \(result.max3)、4字 \(result.max4)；\(result.generalTerms) 一般詞庫詞、\(result.advTerms) adv 詞；\(formatBytes(result.fileBytes))）")
                                    .font(Typo.caption).foregroundStyle(.secondary)
                                Text(result.outputPath).font(Typo.caption).foregroundStyle(.secondary)
                                    .textSelection(.enabled).lineLimit(2)
                                if let conflictWarning {
                                    Text(conflictWarning).font(Typo.caption).foregroundStyle(Typo.warning)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                        }
                    }
                    if let errorMessage {
                        Text(errorMessage).font(Typo.caption).foregroundStyle(.red)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
            }

            Divider()
            HStack(spacing: 10) {
                if isBuilding {
                    ProgressView().controlSize(.small)
                    Text("本機生成中（Swift；559k 詞約需數秒）…").font(Typo.caption).foregroundStyle(.secondary)
                } else if !cinExists {
                    Text("需要先有本機 liu.cin").font(Typo.caption).foregroundStyle(.orange)
                } else if !anyCorpusEnabled && generalPaths.isEmpty && advPaths.isEmpty {
                    Text("請至少開啟一種語料（萌典／維基／新聞）或詞庫（一般／專業）").font(Typo.caption).foregroundStyle(.orange)
                } else if missingMoedict || missingNews || missingWiki {
                    Text("已開啟的語料在來源資料夾中找不到，請確認路徑或檔案名稱").font(Typo.caption).foregroundStyle(.orange)
                } else if generalMissing {
                    Text("一般詞庫已開啟，但一般詞庫頁沒有已啟用的詞庫").font(Typo.caption).foregroundStyle(.orange)
                } else if advMissing {
                    Text("adv 已開啟，但專業詞庫頁沒有已啟用的詞庫").font(Typo.caption).foregroundStyle(.orange)
                }
                Spacer()
                Button {
                    generate()
                } label: {
                    Label("生成詞碼表", systemImage: "hammer")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canGenerate)
            }
            .padding(20)
        }
        .frame(width: 740, height: 620)
        .interactiveDismissDisabled(isBuilding)
        .disabled(isBuilding)
        .onAppear { prefillDefaultRoot() }
    }

    private func detectedRow(title: String, enabled: Bool, found: String?, expected: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: !enabled ? "circle" : (found != nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"))
                .foregroundStyle(!enabled ? Color.secondary : (found != nil ? Typo.success : Color.orange))
                .frame(width: 22)
            Text("\(title)語料").font(Typo.body)
            Spacer(minLength: 8)
            Text(!enabled ? "未啟用" : (found != nil ? (found! as NSString).lastPathComponent : "找不到 \(expected)"))
                .font(Typo.caption)
                .foregroundStyle(!enabled ? Color.secondary : (found != nil ? Color.secondary : Color.orange))
                .lineLimit(1).truncationMode(.middle)
                .help(found ?? expected)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }

    private func prefillDefaultRoot() {
        guard sourceRoot.isEmpty else { return }
        let preferred = sharedDir + "/wordquick_sources"
        let fm = FileManager.default
        let candidates = [preferred,
                          NSHomeDirectory() + "/Downloads/yabomish-wordquick-sources",
                          sharedDir]
        for root in candidates {
            let probes = ["dict-revised.json", "news_word_freq.tsv", "wiki_freq.tsv",
                          "data/news_word_freq.tsv", "wordquick_sources/news_word_freq.tsv"]
            if probes.contains(where: { fm.fileExists(atPath: (root as NSString).appendingPathComponent($0)) }) {
                sourceRoot = root
                return
            }
        }
        sourceRoot = preferred
    }

    private func chooseFolder() -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "選擇本機自動下載語料路徑或 repo 資料夾"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    private func generate() {
        guard !isBuilding else { return }
        errorMessage = nil
        result = nil
        conflictWarning = nil
        guard (anyCorpusEnabled || !generalPaths.isEmpty || !advPaths.isEmpty),
              !missingMoedict, !missingNews, !missingWiki, !generalMissing, !advMissing, cinExists else {
            errorMessage = "生成條件不足，請確認字表、語料來源資料夾與至少一種語料或詞庫。"
            return
        }
        let config = WordQuickBuildConfig(
            cinPath: cinPath,
            moedictPath: store.wordQuickUseMoedict ? moedictFile : nil,
            newsPath: store.wordQuickUseNews ? newsFile : nil,
            wikiPath: store.wordQuickUseWiki ? wikiFile : nil,
            lengths: [2, 3, 4],
            pattern4: store.wordQuickPattern,
            pattern3: store.wordQuickPattern3,
            pattern2: "HTHT",
            threshold: store.wordQuickWikiThreshold,
            generalPaths: generalPaths,
            advPaths: advPaths)
        let outPath = sharedDir + "/word_quick.tsv"
        isBuilding = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let built = try WordQuickGenerator.generate(config: config, outputPath: outPath)
                DispatchQueue.main.async {
                    isBuilding = false
                    result = built
                    let conflicts = ShortcutWordQuickConflicts.conflicts(
                        shortcutCodes: ShortcutFileStore.loadShortcuts().map(\.code),
                        wordQuickPath: outPath)
                    conflictWarning = conflicts.isEmpty ? nil : "注意：以下既有快捷碼與新詞快拼同碼（快捷碼優先、不阻擋）：\(conflicts.joined(separator: "、"))"
                    DistributedNotificationCenter.default().post(
                        name: Notification.Name("com.yabomish.reloadTables"), object: nil)
                    onFinished()
                }
            } catch {
                DispatchQueue.main.async {
                    isBuilding = false
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    private func formatBytes(_ n: Int64) -> String {
        if n >= 1_048_576 { return String(format: "%.1f MB", Double(n) / 1_048_576.0) }
        if n >= 1024 { return String(format: "%.0f KB", Double(n) / 1024.0) }
        return "\(n) 位元組"
    }
}
