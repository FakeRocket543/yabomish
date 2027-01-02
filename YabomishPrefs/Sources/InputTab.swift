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
    @State private var activeTableID = CINTableProfile.defaultID
    @State private var installedProfiles: Set<String> = []
    @State private var cinSize: Int64 = 0
    @State private var leaderOverride: String?

    var body: some View {
        let _ = store.generation   // IM 選單／,,SG 等外部偏好變更時重繪
        SettingsPage {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("輸入字表", systemImage: "doc.badge.arrow.up").font(Typo.h2)
                        Text("預設嘸蝦米（liu.cin）。可另外匯入自備的倉頡三代／五代／速成、行列30、大易 .cin；不內建字表、不互相覆蓋，只在本機編譯使用。")
                            .font(Typo.body).foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Text("使用中字表").font(Typo.caption)
                            Picker("", selection: $activeTableID) {
                                ForEach(CINTableProfile.all, id: \.id) { profile in
                                    Text("\(profile.displayName)\(installedProfiles.contains(profile.id) ? "（已匯入）" : "（未匯入）")")
                                        .tag(profile.id)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .onChange(of: activeTableID) { _, newID in selectTable(newID) }
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            Button {
                                // FIX: .cin is not a system-recognized UTType.
                                // Use broad types [.plainText, .data] + allowsOtherFileTypes.
                                NSApp.activate(ignoringOtherApps: true)
                                let panel = NSOpenPanel()
                                panel.allowedContentTypes = [.plainText, .data]
                                panel.allowsOtherFileTypes = true
                                panel.message = "選擇\(activeProfile.displayName)字表（.cin）或擴充表（.txt）"
                                guard panel.runModal() == .OK, let url = panel.url else { return }
                                importTable(from: url)
                            } label: {
                                Label("匯入 \(activeProfile.displayName) 字表⋯", systemImage: "folder.badge.plus")
                            }
                            Spacer()
                            Text(cinStatusText).font(Typo.caption).foregroundStyle(.secondary)
                        }
                        if CINTableProfile.supportsCommandLeaderOverride(activeProfile) {
                            HStack(spacing: 8) {
                                Text("命令前綴").font(Typo.caption)
                                Menu(currentCommandLeader) {
                                    ForEach(CINTableProfile.availableCommandLeaders(for: activeProfile), id: \.self) { leader in
                                        Button("\(leader)\(leader == activeProfile.commandLeader ? "（預設）" : "")") {
                                            selectCommandLeader(leader)
                                        }
                                    }
                                    if leaderOverride != nil {
                                        Divider()
                                        Button("恢復預設 \(activeProfile.commandLeader)") {
                                            selectCommandLeader(activeProfile.commandLeader)
                                        }
                                    }
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                Spacer()
                                Text("需與字表字碼不衝突；嘸蝦米／倉頡固定 ,,")
                                    .font(Typo.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(activeProfile.detail + "；匯入或切換後輸入法會自動重載。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                    .padding(4)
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

                // ── 本機 MCP 工具伺服器（#107；只綁 localhost，手動啟用）──
                McpSettingsSection(store: store)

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

    private var activeProfile: CINTableProfile {
        CINTableProfile.profile(id: activeTableID) ?? .boshiamy
    }

    private var cinStatusText: String {
        guard installedProfiles.contains(activeProfile.id) else { return "尚未匯入" }
        return cinSize > 0 ? "已匯入 \(PrefsFileImporter.formatBytes(cinSize))" : "已編譯"
    }

    private var currentCommandLeader: String {
        leaderOverride ?? activeProfile.commandLeader
    }

    private func refreshCinState() {
        let base = sharedDir
        activeTableID = CINTableProfile.activeProfile(baseDir: base).id
        installedProfiles = Set(CINTableProfile.all.filter { $0.isInstalled(baseDir: base) }.map(\.id))
        leaderOverride = CINTableProfile.commandLeaderOverride(profileID: activeProfile.id, baseDir: base)
        let path = activeProfile.cinPath(baseDir: base)
        cinSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func selectCommandLeader(_ leader: String) {
        do {
            try CINTableProfile.setCommandLeaderOverride(
                leader == activeProfile.commandLeader ? nil : leader,
                profileID: activeProfile.id, baseDir: sharedDir)
            refreshCinState()
            DistributedNotificationCenter.default().post(
                name: .init("com.yabomish.reloadTables"), object: nil)
        } catch {
            importResult = ImportResult(success: false, message: error.localizedDescription)
        }
    }

    private func selectTable(_ newID: String) {
        let base = sharedDir
        guard CINTableProfile.activeID(baseDir: base) != newID else { return }
        guard CINTableProfile.setActiveID(newID, baseDir: base) else {
            importResult = ImportResult(success: false, message: "無法切換字表：\(newID)")
            return
        }
        refreshCinState()
        DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
    }

    /// 匯入字表／擴充表：.cin 寫入目前選定字表的獨立路徑，不覆蓋嘸蝦米的 liu.cin；
    /// 擴充表放入 tables/ 保留原檔名（CINTable.loadExtras 逐一把 *.txt 疊加上去）。
    private func importTable(from url: URL) {
        let outcome = PrefsFileImporter.importTable(from: url, sharedDir: sharedDir,
                                                    profile: activeProfile)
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
