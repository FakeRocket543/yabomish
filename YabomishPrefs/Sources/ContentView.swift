import SwiftUI

extension Notification.Name {
    /// View menu Cmd+數字 切換側邊欄頁面（main.swift 的 selectTab 發送，object 為 Int tag）
    static let selectPrefsTab = Notification.Name("com.yabomish.selectPrefsTab")
}

/// 側邊欄導覽項目（full/min 兩種 build 各一份）。
/// 搜尋欄底層：固定純色底——曾用 Liquid Glass，macOS 27 渲染成半透明
/// mask 蓋住清單列（且與 ContextBar 的內容區 glass 疊成兩層毛玻璃）。
/// visualEffects 的 glass 只留給內容區，不碰導覽欄。
private struct SearchSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: 7)
            .fill(Color(nsColor: .controlBackgroundColor)))
    }
}

// 頁面路由單一事實源移至 PrefsPage.swift(tag/標題/圖示/頁面本體/min 可用性)。
// 歷史教訓:此處曾與 detailView/main.swift 選單三份並存,加頁漏改其中兩份。

/// 搜尋索引條目：細功能名稱 → 所屬頁（以頁面標題對應 PrefsPage；
/// min build 無該頁時命中自動隱藏）。
/// 使用者打關鍵字 → 結果列顯示「設定名（頁名）」→ 點了跳頁。
private struct SettingHit: Identifiable {
    let title: String
    let page: String
    let keywords: String
    /// 只在 full/stable 出現的區段（MINIMAL 搜尋時過濾掉，避免點了跳到不存在的設定）
    var fullOnly: Bool = false
    var id: String { "\(page):\(title)" }
}

