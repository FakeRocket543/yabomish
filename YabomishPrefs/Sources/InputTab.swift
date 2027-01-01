import SwiftUI


private struct InputOption: Identifiable {
    let id: String
    let label: String
    let icon: String
    let desc: String
}

private let inputOptions: [InputOption] = {
    var options: [InputOption] = [
        .init(id: "autoCommit",           label: "自動送字",  icon: "arrow.right.circle",    desc: "滿碼自動送出"),
        .init(id: "showCodeHint",         label: "拆碼提示",  icon: "eye",                   desc: "送字後顯示碼"),
        .init(id: "proofreadEnabled",    label: "輸入校訂提示", icon: "checkmark.seal",      desc: "送字後提示重複字詞或詞庫查無此詞（本機、不改字）"),
    ]
    #if !MINIMAL
    options += [
        .init(id: "homophoneMultiReading",label: "同音多讀",  icon: "speaker.wave.2",        desc: "含罕見讀音"),
        .init(id: "homophoneAutoExit",    label: "同音字選後自動退出", icon: "arrow.turn.up.left",  desc: "選字後退出模式"),
    ]
    #endif
    options += [
        .init(id: "fuzzyMatch",           label: "鄰鍵容錯",  icon: "magnifyingglass",       desc: "打錯相鄰鍵時自動容錯修正"),
        .init(id: "punctuationPairing",   label: "標點配對",  icon: "quote.opening",         desc: "打「自動補「」"),
    ]
    return options
}()

struct InputTab: View {
    @Bindable var store: PrefsStore
    @State private var importResult: ImportResult?
    @State private var cinImported = false
    @State private var cinSize: Int64 = 0
    @State private var showImportForm = false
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

    /// 匯入結果回饋（成功／失敗共用同一個 alert）
    struct ImportResult: Identifiable {
        let id = UUID()
        let success: Bool
        let title: String
        let message: String

        init(success: Bool, title: String = "", message: String) {
            self.success = success
            self.title = title
            self.message = message
        }
    }

