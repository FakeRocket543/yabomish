import SwiftUI

struct HelpTab: View {
    @Bindable var store: PrefsStore
    @State private var helpText: String = ""
    @State private var helpQuery = ""
    @State private var collapsedGuides: Set<String> = []
    @State private var depsTreeExpanded = false

    /// dev→YabomishDev、nano→YabomishNano（與 PrefsStore.dataDirName 同規則）
    private var dataDirName: String { store.dataDirName }

    /// 搜尋過濾：(haystack, value) 配對，query 為空全留
    private func helpHits<T>(_ pairs: [(String, T)]) -> [T] {
        let q = helpQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return pairs.map(\.1) }
        return pairs.filter { $0.0.localizedCaseInsensitiveContains(q) }.map(\.1)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋說明", text: $helpQuery)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            Divider()
        SettingsPage {

                // ── 共用說明文件（僅 full：help.md 與關聯圖涵蓋聯想／詞庫等 full-only 頁）──
                // AttributedString(markdown:) 對區塊結構(標題/清單/縮排)支援不全,
                // 整篇塌成一行流——自寫逐行渲染,字級層級全部由原生 SwiftUI 呈現
                #if !MINIMAL
                if !helpText.isEmpty {
                    helpMarkdown(helpText)
                    SectionDivider()
                }
                #endif

                // ── 使用方法 ──

                Label("使用方法", systemImage: "book").font(Typo.h1)

                guide("匯入字表", icon: "doc.badge.arrow.up", steps: [
                    "首次使用時，系統會引導匯入 liu.cin 字表",
                    "也可從設定程式 →「輸入」→「匯入字表⋯」手動匯入",
                    "字表在裝置上編譯為 .bin，不上傳、不外流",
                    "支援 .cin（主表）和 .txt（擴充表）",
                ])

                guide("基本打字", icon: "character.cursor.ibeam", steps: [
                    "輸入嘸蝦米碼，按空白鍵送字",
                    "候選字多於一個時，按 1–9 數字鍵選字",
                    "按 v / r / s / f 快速選第 2–5 候選字",
                    "按 * (Shift+8) 當萬用碼，不確定的碼用 * 代替",
                    "按 Enter 直接送出原始碼文字",
                    "按 / 空閒時直接送出（適合 slash command）",
                    "Tab / 方向鍵翻頁選字",
                ])

                #if !MINIMAL
                guide("同音字查詢", icon: "character.phonetic", steps: [
                    "打 ,,TO + Space 進入同音字模式",
                    "進入後每次送字都會列出該字的同音字",
                    "用數字鍵選擇想送的同音字",
                    "在「輸入」頁開啟「同音字選後自動退出」後，選字會自動退出同音字模式",
                    "再打 ,,TO + Space 退出同音字模式",
                ])

                guide("注音反查與拼音查碼", icon: "textformat.abc", steps: [
                    "打 ,,ZH + Space → 切換注音反查（打注音看嘸蝦米碼）",
                    "再打 ,,ZH + Space 切回嘸蝦米",
                    "打 ,,PYS + Space → 拼音查碼（簡體）",
                    "打 ,,PYT + Space → 拼音查碼（繁體）",
                    "拼音模式：輸入拼音字母，按 1–5 選聲調（Space = 一聲）",
                ])
                #endif

                guide("中英文切換", icon: "globe", steps: [
                    "單擊 Shift → 切換中／英文",
                    "按住 Shift → 暫時英文，放開回中文",
                    "Shift + Space → 切換全型／半形模式",
                    "全型模式：Space → 全型空白、數字 → 全型數字、英文模式字母 → 全型英文",
                    ",, + Space → 全型空白（另一種方式）",
                ])

                #if !MINIMAL
                guide("聯想輸入", icon: "text.magnifyingglass", steps: [
                    "在「聯想」頁開啟聯想輸入",
                    "送字後自動顯示建議的下一個字／詞",
                    "按數字鍵選擇建議，或直接打碼忽略",
                    "三層來源：詞級語料（萌典/維基/新聞）→ 詞庫 → 字級（bigram/trigram）",
                    "在「聯想」頁可拖拉調整層序（含 Emoji 聯想卡）、方向鍵瀏覽、預先反白與預設語境",
                    "「聯想候選窗停留秒數」與「AFM 建議顯示秒數」分開設定；AFM 可獨立於聯想輸入開關",
                    "詞庫由「一般詞庫」「專業詞庫」頁分別管理；Emoji 聯想可關閉或移到最前",
                ])
                #endif

                guide("擴充表", icon: "doc.text", steps: [
                    "擴充表放在 ~/Library/Application Support/\(dataDirName)/tables/",
                    "格式：編碼<Tab>內容，一行一筆（# 開頭為註解）",
                    "修改後打 ,,RL + Space 即時重載",
                ])

                guide("蝦米詞快拼（實驗）", icon: "text.word.spacing", steps: [
                    "詞快拼＝以 3 或 4 碼輸入詞（4字補碼 HHHHT 5碼、3字補碼 HHHT 4碼）；以嘸蝦米字表為基礎稱「蝦米詞快拼」，以倉頡字表為基礎稱「倉頡詞快拼」（尚未實作）",
                    "設定程式 →「輸入」→「蝦米詞快拼（實驗）」：先選語料（萌典／維基／新聞；Wiki 門檻 50 廣／100 精簡／200 嚴）、4字預設 HHHH、3字預設 HHH（可自填 H/T）、2字固定 HTHT；「專業詞庫」頁可開詞快拼 adv",
                    "本機生成：輸入頁「生成詞碼表…」選來源資料夾（自動下載路徑或 repo，自動偵測萌典 JSON／新聞、Wiki 詞頻 TSV），按生成即可、不需自行匯入；Swift 本機處理、不上傳、不內建、不打包衍生表",
                    "混合模式：一般嘸蝦米單字照常打；3 碼時一般 CIN 字優先再接 3 字詞，4 碼時一般 CIN 字優先再接 2／4 字詞；Space 選第1、v/r/s/f 選第2–5，候選窗可選第6以後；同碼候選全部保留",
                    "候選建議：詞快拼候選量大（3字最多 227、2字 47、4字 100），建議候選窗「游標跟隨＋直排」；設定頁在固定窗／橫排時會提示並可一鍵切換（保留固定窗 fallback）",
                    "3 字 HHH 撞碼嚴重（平均 14.2 詞/碼、最大 227、top-5 91.5%）；詞碼表存於 Application Support/\(dataDirName)/word_quick.tsv；量測與限制見 docs/audits/20270101-word-quickinput-poc.md",
                ])

                guide("固定同碼字排序", icon: "pin.fill", steps: [
                    "打 ,,PIN + Space 進入固定排序模式",
                    "輸入碼（如 hj），候選字列表出現",
                    "按數字鍵依序選擇要固定的字（如先選「手」再選「乎」）",
                    "按 Space 確認，該碼的候選順序即固定",
                    "打 ,,UNPINx + Space 解除（x 為碼，如 ,,UNPINhj）",
                    "也可在設定程式 →「輸入」→「固定同碼字排序」中操作",
                ])

                guide("音效", icon: "speaker.wave.2", steps: [
                    "設定程式 →「介面」可分別開啟「打字機按鍵音」與「錯誤提示音」，兩者預設關閉",
                    "打字機音效：按鍵落下即播放（每按鍵一次，包含組字碼與選字鍵）；同一鍵固定音色（字母與數字依實體鍵碼固定對應，標點有獨立短音；空白、退格、換行各有獨立聲音，不計數、不播行尾鈴）；可調音量並按「試聽」。音效改以背景預載低延遲播放，但啟用期間引擎常駐（實測約 2–3% 單核 CPU）且輸出裝置有延遲；音效是附加回饋，高速打字者或追求最低延遲者建議關閉",
                    "錯誤提示音：只在需要提醒的失敗（翻譯／OCR、剪貼簿無文字或圖片、AI／一鍵指令與 commands.json 自訂指令）播放；一般打錯、未知命令不響；同一錯誤 0.9 秒內不重複；安全輸入與系統靜音不出聲",
                ])

                guide("AI 助手與本機 skill", icon: "sparkles", steps: [
                    "repo 內附 skills/yabomish-settings/SKILL.md 與 tools/yabomishctl.py（不隨 App 安裝包打包；只有安裝版時可用 GUI 或 clone repo）",
                    "omp 不會自動掃描 repo 的 skills，需以 omp --skill=skills/yabomish-settings 載入，或把該目錄複製／連結到 agent 的 skills 目錄",
                    "載入後直接對 agent 說：「用 yabomish-settings skill，幫我開啟打字機音效、音量設 60%」。agent 會先讀 schema、驗證，再用 tools/yabomishctl.py 寫入並廣播 com.yabomish.prefsChanged",
                    "也可自己執行：python3 tools/yabomishctl.py get typewriterSoundEnabled --suite stable；set typewriterSoundEnabled true（schema／get／validate／set／apply／profile／backup／restore）",
                    "設定程式與 CLI 共用同一個 UserDefaults suite，改完即時生效；直接 defaults write 不會通知 IM，需重啟或補發 com.yabomish.prefsChanged。完整 98 鍵見 docs/settings-reference.md",
                ])

                guide("翻譯", icon: "translate", steps: [
                    "先複製文字，打 ,,TR + Space 翻譯剪貼簿文字；剪貼簿只有圖片時會先以 Apple Vision OCR 辨識再翻譯",
                    "設定程式 →「翻譯」可選目標語言、新增自定義 ,,TR<別名>，頁面內附「使用說明」與指令後綴速查",
                    "也可在 ,,TR 後加語言後綴（如 ,,TRen、,,TRtw、,,TRja）單次指定目標",
                    "來源 ≤200 字且 1 秒內完成、焦點／游標／剪貼簿未變且不在組字中才自動貼上；超過 200 字、較慢或狀態變更時結果放入剪貼簿，按 Cmd+V 貼上（或 ,,V）",
                    "翻譯途中若剪貼簿已變更，保留新內容、不覆寫也不貼上；需要 macOS 26 以上與系統已安裝的語言包",
                    "圖片 OCR：只想把圖片轉成文字時，複製截圖後打 ,,VA + Space（辨識後套用簡繁／台灣用語轉換）；辨識期間顯示進度、完成／失敗提示停留 3 秒；結果放入剪貼簿時按 Cmd+V 貼上（或 ,,V）",
                ])

                SectionDivider()

                // ── 快捷鍵速查 ──

                Label("快捷鍵速查", systemImage: "command").font(Typo.h1)

                section("基本操作", icon: "keyboard", items: [
                    ("空白鍵", "送字"),
                    ("1–9, 0", "選字"),
                    ("* (星號)", "萬用碼"),
                    ("v / r / s / f", "補碼（第 2–5 候選字）"),
                    ("' ; /", "直送（不攔截，方便寫程式）"),
                    ("Tab / ← →", "翻頁選字"),
                ])

                section("切換", icon: "arrow.left.arrow.right", items: [
                    ("Shift 單擊", "中／英文切換"),
                    ("Shift 按住", "暫時英文模式"),
                    ("Shift + Space", "切換全型／半形模式"),
                ])

                section("命令模式（,, 開頭）", icon: "command", items: {
                    var items: [(String, String)] = []
                    #if !MINIMAL
                    items += [
                        (",,T", "繁體中文（預設）"),
                        (",,S", "簡體中文"),
                        (",,J", "日文假名"),
                        (",,SP", "速打（僅最短碼）"),
                        (",,SL", "慢打（僅最長碼）"),
                        (",,TS", "繁→簡轉換"),
                        (",,ST", "簡→繁轉換"),
                        (",,ZH", "注音查碼"),
                        (",,PYT", "拼音查碼（繁體）"),
                        (",,PYS", "拼音查碼（簡體）"),
                        (",,TO", "同音字查詢模式"),
                        (",,FM", "AFM 補句快速開關"),
                    ]
                    #endif
                    items += [
                        (",,RS", "重置字頻統計"),
                        (",,RL", "重載字表＋擴充表＋自訂指令＋snippets"),
                        (",,RP", "固定窗歸位中央"),
                        (",,PIN", "固定同碼字排序"),
                        (",,UNPINx", "解除碼 x 的固定排序"),
                        (",,C", "顯示當前模式"),
                        (",,H", "命令說明"),
                        (",,LH", "查字歷史（最近 20 筆）"),
                        (",,RH", "清除查字歷史"),
                        (",,V", "貼上剪貼簿純文字"),
                        (",,VT／,,VS", "剪貼簿轉繁（純字形）／轉簡（含台灣用語還原）後貼上"),
                        (",,VA", "自動簡繁／台灣用語轉換；無文字圖片走 OCR；來源 >200 字／較慢／焦點或游標變更按 Cmd+V（或 ,,V）"),
                        (",,TR", "系統翻譯剪貼簿文字（只有圖片時先 OCR 再翻譯；目標語言：設定 → 翻譯；可接語言後綴；來源 >200 字／較慢／焦點或游標變更按 Cmd+V（或 ,,V））"),
                    ]
                    return items
                }())

                #if !MINIMAL
                section("聯想與詞庫", icon: "text.magnifyingglass", items: [
                    (",,SG", "聯想輸入開／關"),
                    (",,XS／,,XI", "儲存／顯示語境設定"),
                    (",,X碼", "切換到指定語境（如 ,,Xit）"),
                    ("聯想層順序", "拖拉卡片調整「詞級語料」「詞庫」「字級聯想」的優先順序"),
                    ("詞級語料", "選擇萌典、維基或新聞作為詞組建議來源"),
                    ("一般詞庫", "點擊啟用／停用。拖拉調整建議優先順序"),
                    ("專業詞典", "點擊啟用所需領域。拖拉調整建議優先順序"),
                ])
                #endif

                section("擴充表", icon: "doc.text", items: [
                    ("路徑", "~/Library/Application Support/\(dataDirName)/tables/*.txt"),
                    ("格式", "編碼<Tab>內容，一行一筆"),
                    ("重載", "修改後打 ,,RL 即時生效"),
                ])

                section("資料路徑", icon: "folder", items: [
                    ("liu.cin／liu.bin", "嘸蝦米字表與編譯後二進位"),
                    ("freq.db", "字頻學習資料（SQLite WAL）"),
                    ("tables/", "擴充表資料夾"),
                    ("commands.json", "自訂 ,, 指令"),
                    ("ai-endpoints.json", "已存 AI 端點（API key 在鑰匙圈）"),
                    ("user_english_dict.json", "英文自訂詞"),
                    ("user_snippets.json", "使用者 snippets"),
                    ("contexts/", "語境切換 profile"),
                    ("debug.log", "除錯記錄（開啟時）"),
                ])

                SectionDivider()

                // ── 重看啟動精靈 ──
                // hasSeenWelcome=false 即時生效:ContentView 的 Group 直接換回 WelcomeView,
                // 精靈走完會自己設回 true,不需重啟。
                HStack {
                    Spacer()
                    Button {
                        store.hasSeenWelcome = false
                    } label: {
                        Label("重新執行啟動精靈", systemImage: "wand.and.stars")
                    }
                    .help("重看首次設定引導（快速模版／語料／切換鍵／聯想等選項）")
                    Spacer()
                }

                HStack {
                    Spacer()
                    Text("所有資料存放於 ~/Library/Application Support/\(dataDirName)/")
                        .font(Typo.caption).foregroundStyle(.tertiary)
                    Spacer()
                }

        }
        .onAppear { loadHelp() }
        } // 外層 VStack（搜尋＋內容）
    }

    private func loadHelp() {
        guard let url = Bundle.main.url(forResource: "help", withExtension: "md") else { return }
        helpText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    // MARK: - 輕量 markdown 渲染(子集:#/##/### 標題、- 清單含兩空格縮排、其餘內文)

    /// 關聯圖解說圖(tools/help-deps.html → headless Chrome 渲染,透明底雙主題通用)。
    /// NSImage 對非 @2x 命名 png 以像素=點顯示,須手動設半寬高才是 retina 正解。
    private func helpDepsImage() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "help-deps", withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        let rep = img.representations.first
        if let px = rep?.pixelsWide, let py = rep?.pixelsHigh, px > 0, py > 0 {
            img.size = NSSize(width: px / 2, height: py / 2)
        }
        return img
    }

    // 分段渲染:md 依 ## 切塊,各塊依語義給不同視覺處理——
    // 一維文字流載不動 FAQ 的問答邊界與模版並列比較(pro-max:內容為王、留白是設計)
    private struct HelpBlock {
        var title: String   // ## 標題;前言塊為 ""
        var lines: [String]
    }

    /// 「前綴行切組」共用器:parseBlocks(##)與 parseFaq(###)本是同一循環
    private func groupLines(_ lines: [String], by prefix: String) -> [(String, [String])] {
        var groups: [(String, [String])] = [("", [])]
        for line in lines {
            if line.hasPrefix(prefix) {
                groups.append((String(line.dropFirst(prefix.count)), []))
            } else {
                groups[groups.count - 1].1.append(line)
            }
        }
        return groups
    }

    private func parseBlocks(_ md: String) -> [HelpBlock] {
        groupLines(md.components(separatedBy: "\n"), by: "## ").map { HelpBlock(title: $0.0, lines: $0.1) }
    }

    @ViewBuilder
    private func helpMarkdown(_ md: String) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(parseBlocks(md).indices, id: \.self) { bi in
                let block = parseBlocks(md)[bi]
                if block.title == "設定關聯圖" {
                    helpDepsSection(block)
                } else if block.title == "情境 FAQ" {
                    helpFaqSection(block)
                } else if block.title == "快速模版對照" {
                    helpTemplateSection(block)
                } else {
                    // 前言塊(title 空)與一般塊同構:標題行有無而已
                    VStack(alignment: .leading, spacing: 5) {
                        if !block.title.isEmpty {
                            Text(block.title).font(Typo.h2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        helpLines(block.lines)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 關聯圖:圖解為主,文字樹收進折疊(圖解已承擔理解,全展開的 81 行是噪音;
    /// 搜尋命中時文字樹仍可由頁首搜尋框定位—— DisclosureGroup 預設收合)
    @ViewBuilder
    private func helpDepsSection(_ block: HelpBlock) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(block.title).font(Typo.h2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let img = helpDepsImage() {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 660)
                    .padding(.vertical, 2)
            }
            let prose = block.lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            let tree = block.lines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            helpLines(prose)
            // 搜尋時自動展開——命中的樹節點才看得見(原註解宣稱可搜尋但永遠收合)
            DisclosureGroup(isExpanded: Binding(
                get: { !helpQuery.trimmingCharacters(in: .whitespaces).isEmpty || depsTreeExpanded },
                set: { depsTreeExpanded = $0 }
            )) {
                VStack(alignment: .leading, spacing: 5) {
                    helpLines(tree)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            } label: {
                Text("文字版關聯樹").font(Typo.hint).foregroundStyle(.secondary)
            }
        }
    }

    /// FAQ:每個 ### 一張 Q&A 卡——問題有邊界才掃得到(pro-max:卡片式分組)
    @ViewBuilder
    private func helpFaqSection(_ block: HelpBlock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(block.title).font(Typo.h2)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(parseFaq(block).enumerated()), id: \.offset) { _, qa in
                helpFaqCard(qa.0, lines: qa.1)
            }
        }
    }

    @ViewBuilder
    private func helpFaqCard(_ q: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text("?")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 17, height: 17)
                    .background(Typo.accent, in: Circle())
                    .padding(.top, 1)
                Text(q).font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                helpLines(lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            }
            .padding(.leading, 25)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Typo.strokeOff, lineWidth: 0.5))
    }

    /// 依 ### 分組:(問題, 回答行);首組(### 前的散行)本就不屬任何問答,丟
    private func parseFaq(_ block: HelpBlock) -> [(String, [String])] {
        Array(groupLines(block.lines, by: "### ").dropFirst())
    }

    /// 模版對照:並列比較該用卡片排,不該是一維流水文
    @ViewBuilder
    private func helpTemplateSection(_ block: HelpBlock) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(block.title).font(Typo.h2)
                .frame(maxWidth: .infinity, alignment: .leading)
            let bullets = block.lines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            let prose = block.lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            helpLines(prose)
            // 前三條=三模版(「名稱:內容」),橫排卡片;其餘 bullet 照舊流水
            let cards = bullets.prefix(3).map {
                String($0.trimmingCharacters(in: .whitespaces).dropFirst(2))
            }
            HStack(spacing: 8) {
                ForEach(Array(cards.enumerated()), id: \.offset) { _, c in
                    let parts = c.split(separator: "\u{FF1A}", maxSplits: 1).map(String.init) // 全形冒號(help.md 一律全形)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(parts.first ?? c).font(.system(size: 13, weight: .semibold))
                        if parts.count > 1 {
                            Text(parts[1]).font(Typo.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Typo.strokeOff, lineWidth: 0.5))
                }
            }
            helpLines(Array(bullets.dropFirst(3)))
        }
    }

    @ViewBuilder
    private func helpLines(_ lines: [String]) -> some View {
        ForEach(lines.indices, id: \.self) { helpLine(lines[$0]) }
    }

    @ViewBuilder
    private func helpLine(_ line: String) -> some View {
        // 無 ## 分支:parseBlocks 已切走所有 ## 行,呼叫端永遠拿不到
        if line.hasPrefix("### ") {
            Text(String(line.dropFirst(4))).font(Typo.h3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } else if line.hasPrefix("# ") {
            Text(String(line.dropFirst(2))).font(Typo.h1)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if line.trimmingCharacters(in: .whitespaces).hasPrefix("- ") {
            // 兩空格=一層縮排(關聯圖樹狀結構賴此呈現)
            let indent = line.prefix(while: { $0 == " " }).count
            let text = String(line.trimmingCharacters(in: .whitespaces).dropFirst(2))
            HStack(alignment: .top, spacing: 6) {
                Text(indent > 0 ? "–" : "•")
                    .font(Typo.body)
                    .foregroundStyle(.tertiary)
                Text(text).font(Typo.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent / 2) * 16 + 4)
        } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
            EmptyView()
        } else {
            Text(line).font(Typo.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Guide (numbered steps)

    @ViewBuilder
    private func guide(_ title: String, icon: String, steps: [String]) -> some View {
        let q = helpQuery.trimmingCharacters(in: .whitespaces)
        let matched = q.isEmpty || title.localizedCaseInsensitiveContains(q)
            || steps.contains { $0.localizedCaseInsensitiveContains(q) }
        if matched {
            // 搜尋命中時自動展開；平時預設展開（前兩個由呼叫端順序決定視覺，全部可折疊）
            DisclosureGroup(isExpanded: guideExpanded(title)) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1).")
                                .font(Typo.bodyMono)
                                .foregroundStyle(.secondary)
                                .frame(width: 20, alignment: .trailing)
                            Text(step).font(Typo.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            } label: {
                Label(title, systemImage: icon).font(Typo.h2)
            }
        }
    }

    /// guide 展開狀態：搜尋時命中項強制展開；平時預設展開，手工收起記憶在 expandedGuides
    private func guideExpanded(_ title: String) -> Binding<Bool> {
        let q = helpQuery.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { return .constant(true) }
        return Binding(
            get: { !collapsedGuides.contains(title) },
            set: { if $0 { collapsedGuides.remove(title) } else { collapsedGuides.insert(title) } }
        )
    }

    // MARK: - Section (key-value table)

    @ViewBuilder
    private func section(_ title: String, icon: String, items: [(String, String)]) -> some View {
        let hits: [(String, String)] = helpHits(items.map { ($0.0 + " " + $0.1, $0) })
        if !hits.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: icon).font(Typo.h2)
                ForEach(hits.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 0) {
                        Text(hits[i].0)
                            .font(Typo.bodyMono)
                            .frame(width: 180, alignment: .leading)
                        Text(hits[i].1)
                            .font(Typo.body)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

}