private let settingIndex: [SettingHit] = [
    // 輸入
    .init(title: "匯入字表",       page: "輸入", keywords: "liu cin cangjie 倉頡 字表 匯入 import"),
    .init(title: "自動送字",       page: "輸入", keywords: "滿碼 auto commit"),
    .init(title: "拆碼提示",       page: "輸入", keywords: "送字顯示碼 code hint"),
    .init(title: "同音多讀",       page: "輸入", keywords: "讀音 homophone", fullOnly: true),
    .init(title: "同音字選後自動退出", page: "輸入", keywords: "同音字 auto exit", fullOnly: true),
    .init(title: "鄰鍵容錯",       page: "輸入", keywords: "打錯 fuzzy"),
    .init(title: "標點配對",       page: "輸入", keywords: "括號 quote"),
    .init(title: "Shift＋數字鍵",  page: "輸入", keywords: "符號 數字 shift digit"),
    .init(title: "蝦米詞快拼",     page: "輸入", keywords: "蝦米 詞快拼 3碼 4碼 蝦米詞快拼 倉頡詞快拼 word quick HHHH HHH HTHT 排列 詞碼表"),
    .init(title: "固定同碼字排序", page: "輸入", keywords: "pin 固定 排序"),
    .init(title: "本機 MCP 工具伺服器", page: "輸入", keywords: "mcp vault localhost tunnel helper 工具伺服器 連接埠 port 107"),
    .init(title: "查字歷史",       page: "輸入", keywords: "反查 歷史 lookup", fullOnly: true),
    // 翻譯
    .init(title: "翻譯目標語言",   page: "翻譯", keywords: "翻譯 translation tr 系統 語言 目標"),
    .init(title: "系統翻譯",       page: "翻譯", keywords: "翻譯 translation tr 剪貼簿 目標 語言 系統"),
    .init(title: "自定義翻譯指令", page: "翻譯", keywords: "自定義 自訂 翻譯 translation tr 指令 alias 別名 目標 語言"),
    .init(title: "指令後綴速查",   page: "翻譯", keywords: "翻譯 translation tr 指令 後綴 suffix 語言 en ja tw cn"),
    // 切換
    .init(title: "中英切換鍵",     page: "切換", keywords: "shift caps lock 切換 英文 capslock"),
    .init(title: "啟用時的輸入模式", page: "切換", keywords: "記住 全域 共用 重置 中文 英文 remember global 啟用 模式"),
    .init(title: "密碼欄位照打",   page: "切換", keywords: "密碼 安全欄位 secure password"),
    // 模式提示
    .init(title: "模式提示",       page: "模式提示", keywords: "提示 toast hud Yabo A abc ABC caps lock 大小寫 切入 炸蝦"),
    .init(title: "常駐模式指示器", page: "模式提示", keywords: "常駐 指示器 menubar 選單列 狀態列 右下 狀態窗 floating both 複選 同時 炸蝦 圖示 logo 圖示大小 背景 透明度"),
    .init(title: "重設狀態窗位置", page: "模式提示", keywords: "右下 狀態窗 位置 重設 reset floating"),
    .init(title: "提示字級",       page: "模式提示", keywords: "字級 大小 font size 提示"),
    .init(title: "提示透明度",     page: "模式提示", keywords: "透明度 opacity"),
    // 英數
    .init(title: "英文聯想輸入",   page: "英數", keywords: "英文 補全 autocomplete english"),
    .init(title: "英文接續預測",   page: "英數", keywords: "接續 預測 鏈式 next word prediction"),
    .init(title: "英文候選窗位置", page: "英數", keywords: "英文 候選窗 隨游標 固定 跟隨 cursor fixed"),
    .init(title: "自訂詞",         page: "英數", keywords: "自訂詞 user dict 單字"),
    // 聯想（min build 無此頁——page 對不到 NavItem 自動隱藏）
    .init(title: "聯想輸入",       page: "聯想", keywords: "聯想 suggest 推薦"),
    .init(title: "聯想語料",       page: "聯想", keywords: "語料 基本款 全量 暫不用 corpus lite full none 下載"),
    .init(title: "方向鍵瀏覽聯想候選", page: "聯想", keywords: "方向鍵 瀏覽 候選 arrows"),
    .init(title: "聯想預先反白",   page: "聯想", keywords: "反白 preselect"),
    .init(title: "AFM 停頓補全",   page: "聯想", keywords: "afm fm 停頓 補全 續寫 下一句 候選 秒數 快速開關"),
    .init(title: "語境切換",       page: "聯想", keywords: "語境 context"),
    .init(title: "聯想層順序",     page: "聯想", keywords: "層 順序 emoji 詞庫 字級"),
    .init(title: "詞級語料來源",   page: "聯想", keywords: "萌典 維基 新聞 corpus"),
    .init(title: "用詞習慣",       page: "聯想", keywords: "台灣 中式 地區 region"),
    // 詞庫（min 無）
    .init(title: "一般詞庫",       page: "一般詞庫", keywords: "成語 歇後語 台語 客語 詞庫 domain"),
    .init(title: "專業詞庫",       page: "專業詞庫", keywords: "醫學 法律 資訊 專業 樂詞網 domain"),
    // 快捷碼
    .init(title: "快捷碼",         page: "快捷碼", keywords: "快捷碼 shortcut"),
    // 候選窗
    .init(title: "選字窗位置",     page: "候選窗", keywords: "游標 固定 位置 panel"),
    .init(title: "候選字大小",     page: "候選窗", keywords: "字級 字型 font size"),
    .init(title: "候選字體／字色", page: "候選窗", keywords: "字體 圓體 明體 楷體 黑體 字色 描邊 stroke 提示字體 提示字色"),
    .init(title: "英文候選樣式",   page: "候選窗", keywords: "英文 候選 樣式 覆寫 中英一致"),
    .init(title: "組字字碼大小寫", page: "候選窗", keywords: "組字 字碼 大小寫 abc ABC 大寫 小寫 composing case"),
    .init(title: "固定窗背景",     page: "候選窗", keywords: "透明度 對齊 偏移 碰撞 迴避 抬升 間隙"),
    .init(title: "橫向候選",       page: "候選窗", keywords: "橫向 horizontal"),
    .init(title: "高對比",         page: "候選窗", keywords: "對比 contrast"),
    .init(title: "拇指提示",       page: "候選窗", keywords: "拇指 thumb 色點 左右手 space"),
    // 介面
    .init(title: "介面外觀",       page: "介面", keywords: "深色 淺色 自動 dark light appearance"),
    .init(title: "視覺效果",       page: "介面", keywords: "效果 玻璃 liquid glass 材質 visual effects"),
    .init(title: "打字機音效",     page: "介面", keywords: "音效 聲音 sound typewriter 打字機 keyboard 打字 音量 試聽"),
    .init(title: "錯誤提示音",     page: "介面", keywords: "音效 聲音 sound error 錯誤 失敗 提示 音量 試聽"),
    .init(title: "除錯記錄",       page: "介面", keywords: "debug log 記錄"),
    // AI
    .init(title: "AI 來源",         page: "AI", keywords: "ai 來源 provider mode cli http llm fm 指令 本機 端點"),
    .init(title: "AI 指令",         page: "AI", keywords: "ai 指令 command cli fm prompt clip"),
    .init(title: "預設 API 連線",   page: "AI", keywords: "api base url model key openai ollama opencode http 連線"),
    .init(title: "已存端點",        page: "AI", keywords: "endpoint 端點 provider 目錄 儲存 api key"),
    .init(title: "一鍵指令",        page: "AI", keywords: "preset 預設 prompt ig th shortcut 一鍵指令 摘要 summary sum"),
    .init(title: "設定包",          page: "AI", keywords: "backup package 設定包 備份 匯入 匯出"),
    // 說明 / 關於
    .init(title: "設定關聯圖",     page: "說明", keywords: "關聯 依賴 灰階 流程 圖解", fullOnly: true),
    .init(title: "情境 FAQ",       page: "說明", keywords: "faq 常見 問題 疑難 排解", fullOnly: true),
    .init(title: "重新執行啟動精靈", page: "說明", keywords: "精靈 引導 welcome 重看 首次設定"),
    .init(title: "使用方法",       page: "說明", keywords: "說明 教學 help"),
    .init(title: "AI 助手與本機 skill", page: "說明", keywords: "skill agent ai 助手 開關 設定 cli yabomishctl omp 自動化"),
    .init(title: "快捷鍵速查",     page: "說明", keywords: "快捷鍵 shortcut 命令"),
    .init(title: "版本與授權",     page: "關於", keywords: "版本 授權 license about"),
    .init(title: "同步資料夾",     page: "關於", keywords: "同步 sync icloud dropbox 資料夾"),
]

