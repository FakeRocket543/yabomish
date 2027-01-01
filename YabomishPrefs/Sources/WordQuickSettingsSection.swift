import SwiftUI

/// 蝦米詞快拼（實驗）設定區塊：狀態、詞碼表匯入與 alert 由本區塊自行持有。
struct WordQuickSettingsSection: View {
    @Bindable var store: PrefsStore
    @State private var importResult: ImportResult?
    @State private var wordQuickImported = false
    @State private var wordQuickSize: Int64 = 0
    @State private var wordQuickHeaderPattern: String?
    @State private var wordQuickHeaderPattern3: String?
    @State private var wordQuickHeaderSources: String?
    @State private var wordQuickHeaderWikiThreshold: Int?
    @State private var wordQuickHeaderAdv: Int?
    @State private var wordQuickSummary = ""
    @State private var wordQuickPatternDraft = WordQuickPattern.defaultPattern
    @State private var wordQuickPattern3Draft = WordQuickPattern.defaultPattern3
    @State private var wordQuickPatternError: String?
    @State private var wordQuickPattern3Error: String?
    @State private var showWordQuickBuild = false

    var body: some View {
        SettingsSection(title: "蝦米詞快拼（實驗）",
                        footnote: "詞快拼＝以 3 或 4 碼輸入詞；蝦米詞快拼＝以本機嘸蝦米字表為基礎（倉頡字表基礎者稱倉頡詞快拼，尚未實作，可直接匯入生成結果）。2／3／4 字詞合併同一張表：4字預設 HHHH（4碼，每字首碼；可選補碼 HHHHT 5碼）、3字預設 HHH（3碼，每字首碼；可選補碼 HHHT 4碼）、2字固定 HTHT（4碼，每字首碼＋尾碼）；H＝首碼、T＝尾碼。同碼候選全部保留；Space 選第1、v/r/s/f 選第2–5、候選窗可選第6以後。詞碼表由本機 Swift「生成詞碼表…」讀取本機 liu.cin 與自選開放詞頻即時生成（不上傳、不內建、不打包），或工具產生後匯入。3／4字排列可自填 H/T（補碼多一碼、末碼套用末字 H/T）；量測與限制見 docs/audits/20270101-word-quickinput-poc.md。") {
            HStack(spacing: 16) {
                Text("語料來源").font(Typo.body)
                Toggle("萌典", isOn: $store.wordQuickUseMoedict).toggleStyle(.checkbox)
                Toggle("維基", isOn: $store.wordQuickUseWiki).toggleStyle(.checkbox)
                Toggle("新聞", isOn: $store.wordQuickUseNews).toggleStyle(.checkbox)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()
            SegmentedRow("Wiki 詞頻門檻", selection: $store.wordQuickWikiThreshold,
                         options: [(50, "50 廣"), (100, "100 精簡"), (200, "200 嚴")],
                         disabledReason: store.wordQuickUseWiki ? nil : "需開啟維基語料")
            InsetDivider()
            ToggleRow(label: "啟用蝦米詞快拼", icon: "text.word.spacing",
                      desc: "2／3／4 字詞查詢；一般嘸蝦米單字仍照常輸入（混合模式）",
                      disabledReason: anyCorpusEnabled ? nil : "至少開啟一種語料（萌典／維基／新聞）或詞庫（一般／專業）",
                      on: $store.wordQuickEnabled)
            if store.wordQuickEnabled && !wordQuickImported {
                Text("已啟用但尚未匯入詞碼表，目前不會生效。")
                    .font(Typo.caption).foregroundStyle(.orange)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }
            if store.wordQuickEnabled && (store.panelPosition != "cursor" || store.cursorHorizontal) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "cursorarrow.click")
                        .foregroundStyle(Typo.accent)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("預設排列下詞快拼候選較多（3字最多 227、2字 47、4字 100；3字 top-5 僅 91.5%）；可改用補碼（4字 HHHHT／3字 HHHT）降低撞碼。建議使用「候選窗 → 游標跟隨」＋直排，避免視線往返與遮擋。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                        Button("改用游標跟隨（直排）") {
                            store.panelPosition = "cursor"
                            store.cursorHorizontal = false
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            InsetDivider()
            HStack(spacing: 8) {
                Image(systemName: wordQuickImported ? "checkmark.circle.fill" : "exclamationmark.triangle")
                    .foregroundStyle(wordQuickImported ? Typo.success : .secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(wordQuickImported ? "本機詞碼表 word_quick.tsv（\(PrefsFileImporter.formatBytes(wordQuickSize))）" : "尚未生成詞碼表")
                        .font(Typo.body)
                    if wordQuickImported && !wordQuickSummary.isEmpty {
                        Text(wordQuickSummary)
                            .font(Typo.caption).foregroundStyle(.secondary)
                    } else if !wordQuickImported {
                        Text("按「生成詞碼表…」依所選語料與排列本機生成，或匯入外部 .tsv（如倉頡詞快拼結果）")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    chooseWordQuickTable()
                } label: {
                    Label("匯入詞碼表⋯", systemImage: "folder.badge.plus")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()
            HStack(spacing: 8) {
                Image(systemName: "hammer")
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("本機生成詞碼表（Swift）").font(Typo.body)
                    Text("讀本機 liu.cin＋自選開放詞頻；依目前排列即時生成，全程不上傳、不內建、不打包衍生表")
                        .font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("生成詞碼表…") { showWordQuickBuild = true }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            InsetDivider()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "character.textbox")
                    .font(.system(size: 15))
                    .foregroundStyle(Typo.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 5) {
                    if headerConfigStale {
                        Text("語料／Wiki 門檻／adv 設定與目前詞碼表不同，請重新生成詞碼表。")
                            .font(Typo.caption).foregroundStyle(.orange)
                    }
                    HStack(spacing: 6) {
                        Text("4字排列").font(Typo.body)
                        TextField("HHHH", text: $wordQuickPatternDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                            .frame(width: 64)
                            .onSubmit { commitWordQuickPattern() }
                        Text("3字排列").font(Typo.body)
                        TextField("HHH", text: $wordQuickPattern3Draft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                            .frame(width: 56)
                            .onSubmit { commitWordQuickPattern3() }
                        Text("H＝首碼、T＝尾碼").font(Typo.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Text("快速帶入：").font(Typo.caption).foregroundStyle(.secondary)
                        Button("4字 HHHH") { setWordQuickPatternPreset("HHHH") }
                            .buttonStyle(.link).font(Typo.caption)
                        Button("4字補碼 HHHHT") { setWordQuickPatternPreset("HHHHT") }
                            .buttonStyle(.link).font(Typo.caption)
                        Button("3字 HHH") { setWordQuickPatternPreset3("HHH") }
                            .buttonStyle(.link).font(Typo.caption)
                        Button("3字補碼 HHHT") { setWordQuickPatternPreset3("HHHT") }
                            .buttonStyle(.link).font(Typo.caption)
                    }
                    if let error = wordQuickPatternError ?? wordQuickPattern3Error {
                        Text(error).font(Typo.caption).foregroundStyle(.red)
                    } else if let header = wordQuickHeaderPattern, header != store.wordQuickPattern {
                        Text("目前詞碼表標頭為 4字 \(header)、3字 \(wordQuickHeaderPattern3 ?? "HHH")；請確認排列一致或重新產生對應的表。")
                            .font(Typo.caption).foregroundStyle(.orange)
                    } else if let header3 = wordQuickHeaderPattern3, header3 != store.wordQuickPattern3 {
                        Text("目前詞碼表標頭為 3字 \(header3)；請確認排列一致或重新產生對應的表。")
                            .font(Typo.caption).foregroundStyle(.orange)
                    } else {
                        Text("預設 4字 HHHH、3字 HHH（每字首碼）；補碼例：4字 HHHHT（5碼）、3字 HHHT（4碼，末字尾碼）；2字固定 HTHT。搭配 --pattern／--pattern3 或本機生成。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .onAppear {
            refreshWordQuickState()
            wordQuickPatternDraft = store.wordQuickPattern
            wordQuickPattern3Draft = store.wordQuickPattern3
        }
        .onChange(of: store.generation) { _, _ in refreshWordQuickState() }
        .onChange(of: store.wordQuickPattern) { _, newValue in
            if wordQuickPatternDraft != newValue {
                wordQuickPatternDraft = newValue
                wordQuickPatternError = nil
            }
        }
        .onChange(of: store.wordQuickPattern3) { _, newValue in
            if wordQuickPattern3Draft != newValue {
                wordQuickPattern3Draft = newValue
                wordQuickPattern3Error = nil
            }
        }
        .onChange(of: wordQuickPatternDraft) { _, newValue in
            let upper = newValue.uppercased()
            if upper != newValue {
                wordQuickPatternDraft = upper
                return
            }
            if WordQuickPattern.isValidForWord(newValue, wordLength: 4) {
                wordQuickPatternError = nil
                if store.wordQuickPattern != newValue { store.wordQuickPattern = newValue }
            } else {
                wordQuickPatternError = "4字排列需為 4 或 5 個 H／T（例：HHHH 或 HHHHT）"
            }
        }
        .onChange(of: wordQuickPattern3Draft) { _, newValue in
            let upper = newValue.uppercased()
            if upper != newValue {
                wordQuickPattern3Draft = upper
                return
            }
            if WordQuickPattern.isValidForWord(newValue, wordLength: 3) {
                wordQuickPattern3Error = nil
                if store.wordQuickPattern3 != newValue { store.wordQuickPattern3 = newValue }
            } else {
                wordQuickPattern3Error = "3字排列需為 3 或 4 個 H／T（例：HHH 或 HHHT）"
            }
        }
        .sheet(isPresented: $showWordQuickBuild) {
            WordQuickBuildSheet(store: store) { refreshWordQuickState() }
        }
        .alert(importAlertTitle,
               isPresented: Binding(
                   get: { importResult != nil },
                   set: { if !$0 { importResult = nil } }
               )) {
            Button("好") { importResult = nil }
        } message: {
            Text(importResult?.message ?? "")
        }
    }

    // MARK: - 蝦米詞快拼狀態

    private var importAlertTitle: String {
        guard let result = importResult else { return "" }
        guard result.success else { return "匯入失敗" }
        return result.title.isEmpty ? "字表匯入成功" : result.title
    }

    private var sharedDir: String {
        PrefsFileImporter.sharedDir(dataDirName: store.dataDirName)
    }

    private func refreshWordQuickState() {
        let path = sharedDir + "/word_quick.tsv"
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        let exists = FileManager.default.fileExists(atPath: path) && size > 0
        wordQuickImported = exists
        wordQuickSize = size
        guard exists else {
            wordQuickHeaderPattern = nil
            wordQuickHeaderPattern3 = nil
            wordQuickHeaderSources = nil
            wordQuickHeaderWikiThreshold = nil
            wordQuickHeaderAdv = nil
            wordQuickSummary = ""
            return
        }
        let header = wordQuickHeader(at: path)
        wordQuickHeaderPattern = header.pattern
        wordQuickHeaderPattern3 = header.pattern3
        wordQuickHeaderSources = header.sources
        wordQuickHeaderWikiThreshold = header.wikiThreshold
        wordQuickHeaderAdv = header.adv
        var parts: [String] = []
        if let pattern = header.pattern { parts.append("4字 \(pattern)") }
        if let pattern3 = header.pattern3 { parts.append("3字 \(pattern3)") }
        if let pattern2 = header.pattern2 { parts.append("2字 \(pattern2)") }
        if let sources = header.sources {
            let names = sources.split(separator: ",").map { s -> String in
                switch String(s) { case "moedict": return "萌典"; case "wiki": return "維基"; case "news": return "新聞"; default: return String(s) }
            }
            parts.append("語料 " + (names.isEmpty ? "無" : names.joined(separator: "／")))
        }
        if let threshold = header.wikiThreshold { parts.append("Wiki≥\(threshold)") }
        if header.adv == 1 { parts.append("adv") }
        if let words = header.words { parts.append("\(words) 詞") }
        if let codes = header.codes { parts.append("\(codes) 碼") }
        wordQuickSummary = parts.joined(separator: "・")
    }

    private var anyCorpusEnabled: Bool {
        store.wordQuickUseMoedict || store.wordQuickUseWiki || store.wordQuickUseNews
            || store.wordQuickGeneralDictEnabled || store.wordQuickAdvEnabled
    }
    private var currentSourcesToken: String {
        var parts: [String] = []
        if store.wordQuickUseMoedict { parts.append("moedict") }
        if store.wordQuickUseNews { parts.append("news") }
        if store.wordQuickUseWiki { parts.append("wiki") }
        return parts.joined(separator: ",")
    }
    private var headerConfigStale: Bool {
        guard wordQuickImported else { return false }
        if let s = wordQuickHeaderSources, s != currentSourcesToken { return true }
        if let t = wordQuickHeaderWikiThreshold, t != store.wordQuickWikiThreshold { return true }
        if let a = wordQuickHeaderAdv, (a == 1) != store.wordQuickAdvEnabled { return true }
        return false
    }

    /// 讀取產生器寫在 TSV 開頭的中繼資料。
    private func wordQuickHeader(at path: String) -> (pattern: String?, pattern3: String?, pattern2: String?, sources: String?, wikiThreshold: Int?, adv: Int?, words: Int?, codes: Int?) {
        guard let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)),
              let data = try? fh.read(upToCount: 8192) else { return (nil, nil, nil, nil, nil, nil, nil, nil) }
        try? fh.close()
        var pattern: String?
        var pattern3: String?
        var pattern2: String?
        var sources: String?
        var wikiThreshold: Int?
        var adv: Int?
        var words: Int?
        var codes: Int?
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n") where line.hasPrefix("#") {
            for tokenSub in line.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                let token = String(tokenSub)
                if token.hasPrefix("pattern=") {
                    let p = String(token.dropFirst(8)).uppercased()
                    if WordQuickPattern.isValidForWord(p, wordLength: 4) { pattern = p }
                } else if token.hasPrefix("pattern3=") {
                    let p = String(token.dropFirst(9)).uppercased()
                    if WordQuickPattern.isValidForWord(p, wordLength: 3) { pattern3 = p }
                } else if token.hasPrefix("pattern2=") {
                    let p = String(token.dropFirst(9)).uppercased()
                    if WordQuickPattern.isValid(p, length: 4) { pattern2 = p }
                } else if token.hasPrefix("sources=") {
                    sources = String(token.dropFirst(8))
                } else if token.hasPrefix("wiki_threshold=") {
                    wikiThreshold = Int(token.dropFirst(15))
                } else if token.hasPrefix("adv=") {
                    adv = Int(token.dropFirst(4))
                } else if token.hasPrefix("words=") {
                    words = Int(token.dropFirst(6))
                } else if token.hasPrefix("codes=") {
                    codes = Int(token.dropFirst(6))
                }
            }
        }
        return (pattern, pattern3, pattern2, sources, wikiThreshold, adv, words, codes)
    }

    private func commitWordQuickPattern() {
        let candidate = wordQuickPatternDraft.uppercased()
        guard WordQuickPattern.isValidForWord(candidate, wordLength: 4) else {
            wordQuickPatternError = "4字排列需為 4 或 5 個 H／T（例：HHHH 或 HHHHT）"
            return
        }
        wordQuickPatternDraft = candidate
        wordQuickPatternError = nil
        if store.wordQuickPattern != candidate { store.wordQuickPattern = candidate }
    }

    private func setWordQuickPatternPreset(_ pattern: String) {
        wordQuickPatternDraft = pattern
        commitWordQuickPattern()
    }

    private func setWordQuickPatternPreset3(_ pattern: String) {
        wordQuickPattern3Draft = pattern
        commitWordQuickPattern3()
    }

    private func commitWordQuickPattern3() {
        let candidate = wordQuickPattern3Draft.uppercased()
        guard WordQuickPattern.isValidForWord(candidate, wordLength: 3) else {
            wordQuickPattern3Error = "3字排列需為 3 或 4 個 H／T（例：HHH 或 HHHT）"
            return
        }
        wordQuickPattern3Draft = candidate
        wordQuickPattern3Error = nil
        if store.wordQuickPattern3 != candidate { store.wordQuickPattern3 = candidate }
    }

    private func chooseWordQuickTable() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .data]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "選擇蝦米詞快拼詞碼表（.tsv）"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importWordQuickTable(from: url)
    }

    private func importWordQuickTable(from src: URL) {
        let ext = src.pathExtension.lowercased()
        guard ext == "tsv" || ext == "txt" else {
            importResult = ImportResult(success: false,
                                        message: "不支援的檔案類型「.\(src.pathExtension)」。\n請選擇 .tsv 詞碼表。")
            return
        }
        let srcSize = (try? FileManager.default.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard srcSize > 0 else {
            importResult = ImportResult(success: false, message: "檔案是空的：\(src.lastPathComponent)")
            return
        }
        guard let table = WordQuickTable(contentsOf: src.path), !table.isEmpty else {
            importResult = ImportResult(success: false,
                                        message: "這不是有效的蝦米詞快拼詞碼表（需為 3、4 或 5 字母 code＋2／3／4 字詞，UTF-8、≤64MB、≤1,000,000 行）：\n\(src.lastPathComponent)")
            return
        }
        let header = wordQuickHeader(at: src.path)
        let headerPattern = header.pattern
        let headerPattern3 = header.pattern3
        let dest = sharedDir + "/word_quick.tsv"
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: sharedDir, withIntermediateDirectories: true)
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sharedDir)
            let tmp = dest + ".tmp-\(UUID().uuidString.prefix(8))"
            defer { try? fm.removeItem(atPath: tmp) }
            try fm.copyItem(atPath: src.path, toPath: tmp)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
            if fm.fileExists(atPath: dest) {
                _ = try fm.replaceItemAt(URL(fileURLWithPath: dest), withItemAt: URL(fileURLWithPath: tmp))
            } else {
                try fm.moveItem(atPath: tmp, toPath: dest)
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest)
            if let headerPattern {
                store.wordQuickPattern = headerPattern
                wordQuickPatternDraft = headerPattern
                wordQuickPatternError = nil
            }
            if let headerPattern3 {
                store.wordQuickPattern3 = headerPattern3
                wordQuickPattern3Draft = headerPattern3
                wordQuickPattern3Error = nil
            }
            DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
            refreshWordQuickState()
            let headerNote = [headerPattern.map { "4字 \($0)" }, headerPattern3.map { "3字 \($0)" }, header.pattern2.map { "2字 \($0)" }]
                .compactMap { $0 }.joined(separator: "、")
            importResult = ImportResult(success: true, title: "詞碼表匯入成功",
                                        message: "已匯入 \(src.lastPathComponent)（\(table.wordCount) 詞／\(table.codeCount) 碼）→\n\(dest)\n輸入法已收到重載通知。\(headerNote.isEmpty ? "" : "\n表頭排列：\(headerNote)")")
        } catch {
            importResult = ImportResult(success: false, message: error.localizedDescription)
        }
    }
}
