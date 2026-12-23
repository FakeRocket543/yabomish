import SwiftUI

struct WelcomeView: View {
    @Bindable var store: PrefsStore
    @State private var page = 0
    @State private var cinExists = false
    var onDone: () -> Void

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            // macOS 無 iOS 式 paging dots：TabView(.automatic) 只剩空白頂欄，
            // 改 ZStack/if 切頁＋手刻 dots
            ZStack {
                if page == 0 {
                    welcomePage(
                        icon: "doc.text",
                        title: "匯入字表",
                        lines: [
                            "首次使用需要匯入嘸蝦米字表（liu.cin）。",
                            "切換到 Yabomish 時會自動引導匯入。",
                        ],
                        status: cinExists ? "✓ 已偵測到 liu.cin，可直接開始使用" : nil
                    )
                } else if page == 1 {
                    welcomePage(
                        icon: "keyboard",
                        title: "加入輸入方式",
                        lines: [
                            "系統設定 → 鍵盤 → 輸入方式",
                            "點「+」→ 找到「繁體中文」→「Yabomish」",
                            "加入後即可從狀態列切換使用。",
                            "（若清單中找不到,請登出再登入一次）",
                        ]
                    )
                } else if page == 2 {
                    choicePage()
                } else {
                    shortcutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            HStack {
                Button("略過") { onDone() }
                    .foregroundStyle(.secondary)
                if page > 0 {
                    Button("上一步") { withAnimation { page -= 1 } }
                }
                Spacer()
                // 頁碼指示
                HStack(spacing: 6) {
                    ForEach(0..<pageCount, id: \.self) { i in
                        Circle()
                            .fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page < pageCount - 1 {
                    Button("下一步") { withAnimation { page += 1 } }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("開始使用") { onDone() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(minWidth: 460, minHeight: 380)
        .padding(12)
        .onAppear { detectCin() }
    }

    /// 第一頁偵測 liu.cin 是否已存在（存在即顯示狀態，不再催匯入）
    private func detectCin() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let path = dir.appendingPathComponent("Yabomish/liu.cin").path
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        cinExists = size > 0
    }

    // MARK: - P3 首次設定（真正寫入偏好的唯一頁）

    @ViewBuilder
    private func choicePage() -> some View {
        VStack(spacing: 14) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 40))
                .foregroundStyle(Color.accentColor)
            Text("首次設定").font(.title2.bold())

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("中英切換鍵").font(.headline)
                    Picker("中英切換鍵", selection: $store.englishToggleKey) {
                        Text("Shift 快按").tag("shift")
                        Text("⇪ Caps").tag("capslock")
                        Text("兩者").tag("both")
                        Text("不用").tag("none")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                #if !MINIMAL
                // nano 離線契約:無聯想引擎,兩個聯想開關在 MINIMAL 無消費者不顯示
                Divider()
                Toggle(isOn: $store.suggestEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("聯想輸入").font(.headline)
                        Text("打完字依上下文提示下一字;不習慣可關").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $store.arrowNavigateSuggest) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("方向鍵瀏覽聯想候選").font(.headline)
                        Text("關閉後方向鍵直接移游標——試算表、編輯器工作建議關").font(.caption).foregroundStyle(.secondary)
                    }
                }
                #endif
            }
            .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - P4 快捷鍵（變體分流:nano 不教編譯期不存在的功能）

    @ViewBuilder
    private func shortcutPage() -> some View {
        #if MINIMAL
        // variant-matrix: nano=單一繁中,無注音/拼音/同音字/聯想;
        // CommaCommandHelp 同款分流,兩教學面一致
        welcomePage(
            icon: "command",
            title: "常用快捷鍵",
            lines: [
                "Shift 單擊　　切換中／英文（預設,可改）",
                "Shift+Space　全形空白",
                "Shift+*　　　萬用字元",
                "Tab / 方向鍵　翻頁選字",
            ]
        )
        #else
        welcomePage(
            icon: "command",
            title: "常用快捷鍵",
            lines: [
                "Shift 單擊　　切換中／英文（預設,可改）",
                ",,ZH　　　　　注音反查模式",
                "Shift+Space　全形空白",
                "Shift+*　　　萬用字元",
                "Tab / 方向鍵　翻頁選字（預設,可改）",
            ]
        )
        #endif
    }

    @ViewBuilder
    private func welcomePage(icon: String, title: String, lines: [String], status: String? = nil) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.title2.bold())
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.body)
                }
            }
            .frame(maxWidth: 340)
            if let status {
                Text(status).font(.body).foregroundStyle(Color.green)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
