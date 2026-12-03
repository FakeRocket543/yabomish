#if !MINIMAL
import SwiftUI
import AppKit

struct ContextProfileEditor: View {
    let profile: ContextProfile
    let isActive: Bool
    var onSave: (ContextProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var icon: String = ""
    @State private var inputMode: String = "t"
    @State private var regionVariant: String = "tw"
    @State private var suggestEnabled: Bool = true
    @State private var suggestStrategy: String = "general"
    @State private var charSuggest: Bool = true
    @State private var wordCorpus: String = "wiki"
    @State private var fuzzyMatch: Bool = true
    @State private var autoCommit: Bool = false
    @State private var enabledDomains: Set<String> = []
    @State private var workingOrder: [String] = []
    @State private var domainQuery = ""
    @State private var errorText: String?

    private static let modeOptions: [(String, String)] = [
        ("t", "繁中"), ("s", "簡中"), ("sp", "速打"), ("sl", "慢打"),
        ("ts", "繁→簡"), ("st", "簡→繁"), ("j", "日文"),
    ]
    private static let regionOptions: [(String, String)] = [("tw", "台灣"), ("cn", "中國")]
    private static let strategyOptions: [(String, String)] = [("general", "一般"), ("domain", "專業")]
    private static let corpusOptions: [(String, String)] = [("wiki", "維基百科"), ("moedict", "萌典"), ("news", "新聞")]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                Text("編輯語境 —").font(Typo.h2)
                profileIcon(icon).font(Typo.h2)
                Text(name).font(Typo.h2)
            }

            GroupBox("基本") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("圖示"); TextField("SF Symbol", text: $icon)
                        Text("名稱"); TextField("名稱", text: $name)
                    }
                    GridRow {
                        Text("命令碼"); Text(profile.code).font(Typo.bodyMono).foregroundStyle(.secondary)
                    }
                }
            }

            GroupBox("輸入") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("模式"); Picker("", selection: $inputMode) {
                            ForEach(Self.modeOptions, id: \.0) { Text($0.1).tag($0.0) }
                        }.labelsHidden().pickerStyle(.menu)
                        Text("地區"); Picker("", selection: $regionVariant) {
                            ForEach(Self.regionOptions, id: \.0) { Text($0.1).tag($0.0) }
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                    GridRow {
                        Toggle("鄰鍵容錯", isOn: $fuzzyMatch)
                        Toggle("自動送字", isOn: $autoCommit)
                    }
                }
            }

            GroupBox("聯想") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Toggle("聯想系統", isOn: $suggestEnabled)
                        Toggle("字級聯想", isOn: $charSuggest)
                    }
                    GridRow {
                        Text("策略"); Picker("", selection: $suggestStrategy) {
                            ForEach(Self.strategyOptions, id: \.0) { Text($0.1).tag($0.0) }
                        }.labelsHidden().pickerStyle(.segmented)
                        Text("詞級語料"); Picker("", selection: $wordCorpus) {
                            ForEach(Self.corpusOptions, id: \.0) { Text($0.1).tag($0.0) }
                        }.labelsHidden().pickerStyle(.menu)
                    }
                }
            }

            GroupBox("詞庫") {
                TextField("搜尋詞庫", text: $domainQuery)
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredDomains) { d in
                            Toggle(isOn: Binding(
                                get: { enabledDomains.contains(d.id) },
                                set: { if $0 { enabledDomains.insert(d.id) } else { enabledDomains.remove(d.id) } }
                            )) {
                                HStack(spacing: 6) {
                                    Image(systemName: d.icon).frame(width: 16)
                                    Text(d.label).font(Typo.body)
                                    Text(d.desc).font(Typo.caption).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
                .frame(height: 180)
            }

            if let errorText {
                Text(errorText).font(Typo.caption).foregroundStyle(Typo.error)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("儲存") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { load() }
    }

    @ViewBuilder
    private func profileIcon(_ name: String) -> some View {
        if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            Image(systemName: name)
        } else {
            Text(name)
        }
    }

    private var filteredDomains: [DomainEntry] {
        let q = domainQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return DomainData.allDomains }
        return DomainData.allDomains.filter {
            $0.label.localizedCaseInsensitiveContains(q) || $0.desc.localizedCaseInsensitiveContains(q)
        }
    }

    private func load() {
        name = profile.name
        icon = profile.icon
        inputMode = profile.inputMode
        regionVariant = profile.regionVariant
        suggestEnabled = profile.suggestEnabled
        suggestStrategy = profile.suggestStrategy
        charSuggest = profile.charSuggest
        wordCorpus = profile.wordCorpus
        fuzzyMatch = profile.fuzzyMatch
        autoCommit = profile.autoCommit
        enabledDomains = Set(profile.domainEnabled.filter(\.value).map(\.key))
        workingOrder = profile.domainOrder
        errorText = nil
    }

    /// 空名／非法圖示即時 inline 提示（命令碼不可改，顯示既有值）
    private func validate() -> String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "請輸入名稱" }
        return nil
    }

    private func save() {
        if let err = validate() { errorText = err; return }
        var p = profile
        p.name = name
        p.icon = icon
        p.inputMode = inputMode
        p.regionVariant = regionVariant
        p.suggestEnabled = suggestEnabled
        p.suggestStrategy = suggestStrategy
        // 策略被改過時，原本保存的完整順序不再對應，清掉讓新策略生效（FEAT-004）
        if suggestStrategy != profile.suggestStrategy { p.suggestLayerOrder = nil }
        p.charSuggest = charSuggest
        p.wordCorpus = wordCorpus
        p.fuzzyMatch = fuzzyMatch
        p.autoCommit = autoCommit
        // #27：沿用已存的 domainOrder（僅留仍啟用的），新啟用的領域依 catalog 順序附加 —
        // 不以目錄序重建，避免改個名字就把使用者拖好的優先序洗掉
        let stillEnabled = workingOrder.filter { enabledDomains.contains($0) }
        let newlyEnabled = DomainData.allDomains.map(\.id).filter { enabledDomains.contains($0) && !stillEnabled.contains($0) }
        p.domainOrder = stillEnabled + newlyEnabled
        p.domainEnabled = Dictionary(uniqueKeysWithValues: DomainData.allDomains.map { ($0.id, enabledDomains.contains($0.id)) })
        p.save()
        onSave(p)
        dismiss()
    }
}
#endif
