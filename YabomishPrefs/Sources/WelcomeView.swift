import SwiftUI

// 精靈視覺規格（ui-ux-pro-max 移植 macOS）：
// type scale: 大標 .title(26) / 節標 15 semibold / 內文 15 / 說明 13 secondary
// spacing: 8pt 節奏（8/16/24/32）;快捷鍵 kbd 膠囊＋說明雙欄;主按鈕 borderedProminent
struct WelcomeView: View {
    @Bindable var store: PrefsStore
    @State private var page = 0
    @State private var cinExists = false
    @State private var activeTableID = CINTableProfile.defaultID
    @State private var installedProfiles: Set<String> = []
    var onDone: () -> Void

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if page == 0 {
                    tableIntroPage()
                } else if page == 1 {
                    welcomePage(
                        icon: "keyboard",
                        title: "加入輸入方式",
                        lines: [
                            "系統設定 → 鍵盤 → 輸入方式",
                            "點「+」→ 找到「繁體中文」→「Yabomish」",
                            "加入後即可從狀態列切換使用。",
                            "(若清單中找不到,請登出再登入一次)",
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
                    .font(.system(size: 14))
                if page > 0 {
                    Button("上一步") { withAnimation { page -= 1 } }
                        .font(.system(size: 14))
                }
                Spacer()
                HStack(spacing: 8) {
                    ForEach(0..<pageCount, id: \.self) { i in
                        Circle()
                            .fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: i == page ? 9 : 7, height: i == page ? 9 : 7)
                    }
                }
                Spacer()
                if page < pageCount - 1 {
                    Button("下一步") { withAnimation { page += 1 } }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                } else {
                    Button("開始使用") { onDone() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(minWidth: 560, minHeight: 540)
        .padding(12)
        .onAppear { detectCin() }
    }

    private var sharedTableDir: String {
        PrefsFileImporter.sharedDir(dataDirName: store.dataDirName)
    }

    private var activeProfile: CINTableProfile {
        CINTableProfile.profile(id: activeTableID) ?? .boshiamy
    }

    private func detectCin() {
        let base = sharedTableDir
        activeTableID = CINTableProfile.activeID(baseDir: base)
        installedProfiles = Set(CINTableProfile.all.filter { $0.isInstalled(baseDir: base) }.map(\.id))
        cinExists = installedProfiles.contains(activeProfile.id)
    }

    private func selectProfile(_ newID: String) {
        let base = sharedTableDir
        guard CINTableProfile.setActiveID(newID, baseDir: base) else { return }
        detectCin()
        DistributedNotificationCenter.default().post(
            name: .init("com.yabomish.reloadTables"), object: nil)
    }

    @ViewBuilder
    private func tableIntroPage() -> some View {
        VStack(spacing: 24) {
            Image(systemName: "doc.text")
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
            Text("選擇字表")
                .font(.title.bold())
            VStack(alignment: .leading, spacing: 12) {
                Text("首次使用請選擇字表並匯入自備 .cin（預設嘸蝦米 liu.cin）。")
                    .font(.system(size: 15))
                Text("可選倉頡三代／五代／速成、行列30、大易；字表只在本機編譯，不內建、不互相覆蓋。")
                    .font(.system(size: 15))
                    .lineSpacing(4)
            }
            .frame(maxWidth: 420)
            Picker("使用中字表", selection: $activeTableID) {
                ForEach(CINTableProfile.all, id: \.id) { profile in
                    Text("\(profile.displayName)\(installedProfiles.contains(profile.id) ? "（已匯入）" : "（未匯入）")")
                        .tag(profile.id)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: activeTableID) { _, newID in selectProfile(newID) }
            if cinExists {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                    Text("已偵測到 \(activeProfile.cinFileName)，可直接開始使用")
                        .font(.system(size: 14, weight: .medium))
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Color.green.opacity(0.12)))
            } else {
                Text("尚未匯入 \(activeProfile.cinFileName)；切換到 Yabomish 時會自動引導匯入。")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - P3 首次設定（真正寫入偏好的唯一頁）

    @ViewBuilder
    private func choicePage() -> some View {
        // ScrollView 保底:語料+AFM+模版+切換鍵+雙開關疊起來超過小窗高,
        // 低解析度/縮放顯示不截內容;macOS 精靈慣例不滾動,此為溢出保險
        ScrollView {
        VStack(spacing: 24) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
            Text("首次設定").font(.title.bold())

            VStack(alignment: .leading, spacing: 20) {
                #if !MINIMAL
                // 快速模版:只動「聯想+方向鍵」體驗組合——切換鍵是肌肉記憶,
                // 模版覆蓋會惹怒用戶。點了即套用,下方開關即時連動(同一 store binding)。
                VStack(alignment: .leading, spacing: 8) {
                    Text("快速模版").font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 10) {
                        templateButton("傳統純粹", "hand.raised", suggest: false, arrows: false)
                        templateButton("推薦", "star.fill", suggest: true, arrows: true)
                        templateButton("文書工作", "tablecells", suggest: true, arrows: false)
                    }
                }
                Divider()
                // 方案 C:lite SKU 消滅後,語料等級由精靈直選(寫 corpusVariant,
                // IM 首次下載即按此值;none=不下載,已裝語料照用)
                VStack(alignment: .leading, spacing: 8) {
                    Text("聯想語料").font(.system(size: 15, weight: .semibold))
                    Picker("聯想語料", selection: $store.corpusVariant) {
                        Text("基本款").tag("lite")
                        Text("全量").tag("full")
                        Text("暫不用").tag("none")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.large)
                    Text("基本款約 15MB;全量約 100MB 含 28 部專業詞典;暫不用=不下載,之後可在設定改")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                if #available(macOS 26.0, *) {
                    Divider()
                    Toggle(isOn: $store.afmSuggest) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("AFM 停頓補全").font(.system(size: 15, weight: .semibold))
                            Text("打字停頓時由系統小模型續寫句子;僅本機運算,可隨時關")
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }
                Divider()
                #endif
                VStack(alignment: .leading, spacing: 8) {
                    Text("中英切換鍵").font(.system(size: 15, weight: .semibold))
                    Picker("中英切換鍵", selection: $store.englishToggleKey) {
                        Text("Shift 快按").tag("shift")
                        Text("⇪ Caps").tag("capslock")
                        Text("兩者").tag("both")
                        Text("不用").tag("none")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.large)
                }
                #if !MINIMAL
                // nano 離線契約:無聯想引擎,兩個聯想開關在 MINIMAL 無消費者不顯示
                Divider()
                Toggle(isOn: $store.suggestEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("聯想輸入").font(.system(size: 15, weight: .semibold))
                        Text("打完字依上下文提示下一字;不習慣可關")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                Toggle(isOn: $store.arrowNavigateSuggest) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("方向鍵瀏覽聯想候選").font(.system(size: 15, weight: .semibold))
                        Text("關閉後方向鍵直接移游標——試算表、編輯器工作建議關")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                #endif
            }
            .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - P4 快捷鍵（變體分流:nano 不教編譯期不存在的功能）

    @ViewBuilder
    private func shortcutPage() -> some View {
        VStack(spacing: 24) {
            Image(systemName: "command")
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
            Text("常用快捷鍵").font(.title.bold())
            VStack(alignment: .leading, spacing: 12) {
                #if MINIMAL
                // variant-matrix: nano=單一繁中,無注音/拼音/同音字/聯想;
                // CommaCommandHelp 同款分流,兩教學面一致
                keyRow("Shift", "切換中/英文(預設,可改)")
                keyRow("Shift+Space", "全型模式（空白／數字／字母）")
                keyRow("Shift+*", "萬用字元")
                keyRow("Tab / 方向鍵", "翻頁選字")
                #else
                keyRow("Shift", "切換中/英文(預設,可改)")
                keyRow(",,ZH", "注音反查模式")
                keyRow("Shift+Space", "全型模式（空白／數字／字母）")
                keyRow("Shift+*", "萬用字元")
                keyRow("Tab / 方向鍵", "翻頁選字(預設,可改)")
                #endif
            }
            .frame(maxWidth: 420)
            Text("中英切換鍵可在「偏好設定 → 切換」調整，其餘設定亦可在偏好設定修改")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    #if !MINIMAL
    /// 模版膠囊:一次性套用(寫入 store),非持久綁定——用戶之後微調不脫離狀態
    @ViewBuilder
    private func templateButton(_ name: String, _ icon: String, suggest: Bool, arrows: Bool) -> some View {
        // 選中態判定:聯想關時方向鍵值無意義(它只瀏覽聯想),不列入比對——
        // 否則「傳統純粹」在 suggest=false/arrows=true 殘值下永不亮
        let isActive = store.suggestEnabled == suggest && (!suggest || store.arrowNavigateSuggest == arrows)
        // 無 return:@ViewBuilder 內明確 return 會禁用 result builder 語義(compiler warning)
        Button {
            withAnimation {
                store.suggestEnabled = suggest
                store.arrowNavigateSuggest = arrows
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(name)
                    .font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isActive ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isActive ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isActive ? 1.5 : 0.5)
            )
            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }
    #endif

    /// kbd 膠囊＋說明雙欄列
    @ViewBuilder
    private func keyRow(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 16) {
            Text(keys)
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 0.5)
                )
                .frame(minWidth: 130, alignment: .center)
            Text(desc)
                .font(.system(size: 15))
            Spacer()
        }
    }

    // MARK: - P1/P2 通用資訊頁

    @ViewBuilder
    private func welcomePage(icon: String, title: String, lines: [String], status: String? = nil) -> some View {
        VStack(spacing: 24) {
            Image(systemName: icon)
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.title.bold())
            VStack(alignment: .leading, spacing: 12) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                }
            }
            .frame(maxWidth: 400)
            if let status {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                    Text(status).font(.system(size: 14, weight: .medium))
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(
                    Capsule().fill(Color.green.opacity(0.12))
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
