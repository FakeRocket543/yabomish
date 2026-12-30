import SwiftUI

/// 管理程式頁面路由的單一事實源。
///
/// 歷史教訓(2026-12-24 review):sidebar 的 navItems、detailView 的 tag→View 映射、
/// main.swift 的 View 選單曾是三份各自維護的清單——0.5.5 加頁時搜尋索引漏登新設定、
/// nano 選單留了指向不存在頁的 AI 死項。現在加頁只動這一個 enum。
///
/// tag = rawValue,跨 variant 恆定(full/min 同頁同號);selectPrefsTab 通知與
/// `-page N` 測試掛鉤都以它為準。不可用頁由 `available` 編譯期濾除,
/// 順序即 sidebar/選單順序(CaseIterable 宣告序)。
enum PrefsPage: Int, CaseIterable, Identifiable {
    case input         = 0
    case translation   = 13
    case switching     = 1
    case toast         = 8
    case english       = 2
    case suggest       = 3
    case corpusGeneral = 4
    case corpusPro     = 5
    case shortcut      = 6
    case candidate     = 7
    case interface     = 9
    case ai            = 12
    case help          = 10
    case about         = 11

    var id: Int { rawValue }
    /// 對外通訊協定沿用舊名 tag(selectPrefsTab 的 object、List 的 .tag)
    var tag: Int { rawValue }

    var title: String {
        switch self {
        case .input:         return "輸入"
        case .translation:   return "翻譯"
        case .switching:     return "切換"
        case .english:       return "英數"
        case .suggest:       return "聯想"
        case .corpusGeneral: return "一般詞庫"
        case .corpusPro:     return "專業詞庫"
        case .shortcut:      return "快捷碼"
        case .candidate:     return "候選窗"
        case .toast:         return "模式提示"
        case .interface:     return "介面"
        case .ai:            return "AI"
        case .help:          return "說明"
        case .about:         return "關於"
        }
    }

    var icon: String {
        switch self {
        case .input:         return "keyboard"
        case .translation:   return "translate"
        case .switching:     return "arrow.left.arrow.right"
        case .english:       return "textformat.abc"
        case .suggest:       return "lightbulb"
        case .corpusGeneral: return "books.vertical"
        case .corpusPro:     return "graduationcap"
        case .shortcut:      return "command"
        case .candidate:     return "list.bullet.rectangle"
        case .toast:         return "bell.badge"
        case .interface:     return "circle.lefthalf.filled"
        case .ai:            return "sparkles"
        case .help:          return "book"
        case .about:         return "info.circle"
        }
    }

    var color: Color {
        switch self {
        case .input:         return .blue
        case .translation:   return .indigo
        case .switching:     return .teal
        case .english:       return .cyan
        case .suggest:       return .purple
        case .corpusGeneral: return .indigo
        case .corpusPro:     return .brown
        case .shortcut:      return .yellow
        case .candidate:     return .orange
        case .toast:         return .pink
        case .interface:     return .red
        case .ai:            return .mint
        case .help:          return .green
        case .about:         return .gray
        }
    }

    /// nano(MINIMAL)離線契約:無聯想/詞庫下載/AI——這些頁整頁不存在。
    /// 注:聯想頁在 nano 原本就沒有(引擎無聯想);詞庫兩頁管理的是下載語料,nano 不下载。
    var availableInMinimal: Bool {
        switch self {
        case .suggest, .corpusGeneral, .corpusPro, .ai: return false
        default: return true
        }
    }

    /// 本 build 實際可用的頁,順序即 sidebar 與 View 選單順序。
    static var available: [PrefsPage] {
        #if MINIMAL
        return allCases.filter(\.availableInMinimal)
        #else
        return Array(allCases)
        #endif
    }

    static func page(for tag: Int) -> PrefsPage? {
        available.first(where: { $0.tag == tag })
    }

    /// 頁面本體。注意:full-only 頁的型別本身就在各自檔案的 #if !MINIMAL 內,
    /// MINIMAL 下型別不存在——對應 case 必須同閘,default 支撐窮舉。
    /// 執行期不可達(available 已濾),純編譯期需求。
    @ViewBuilder
    func view(store: PrefsStore) -> some View {
        switch self {
        case .input:       InputTab(store: store)
        case .translation: TranslationTab(store: store)
        case .switching:   SwitchTab(store: store)
        case .english:   EnglishTab(store: store)
        case .shortcut:  ShortcutTab(store: store)
        case .candidate: CandidateTab(store: store)
        case .toast:     ToastTab(store: store)
        case .interface: InterfaceTab(store: store)
        case .help:      HelpTab(store: store)
        case .about:     AboutTab(store: store)
        #if !MINIMAL
        case .suggest:       SuggestionTab(store: store)
        case .corpusGeneral: GeneralDomainsTab(store: store)
        case .corpusPro:     ProDomainsTab(store: store)
        case .ai:            AITab(store: store)
        #endif
        default: EmptyView()
        }
    }
}
