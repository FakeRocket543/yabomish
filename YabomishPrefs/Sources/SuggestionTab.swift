#if !MINIMAL
import SwiftUI
import Foundation


private struct SuggestLayer: Identifiable {
    let id: String
    let label: String
    let icon: String
    let desc: String
}

private let allLayers = [
    SuggestLayer(id: "word", label: "詞級語料", icon: "text.book.closed", desc: "萌典/維基/新聞"),
    SuggestLayer(id: "domain", label: "詞庫", icon: "books.vertical", desc: "專業詞典聯想"),
    SuggestLayer(id: "char", label: "字級聯想", icon: "character.textbox", desc: "bigram / trigram"),
    SuggestLayer(id: "emoji", label: "Emoji 聯想", icon: "face.smiling", desc: "依最後送字聯想"),
]

/// 聯想頁：開關、語境切換、層順序、語料來源、用詞習慣。
/// 詞庫清單已獨立為「一般詞庫」「專業詞庫」兩頁。
struct SuggestionTab: View {
    @Bindable var store: PrefsStore
    @State private var layerOrder: [SuggestLayer] = []
    @State private var showResetConfirm = false

    var body: some View {
        SettingsPage {
            SettingsSection(title: "聯想輸入",
                            footnote: "「聯想候選窗停留秒數」套用一般聯想與英文 next-word：候選窗顯示後經過指定秒數自動收起（0＝不清除）；不影響 AFM。") {
                ToggleRow(label: "聯想輸入", icon: "lightbulb",
                          desc: "送字後推薦候選",
                          on: $store.suggestEnabled)
                InsetDivider()
                SegmentedRow("聯想語料", selection: $store.corpusVariant,
                    options: [("lite", "基本款"), ("full", "全量"), ("none", "暫不用")])
                InsetDivider()
                ToggleRow(label: "方向鍵瀏覽聯想候選", icon: "arrow.up.arrow.down",
                          desc: "打完字聯想候選顯示中,方向鍵用來瀏覽候選(預設開)。關閉後方向鍵直接穿給 app 並關掉候選窗——試算表、編輯器移游標不再被劫;數字鍵選字與滑鼠點選不受影響",
                          disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入",
                          on: $store.arrowNavigateSuggest)
                InsetDivider()
                ToggleRow(label: "聯想預先反白", icon: "highlighter",
                          desc: "反白聯想列第一個候選（預設關）",
                          disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入",
                          on: $store.suggestPreselect)
                InsetDivider()
                timedSliderRow(
                    label: "聯想候選窗停留秒數",
                    value: $store.suggestDisplayTimeout,
                    range: 0.0...10.0,
                    step: 0.5,
                    presets: [(0.0, "不清除"), (3.0, "3 秒"), (6.0, "6 秒"), (10.0, "10 秒")],
                    format: { $0 <= 0.001 ? "不清除" : String(format: "%.1f 秒", $0) },
                    disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入")
            }

            SettingsSection(title: "AFM 停頓補全",
                            footnote: "獨立於「聯想輸入」的停頓補全開關：停頓指定秒數後由系統小模型續寫／建議下一句（需 macOS 26，僅本機）。「AFM 建議顯示秒數」只影響 AFM（0＝不清除）。") {
                ToggleRow(label: "AFM 停頓補全", icon: "sparkles",
                          desc: "停頓指定秒數後由系統小模型續寫（預設關；需 macOS 26，僅本機）",
                          on: $store.afmSuggest)
                InsetDivider()
                ToggleRow(label: "AFM 下一句建議", icon: "text.append",
                          desc: "改建議下一句開頭（與續寫互斥，同開時優先）",
                          disabledReason: store.afmSuggest ? nil : "需開啟 AFM 停頓補全",
                          on: $store.afmNextSentence)
                InsetDivider()
                ToggleRow(label: "AFM 英文續寫", icon: "character.cursor.ibeam",
                          desc: "英數模式停頓後以英文續寫（預設關；打字中不搶候選窗，停頓且組字已空才觸發）",
                          disabledReason: store.afmSuggest ? nil : "需開啟 AFM 停頓補全",
                          on: $store.afmInEnglishMode)
                InsetDivider()
                SegmentedRow("AFM 候選數", selection: Binding(
                    get: { String(store.afmCandidateCount) },
                    set: { store.afmCandidateCount = Int($0) ?? 2 }),
                    options: [("1", "1 條"), ("2", "2 條"), ("3", "3 條")],
                    disabledReason: store.afmSuggest ? nil : "需開啟 AFM 停頓補全")
                InsetDivider()
                timedSliderRow(
                    label: "AFM 停頓秒數",
                    value: $store.afmPauseSeconds,
                    range: 0.5...10.0,
                    step: 0.1,
                    presets: [(0.6, "0.6 秒"), (1.2, "1.2 秒"), (2.0, "2.0 秒")],
                    format: { String(format: "%.1f 秒", $0) },
                    disabledReason: store.afmSuggest ? nil : "需開啟 AFM 停頓補全")
                InsetDivider()
                timedSliderRow(
                    label: "AFM 建議顯示秒數",
                    value: $store.afmDisplayTimeout,
                    range: 0.0...10.0,
                    step: 0.5,
                    presets: [(0.0, "不清除"), (3.0, "3 秒"), (6.0, "6 秒"), (10.0, "10 秒")],
                    format: { $0 <= 0.001 ? "不清除" : String(format: "%.1f 秒", $0) },
                    disabledReason: store.afmSuggest ? nil : "需開啟 AFM 停頓補全")
            }

            SettingsSection(title: "語境切換",
                            footnote: "點擊切換 ｜ 右鍵或 ⋯ 編輯或複製 ｜ 輸入法中 ,,X + 碼 切換（如 ,,XTW）。,,XRS 重置為預設 ｜ ,,XS 儲存當前設定 ｜ ,,XI 顯示當前語境",
                            disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入") {
                ContextBar(store: store)
                    .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "聯想層順序",
                            footnote: "上下拖放調整優先順序；Emoji 排最前時一定看得到，排其餘位置則文字聯想優先、聯想列有空位才顯示。",
                            disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入") {
                ForEach(Array(layerOrder.enumerated()), id: \.element.id) { i, layer in
                    if i > 0 { InsetDivider() }
                    layerRow(layer, index: i)
                }
            }

            SettingsSection(title: "詞級語料來源",
                            footnote: "三擇一,影響詞級聯想來源。萌典:教育部詞組(條目嚴謹);維基:維基百科斷詞(新詞專有名詞多);新聞:台灣新聞斷詞(貼近日常用語)。",
                            disabledReason: store.suggestEnabled ? nil : "需開啟聯想輸入") {
                ChoiceRow(label: "萌典", icon: "character.book.closed",
                          desc: "教育部詞組",
                          selected: store.wordCorpus == "moedict") { store.wordCorpus = "moedict" }
                InsetDivider()
                ChoiceRow(label: "維基", icon: "globe.asia.australia",
                          desc: "維基百科斷詞",
                          selected: store.wordCorpus == "wiki") { store.wordCorpus = "wiki" }
                InsetDivider()
                ChoiceRow(label: "新聞", icon: "newspaper",
                          desc: "台灣新聞斷詞",
                          selected: store.wordCorpus == "news") { store.wordCorpus = "news" }
            }

            SettingsSection(title: "用詞習慣",
                            footnote: "影響候選排序權重，偏向所選地區的慣用詞。") {
                SegmentedRow("地區", selection: $store.regionVariant,
                             options: [("tw", "臺灣用詞"), ("cn", "中式用詞")])
            }

            HStack {
                Button("重置聯想策略與語料⋯") { showResetConfirm = true }
                Spacer()
            }
        }
        .onAppear { loadOrder() }
        // #39：IM 端（,,SG／,,X）改設定時重讀排序；讀 generation 讓通知能驅動重繪
        .onChange(of: store.generation) { _, _ in loadOrder() }
        .alert("確定重置聯想策略與語料？", isPresented: $showResetConfirm) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { resetDefaults() }
        }
    }