    var body: some View {
        let _ = store.generation   // IM 選單／,,SG 等外部偏好變更時重繪
        SettingsPage {
                // CIN import — 已匯入時塌成一行狀態列
                if cinImported && !showImportForm {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Typo.success)
                        Text("已匯入 liu.cin（\(formatBytes(cinSize))）").font(Typo.body)
                        Spacer()
                        Button("重新匯入⋯") { showImportForm = true }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Typo.cardOff))
                } else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("嘸蝦米字表（liu.cin）", systemImage: "doc.badge.arrow.up").font(Typo.h2)
                        Text("Yabomish 需要嘸蝦米的 .cin 字表檔才能運作。如果你有購買嘸蝦米輸入法，請從安裝目錄中找到 liu.cin，點擊下方按鈕匯入。字表僅在本機編譯使用，不會上傳。")
                            .font(Typo.body).foregroundStyle(.secondary)
                        HStack {
                            Button {
                                // FIX: .cin is not a system-recognized UTType.
                                // Using UTType(filenameExtension: "cin") caused .cin files
                                // to appear grayed-out / unselectable in NSOpenPanel.
                                // Solution: use broad types [.plainText, .data] + allowsOtherFileTypes.
                                NSApp.activate(ignoringOtherApps: true)
                                let panel = NSOpenPanel()
                                panel.allowedContentTypes = [.plainText, .data]
                                panel.allowsOtherFileTypes = true
                                panel.message = "選擇嘸蝦米字表（.cin）或擴充表（.txt）"
                                guard panel.runModal() == .OK, let url = panel.url else { return }
                                importTable(from: url)
                            } label: {
                                Label("匯入字表⋯", systemImage: "folder.badge.plus")
                            }
                            Spacer()
                        }
                    }
                    .padding(4)
                }
                }

                SettingsSection(title: "輸入功能") {
                    ForEach(Array(inputOptions.enumerated()), id: \.element.id) { i, opt in
                        if i > 0 { InsetDivider() }
                        ToggleRow(label: opt.label, icon: opt.icon, desc: opt.desc,
                                  on: binding(for: opt.id))
                    }
                }

                // ── 蝦米詞快拼（實驗）：2／3／4 字詞 ──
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
                            Text(wordQuickImported ? "本機詞碼表 word_quick.tsv（\(formatBytes(wordQuickSize))）" : "尚未生成詞碼表")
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

                // ── Shift+數字鍵輸出 ──（nano 也支援，故不編譯期剔除）
                SettingsSection(title: "Shift＋數字鍵（候選顯示時）",
                                footnote: "候選字／聯想顯示中，按住 Shift 再按數字列的輸出。閒置狀態恆為符號；組字中 Shift+8 萬用碼不受影響。") {
                    ChoiceRow(label: "符號 !@#$%", icon: "exclamationmark",
                              desc: "全系統慣例（預設）",
                              selected: store.shiftDigitOutput == "symbol") { store.shiftDigitOutput = "symbol" }
                    InsetDivider()
                    ChoiceRow(label: "數字 12345", icon: "number",
                              desc: "候選顯示時快速輸入數字",
                              selected: store.shiftDigitOutput == "digit") { store.shiftDigitOutput = "digit" }
                }

                // ── 固定排序 ──
                DisclosureGroup {
                    PinnedOrderSection()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("固定同碼字排序").font(.system(size: 15, weight: .semibold))
                        Text("指定某碼的候選字固定順序，不受學習排序影響。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                }

                // ── 查字歷史（僅 full/stable；注音／同音／拼音反查在 MINIMAL 編譯期剔除）──
                #if !MINIMAL
                DisclosureGroup {
                    LookupHistorySection()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("查字歷史").font(.system(size: 15, weight: .semibold))
                        Text("反查模式（注音／同音／拼音）選字送出的自動記錄——就是「不會拆碼的字」清單，可匯出複習。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                #endif

        }
        .onAppear {
            refreshCinState()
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

    // MARK: - CIN 狀態

    private var importAlertTitle: String {
        guard let result = importResult else { return "" }
        guard result.success else { return "匯入失敗" }
        return result.title.isEmpty ? "字表匯入成功" : result.title
    }

    /// 檢查 sharedDir/liu.cin 是否存在且非空；成功匯入後同步更新
    private func refreshCinState() {
        let path = sharedDir + "/liu.cin"
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        cinImported = size > 0
        cinSize = size
        if cinImported { showImportForm = false }
    }

    // MARK: - 蝦米詞快拼狀態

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

    private func formatBytes(_ n: Int64) -> String {
        if n >= 1_048_576 { return String(format: "%.1f MB", Double(n) / 1_048_576.0) }
        if n >= 1024 { return String(format: "%.0f KB", Double(n) / 1024.0) }
        return "\(n) 位元組"
    }

    /// 匯入字表／擴充表：寫入輸入法實際讀取的正規路徑（與 AppConstants.sharedDir 一致）：
    /// 主表固定為 ~/Library/Application Support/Yabomish/liu.cin（IM 只認這個檔名），
    /// 擴充表放入 tables/ 保留原檔名（CINTable.loadExtras 逐一把 *.txt 疊加上去）。
    private func importTable(from url: URL) {
        switch url.pathExtension.lowercased() {
        case "cin":
            importFile(from: url, to: sharedDir + "/liu.cin", clearCompiledCache: true)
        case "txt":
            importFile(from: url, to: sharedDir + "/tables/" + url.lastPathComponent, clearCompiledCache: false)
        default:
            importResult = ImportResult(success: false,
                                        message: "不支援的檔案類型「.\(url.pathExtension)」。\n請選擇 .cin 主字表或 .txt 擴充表。")
        }
    }

    private func importFile(from src: URL, to dest: String, clearCompiledCache: Bool) {
        let fm = FileManager.default
        do {
            // 來源驗證：存在且非空
            let srcSize = (try fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard srcSize > 0 else {
                importResult = ImportResult(success: false, message: "檔案是空的：\(src.lastPathComponent)")
                return
            }
            // .cin 內容嗅探：正規 .cin 必含 %chardef 段（只讀前 64KB）
            if clearCompiledCache {
                let head: String = {
                    guard let fh = try? FileHandle(forReadingFrom: src),
                          let data = try? fh.read(upToCount: 65536) else { return "" }
                    try? fh.close()
                    return String(decoding: data, as: UTF8.self)
                }()
                guard head.contains("%chardef") else {
                    importResult = ImportResult(success: false,
                                                message: "這不像正規 .cin 字表（找不到 %chardef 段）：\n\(src.lastPathComponent)")
                    return
                }
            }
            try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent,
                                   withIntermediateDirectories: true)
            // 原子替換：先拷到同目錄暫存檔再取代，失敗不會弄丟舊表
            let tmp = dest + ".tmp-\(UUID().uuidString.prefix(8))"
            defer { try? fm.removeItem(atPath: tmp) }  // 成功時已搬走，此為失敗殘留清理
            try fm.copyItem(atPath: src.path, toPath: tmp)
            let destURL = URL(fileURLWithPath: dest)
            if fm.fileExists(atPath: dest) {
                _ = try fm.replaceItemAt(destURL, withItemAt: URL(fileURLWithPath: tmp))
            } else {
                try fm.moveItem(atPath: tmp, toPath: dest)
            }
            // 清除輸入法真正的編譯快取（liu.bin）；reload 端另有 mtime 檢查雙保險
            if clearCompiledCache { try? fm.removeItem(atPath: sharedDir + "/liu.bin") }
            // 目的地驗證：存在且非空
            let destSize = (try? fm.attributesOfItem(atPath: dest)[.size] as? NSNumber)?.int64Value ?? 0
            guard fm.fileExists(atPath: dest), destSize > 0 else {
                importResult = ImportResult(success: false, message: "複製後驗證失敗：\n\(dest)")
                return
            }
            // 通知輸入法即時重載（AppDelegate 監聽 com.yabomish.reloadTables）
            DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
            if clearCompiledCache { refreshCinState() }
            importResult = ImportResult(success: true,
                                        message: "已匯入 \(src.lastPathComponent)（\(destSize) 位元組）→\n\(dest)\n輸入法已收到重載通知。")
        } catch {
            importResult = ImportResult(success: false, message: error.localizedDescription)
        }
    }

    /// 正規資料目錄：~/Library/Application Support/<dataDirName>
    /// （stable=Yabomish、dev=YabomishDev —— 依 PrefsStore 的 suite 區分，
    ///  dev 設定程式匯入字表不會寫到 stable 目錄）
    private var sharedDir: String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent(store.dataDirName, isDirectory: true).path
    }

    private func binding(for key: String) -> Binding<Bool> {
        switch key {
        case "autoCommit":            return $store.autoCommit
        case "showCodeHint":          return $store.showCodeHint
        case "proofreadEnabled":      return $store.proofreadEnabled
        case "homophoneMultiReading": return $store.homophoneMultiReading
        case "homophoneAutoExit":     return $store.homophoneAutoExit
        case "fuzzyMatch":            return $store.fuzzyMatch
        case "punctuationPairing":    return $store.punctuationPairing
        case "allowSecureInput":      return $store.allowSecureInput
        default:                      return .constant(false)
        }
    }
}