struct ContentView: View {
    @Bindable var store: PrefsStore
    @State private var selection: Int? = 0
    @State private var query = ""

    /// .preferredColorScheme 解析後的實際深淺（auto 時跟隨系統），
    /// 供側邊欄圖示等需要「實際模式」而非「偏好字串」的判斷用。
    @Environment(\.colorScheme) private var resolvedScheme

    private var colorScheme: ColorScheme? {
        switch store.appearanceMode {
        case "light": return .light
        case "dark":  return .dark
        default:      return nil
        }
    }

    var body: some View {
        Group {
            if store.hasSeenWelcome {
                mainView
            } else {
                WelcomeView(store: store) { store.hasSeenWelcome = true }
            }
        }
        .preferredColorScheme(colorScheme)
        .onAppear { applyInitialPage() }
        .onReceive(NotificationCenter.default.publisher(for: .selectPrefsTab)) { note in
            if let idx = note.object as? Int {
                query = ""   // 選單／-page 跳頁時清掉搜尋過濾，避免側欄停在舊結果
                selection = idx
                clampSelection()
            }
        }
    }

    /// 搜尋命中＋解析出的目標 tag（page 對不到本 build 的 NavItem 就隱藏）
    private var hits: [(SettingHit, Int)] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let terms = q.split(whereSeparator: \.isWhitespace).map(String.init)
        return settingIndex.compactMap { hit in
            #if MINIMAL
            guard !hit.fullOnly else { return nil }
            #endif
            let haystack = hit.title + " " + hit.keywords
            guard terms.allSatisfy({ haystack.localizedCaseInsensitiveContains($0) }),
                  let tag = PrefsPage.available.first(where: { $0.title == hit.page })?.tag
            else { return nil }
            return (hit, tag)
        }
    }

    // 系統設定式格局：側邊欄分頁 + 頂部搜尋 + 右側置中限寬內容（SettingsPage）。
    // 手排 HStack 取代 NavigationSplitView：macOS 26+ 會對 NSV 強制注入
    // 側欄切換鈕（layer-backed,API 摸不到），而本 App 側欄是主導覽永不收起,
    // 按鈕注定死亡——棄用 NSV 讓系統無處注入,佈局完全自主。
    private var mainView: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                // 固定不透明搜尋欄：佔欄頂版面，清單從其下方開始——
                // 不用 .searchable(.sidebar)：它是浮層，滾動時項目鑽進半透明區域選不到。
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜尋設定", text: $query)
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .modifier(SearchSurface())
                .padding(.horizontal, 10).padding(.vertical, 8)
                Divider()
                List(selection: $selection) {
                    if query.isEmpty {
                        ForEach(PrefsPage.available) { page in
                            sidebarItem(page).tag(page.tag)
                        }
                    } else {
                        ForEach(hits, id: \.0.id) { hit, tag in
                            Button { selection = tag; query = "" } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(hit.title).font(Typo.body)
                                    Text(hit.page).font(Typo.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .tag(tag)
                        }
                        if hits.isEmpty {
                            Text("找不到「\(query)」")
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .frame(width: 200)
            .background(.ultraThinMaterial)
            Divider()
            detailView(for: selection ?? 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 600)
        .onAppear { clampSelection() }
    }

    /// 側邊欄項目：淺色＝系統設定式彩色圓角圖示；深色＝同色描邊圖示無底色
    /// （深色下彩色底+白字小圖不易辨識，描邊圖示對比更高）。
    private func sidebarItem(_ page: PrefsPage) -> some View {
        Label {
            Text(page.title)
        } icon: {
            if resolvedScheme == .dark {
                Image(systemName: page.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(page.color)
                    .frame(width: 22, height: 22)
            } else {
                Image(systemName: page.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(page.color))
            }
        }
    }

    @ViewBuilder
    private func detailView(for tag: Int) -> some View {
        // PrefsPage 單一事实源;未知 tag 回落關於頁(沿用舊 default 行為)
        if let page = PrefsPage.page(for: tag) {
            page.view(store: store)
        } else {
            AboutTab(store: store)
        }
    }

    /// `-page N` 視覺驗收掛鉤：ContentView 掛載時即套用，歡迎頁尚未結束也不會遺失。
    private func applyInitialPage() {
        guard UserDefaults.standard.object(forKey: "page") != nil else { return }
        query = ""
        selection = UserDefaults.standard.integer(forKey: "page")
        clampSelection()
    }

    /// selection 指到不存在的頁時夾回輸入頁。membership 檢查而非上界——
    /// tag 跳號（AI=12）時 maxTag 夾不住中間不存在的 tag。
    private func clampSelection() {
        if PrefsPage.page(for: selection ?? -1) == nil { selection = 0 }
    }
}