    // MARK: - AFM timing slider + preset row

    /// 滑桿（0.5–10 秒；建議顯示另有 0=不清除）與數字預設按鈕並存。
    private func timedSliderRow(label: String,
                                value: Binding<Double>,
                                range: ClosedRange<Double>,
                                step: Double,
                                presets: [(Double, String)],
                                format: @escaping (Double) -> String,
                                disabledReason: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(Typo.body)
                    if let disabledReason {
                        Text(disabledReason).font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(format(value.wrappedValue)).font(Typo.bodyMono).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Slider(value: value, in: range, step: step)
                    .disabled(disabledReason != nil)
                Stepper("", value: value, in: range, step: step)
                    .labelsHidden()
                    .disabled(disabledReason != nil)
            }
            HStack(spacing: 6) {
                ForEach(presets.indices, id: \.self) { index in
                    let preset = presets[index]
                    let selected = abs(value.wrappedValue - preset.0) < 0.001
                    Button(preset.1) { value.wrappedValue = preset.0 }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(selected ? Color.accentColor : Color.gray)
                        .disabled(disabledReason != nil)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .opacity(disabledReason != nil ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(format(value.wrappedValue))
        .accessibilityHint(disabledReason ?? "")
    }

    // MARK: - Layer row (drag-reorderable)

    @ViewBuilder
    private func layerRow(_ layer: SuggestLayer, index: Int) -> some View {
        let canToggle = layer.id == "char" || layer.id == "emoji"
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: layer.icon)
                .font(.system(size: 15))
                .foregroundStyle(Typo.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(layer.label).font(Typo.body)
                Text(layer.desc).font(Typo.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("\(index + 1)")
                .font(Typo.cardBadge)
                .foregroundStyle(.tertiary)
                .frame(width: 20, alignment: .trailing)
            if canToggle {
                Toggle("", isOn: layer.id == "char" ? $store.charSuggest : $store.emojiSuggest)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .draggable(layer.id)
        .dropDestination(for: String.self) { items, location in
            guard let draggedID = items.first,
                  let src = layerOrder.firstIndex(where: { $0.id == draggedID }),
                  src != index else { return false }
            // 落點在列上半 → 插到該列前；下半 → 插到該列後
            let dest = location.y > 18 ? index + 1 : index
            let item = layerOrder.remove(at: src)
            layerOrder.insert(item, at: min(layerOrder.count, dest > src ? dest - 1 : dest))
            saveStrategy()
            return true
        }
        .contextMenu {
            Button("上移") { moveLayer(layer.id, by: -1) }
            Button("下移") { moveLayer(layer.id, by: 1) }
        }
        .accessibilityAction(named: "上移") { moveLayer(layer.id, by: -1) }
        .accessibilityAction(named: "下移") { moveLayer(layer.id, by: 1) }
    }

    /// 鍵盤／VoiceOver 移動聯想層（拖放的等價路徑）
    private func moveLayer(_ id: String, by delta: Int) {
        guard let src = layerOrder.firstIndex(where: { $0.id == id }) else { return }
        let dest = min(layerOrder.count - 1, max(0, src + delta))
        guard dest != src else { return }
        layerOrder.move(fromOffsets: IndexSet(integer: src), toOffset: dest > src ? dest + 1 : dest)
        saveStrategy()
    }

    // MARK: - Load / Apply / Reset

    private func loadOrder() {
        // FEAT-004：有合法的已保存完整順序就用它，否則由舊策略與 emojiFirst 推導（與 IM 端相同）
        let order = SuggestionLayerOrder.resolve(saved: store.suggestLayerOrder,
                                                 strategy: store.suggestStrategy,
                                                 emojiFirst: store.emojiFirst)
        let lookup = Dictionary(uniqueKeysWithValues: allLayers.map { ($0.id, $0) })
        layerOrder = order.compactMap { lookup[$0] }
    }

    private func saveStrategy() {
        let ids = layerOrder.map(\.id)
        // 舊鍵照常寫入，讓舊版 IM 仍有合理的策略與 emoji 位置。
        // 順序：先寫舊策略（setter 會清掉已保存的完整順序），再寫完整順序。
        let legacy = SuggestionLayerOrder.legacyKeys(for: ids)
        store.suggestStrategy = legacy.strategy
        store.emojiFirst = legacy.emojiFirst
        store.suggestLayerOrder = ids
    }

    private func resetDefaults() {
        store.suggestStrategy = "general"
        store.wordCorpus = "wiki"
        store.charSuggest = true
        store.emojiSuggest = true
        store.emojiFirst = true
        store.suggestLayerOrder = []   // 清掉完整順序，回到預設推導
        store.regionVariant = "tw"
        // #28：重置也要寫回 defaults — [] 即 catalog 預設序（詞庫頁載入時以 catalog 為準）
        store.domainOrder = []
        loadOrder()
    }
}
#endif
