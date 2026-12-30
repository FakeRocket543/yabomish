import SwiftUI

/// 頁面容器：置中限寬（系統設定式窄欄），全 tab 共用。
/// 取代各 tab 原本自寫的 ScrollView + VStack + .padding(20)。
struct SettingsPage<Content: View>: View {
    var maxWidth: CGFloat = 720
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Typo.sectionSpacing, content: content)
                .padding(20)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

/// 系統設定風格群組列容器：圓角底色 + 細邊框，內含多列（列間用 InsetDivider）。
/// 對應 macOS 系統設定的 grouped form section。
struct SettingsGroupBox<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0, content: content)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(.regularMaterial))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(Typo.strokeOff.opacity(0.6), lineWidth: 0.5))
    }
}

/// 群組列內的列間分隔線（對齊文字左緣，不穿越圖示）。
struct InsetDivider: View {
    var body: some View {
        Divider().padding(.leading, 44)
    }
}

/// 指引收合鈕：小 ⓘ，點擊開 popover 顯示說明文；短文（hover 可讀）同時附 tooltip。
/// 文字減量核心件——原本 inline 的 desc/footnote 全收進此鈕，列高回到單行。
struct InfoButton: View {
    let text: String
    @State private var showInfo = false

    var body: some View {
        Button { showInfo.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                // secondary 而非 tertiary:灰階列再乘 0.5 opacity 仍可辨識
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        // 命中區補到指標可點尺寸;圖示小但點擊範圍不應跟著小
        .padding(3)
        .contentShape(Rectangle())
        .frame(minWidth: 18, minHeight: 18)
        .popover(isPresented: $showInfo, arrowEdge: .bottom) {
            Text(text)
                .font(Typo.body)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: 300, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        // 長文 tooltip 會是一整片字牆,只給短文附 hover 氣泡
        .help(text.count <= 40 ? text : "")
        .accessibilityLabel("說明")
        .accessibilityHint(text)
    }
}

/// 系統設定式區塊：標題＋群組列盒＋可選註腳，間距貼近原生設定。
/// footnote 收進標題列的 ⓘ popover；disabledReason（動態狀態回饋）仍 inline 於盒下。
struct SettingsSection<Content: View>: View {
    var title: String? = nil
    var footnote: String? = nil
    /// 父開關 gate：非 nil 時群組盒灰階停用、盒下 inline 顯示原因（即時 computed，父開關一撥即時亮/灰）
    var disabledReason: String? = nil
    /// 首跑教學類引導(wizard 步驟指示)設 true:footnote 留 inline 不收 ⓘ——
    /// 初見使用者不知道要點鈕,程序性指示必須直接可見
    var footnoteInline: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if title != nil || (footnote != nil && !footnoteInline) {
                HStack(spacing: 6) {
                    if let title { SettingsHeader(title) }
                    if let footnote, !footnoteInline { InfoButton(text: footnote) }
                    Spacer(minLength: 0)
                }
            }
            SettingsGroupBox(content: content)
                .disabled(disabledReason != nil)
                .opacity(disabledReason != nil ? 0.5 : 1)
            if let footnote, footnoteInline { SettingsFootnote(footnote) }
            if let disabledReason { SettingsFootnote(disabledReason) }
        }
    }
}

/// 系統設定式區塊標題：純文字粗體小標（原生設定區塊不帶圖示、無分隔線）。
struct SettingsHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        // 15>body 14:原版 13 比內文還小,層級倒置——字級+字重雙對比才看得出誰管誰
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .padding(.leading, 12)
    }
}

/// 群組下方的說明註腳（系統設定慣用的小字灰說明）。
struct SettingsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(Typo.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
    }
}

/// 群組列內的單選列（系統設定式：選中列右側顯示勾選記號）。
/// 用於互斥選項——取代卡片網格，更接近原生設定。
struct ChoiceRow: View {
    let label: String
    var icon: String? = nil
    var desc: String? = nil
    let selected: Bool
    let action: () -> Void

    // 列本體用 onTapGesture 而非整列 Button——InfoButton 巢於 Button label 內時,
    // 命中測試行為不明確:點 ⓘ 可能誤觸整列選取(改掉設定)。HStack+tap 下內層 Button 穩定優先。
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? Typo.accent : .secondary)
                    .frame(width: 22)
            }
            HStack(spacing: 4) {
                Text(label).font(Typo.body)
                if let desc, !desc.isEmpty { InfoButton(text: desc) }
            }
            Spacer(minLength: 8)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Typo.accent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        // 補鍵盤可達:Button 改 HStack+tap 後 Full Keyboard Access 無法 focus/啟動
        .focusable()
        .onKeyPress(.space) { action(); return .handled }
        .onKeyPress(.return) { action(); return .handled }
        // children .ignore:列是單一無障礙按鈕;desc 併入 hint,VoiceOver 仍能聽到說明
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(desc ?? "")
        .accessibilityValue(selected ? "已選擇" : "未選擇")
        .accessibilityAddTraits(.isButton)
    }
}

/// 群組列內的 segmented 選擇列：短選項（2–4 個單詞）適用，最貼近原生設定。
struct SegmentedRow<Selection: Hashable>: View {
    let label: String
    @Binding var selection: Selection
    let options: [(Selection, String)]
    /// 父開關 gate：非 nil 時整列灰階停用、標題下顯示原因小字
    var disabledReason: String? = nil

    init(_ label: String, selection: Binding<Selection>,
         options: [(Selection, String)], disabledReason: String? = nil) {
        self.label = label
        self._selection = selection
        self.options = options
        self.disabledReason = disabledReason
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(Typo.body)
                if let disabledReason {
                    Text(disabledReason).font(Typo.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Picker("", selection: $selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)
            .disabled(disabledReason != nil)
            .accessibilityLabel(label)
            .accessibilityHint(disabledReason ?? "")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .opacity(disabledReason != nil ? 0.5 : 1)
    }
}

/// 單列開關：圖示 + 標題 + 右側 Toggle（系統設定標準列）。
/// desc 收進標題旁的 ⓘ popover（點擊）與 hover 氣泡；disabledReason 為動態狀態回饋，灰階時仍 inline 於標題下。
struct ToggleRow: View {
    let label: String
    let icon: String
    let desc: String
    var badge: String? = nil
    /// 父開關 gate：非 nil 時 Toggle 停用、整列淡化、標題下 inline 顯示原因
    var disabledReason: String? = nil
    @Binding var on: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(Typo.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                // firstTextBaseline:標題換行時 ⓘ 對齊首行而非垂直置中掉到兩行間
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(label).font(Typo.body)
                    if !desc.isEmpty { InfoButton(text: desc) }
                }
                if let disabledReason {
                    Text(disabledReason).font(Typo.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let badge {
                Text(badge).font(Typo.chipBadge).foregroundStyle(.secondary)
            }
            Toggle("", isOn: $on)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabledReason != nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .opacity(disabledReason != nil ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityHint(disabledReason.map { $0 + " — " + desc } ?? desc)
        .accessibilityValue(on ? "已啟用" : "已停用")
    }
}
