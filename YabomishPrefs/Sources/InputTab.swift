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

    var body: some View {
        let _ = store.generation   // IM 選單／,,SG 等外部偏好變更時重繪
        SettingsPage {
                // CIN import — 已匯入時塌成一行狀態列
                if cinImported && !showImportForm {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Typo.success)
                        Text("已匯入 liu.cin（\(PrefsFileImporter.formatBytes(cinSize))）").font(Typo.body)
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
                WordQuickSettingsSection(store: store)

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
        let size = PrefsFileImporter.cinSize(inSharedDir: sharedDir)
        cinImported = size > 0
        cinSize = size
        if cinImported { showImportForm = false }
    }

    private func importTable(from url: URL) {
        let outcome = PrefsFileImporter.importTable(from: url, sharedDir: sharedDir)
        importResult = outcome.result
        if outcome.cinChanged { refreshCinState() }
    }

    private var sharedDir: String {
        PrefsFileImporter.sharedDir(dataDirName: store.dataDirName)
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
