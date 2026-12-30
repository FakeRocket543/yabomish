#if !MINIMAL
import SwiftUI
import AppKit

struct ContextBar: View {
    @Bindable var store: PrefsStore
    @State private var profiles: [ContextProfile] = []
    @State private var showAdd = false
    @State private var deleteTarget: ContextProfile?
    @State private var editTarget: ContextProfile?
    @State private var importAlert: String?

/// 膠囊底層：glass=true 且 macOS 26+ → Liquid Glass（選中帶 accent 染色）；
/// 否則回落原本的純色底＋描邊。
private struct PillSurface: ViewModifier {
    let selected: Bool
    let glass: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), glass {
            if selected {
                content.glassEffect(.regular.tint(Typo.accent.opacity(0.45)).interactive(), in: .capsule)
            } else {
                content.glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            content
                .background(selected ? Typo.accent.opacity(0.25) : Color.primary.opacity(0.06))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Typo.accent : Color.clear, lineWidth: 1.5))
        }
    }
}

    // New profile form
    @State private var newName = ""
    @State private var newCode = ""
    @State private var newIcon = "bubble.left"
    /// 「複製⋯」建立的模板：只改名稱／圖示／命令碼，其餘欄位沿用來源語境。
    @State private var templateToCopy: ContextProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(profiles) { p in
                        HStack(spacing: 0) {
                            Button {
                                applyProfile(p)
                            } label: {
                                HStack(spacing: 4) {
                                    profileIcon(p.icon).font(Typo.caption)
                                    Text(p.name).font(Typo.caption)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .modifier(PillSurface(selected: store.currentContext == p.code,
                                                      glass: store.visualEffects == "full"))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("編輯⋯") { editTarget = p }
                                Button("複製⋯") { copyProfile(p) }
                                Divider()
                                Button("刪除「\(p.name)」", role: .destructive) { deleteTarget = p }
                            }
                            Menu {
                                Button("編輯⋯") { editTarget = p }
                                Button("複製⋯") { copyProfile(p) }
                                Divider()
                                Button("刪除「\(p.name)」", role: .destructive) { deleteTarget = p }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 8)
                                    .contentShape(Rectangle())
                            }
                            .menuStyle(.borderlessButton)
                            .accessibilityLabel("\(p.name)的操作")
                        }
                    }
                    if profiles.count < ContextProfile.maxProfiles {
                        Button {
                            templateToCopy = nil
                            showAdd = true
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "plus").font(.caption)
                                Text("新增").font(Typo.caption)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .modifier(PillSurface(selected: false,
                                                glass: store.visualEffects == "full"))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 12) {
                Text(",,X + 碼切換").font(Typo.caption).foregroundStyle(.secondary)
                Spacer()
                Button("重置") { resetContext() }.font(Typo.caption)
                Button("匯入⋯") { importProfile() }.font(Typo.caption)
                Button("匯出⋯") { exportProfile() }.font(Typo.caption)
                    .disabled(store.currentContext == nil)
            }
        }
        .onAppear { reload() }
        // #39：IM 端（,,SG／,,X）改設定時重讀 profiles；讀 generation 讓通知能驅動重繪
        .onChange(of: store.generation) { _, _ in reload() }
        .alert("確定刪除「\(deleteTarget?.name ?? "")」？", isPresented: Binding(
            get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("刪除", role: .destructive) {
                if let t = deleteTarget {
                    t.delete()
                    if store.currentContext == t.code { store.currentContext = nil }
                    reload()
                }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("匯入結果", isPresented: Binding(
            get: { importAlert != nil }, set: { if !$0 { importAlert = nil } }
        )) { Button("好") {} } message: { Text(importAlert ?? "") }
        .sheet(isPresented: $showAdd) { addSheet }
        .sheet(item: $editTarget) { p in
            ContextProfileEditor(profile: p, isActive: store.currentContext == p.code) { updated in
                if store.currentContext == updated.code { applyProfile(updated) }
                reload()
            }
        }
    }

    private var addSheet: some View {
        VStack(spacing: 12) {
            Text("新增語境").font(Typo.h2)
            HStack {
                Text("Icon").frame(width: 60, alignment: .leading)
                TextField("圖示名稱", text: $newIcon).textFieldStyle(.roundedBorder).frame(width: 90)
            }
            HStack {
                Text("名稱").frame(width: 60, alignment: .leading)
                TextField("如：工作模式", text: $newName).textFieldStyle(.roundedBorder)
            }
            HStack {
                Text("命令碼").frame(width: 60, alignment: .leading)
                TextField("2 字母", text: $newCode).textFieldStyle(.roundedBorder).frame(width: 80)
                    .font(Typo.bodyMono)
                Text("→ ,,X\(newCode.uppercased())").font(Typo.caption).foregroundStyle(.secondary)
            }
            if let err = validateNew() {
                Text(err).font(Typo.caption).foregroundStyle(Typo.warning)
            }
            HStack {
                Button("取消") { showAdd = false }
                Spacer()
                Button("建立") {
                    var p: ContextProfile
                    if let template = templateToCopy {
                        p = template
                        p.name = newName
                        p.icon = newIcon
                        p.code = newCode.lowercased()
                    } else {
                        p = ContextProfile.snapshotCurrent(name: newName, icon: newIcon, code: newCode.lowercased())
                        p.inputMode = "t"
                    }
                    p.save()
                    showAdd = false; newName = ""; newCode = ""; newIcon = "bubble.left"; templateToCopy = nil
                    reload()
                }
                .disabled(validateNew() != nil)
            }
        }
        .padding(20).frame(width: 320)
    }

    @ViewBuilder
    private func profileIcon(_ name: String) -> some View {
        if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            Image(systemName: name)
        } else {
            Text(name)
        }
    }

    private func validateNew() -> String? {
        let c = newCode.lowercased()
        if newName.isEmpty { return "請輸入名稱" }
        if c.count != 2 { return "命令碼需 2 字母" }
        if !ContextProfile.isValidCode(c) { return "命令碼限小寫英文 a-z" }
        if ContextProfile.reservedCodes.contains(c) { return "此碼為系統保留" }
        if profiles.contains(where: { $0.code == c }) { return "此碼已被使用" }
        return nil
    }

    private func applyProfile(_ p: ContextProfile) {
        // #40：點語境 chip 也要套用 inputMode（,,X 有）— 先寫 transient key，
        // 由 IM 端 refreshSnapshot 排空套用
        store.setPendingInputMode(p.inputMode)
        store.suggestEnabled = p.suggestEnabled
        store.suggestStrategy = p.suggestStrategy
        store.suggestLayerOrder = p.suggestLayerOrder ?? []   // FEAT-004：語境的完整順序（舊語境為空）
        store.charSuggest = p.charSuggest
        store.wordCorpus = p.wordCorpus
        store.regionVariant = p.regionVariant
        store.fuzzyMatch = p.fuzzyMatch
        store.autoCommit = p.autoCommit
        store.domainOrder = p.domainOrder
        for d in DomainData.allDomains { store.setDomainEnabled(d.id, false) }
        for (key, val) in p.domainEnabled { store.setDomainEnabled(key, val) }
        store.currentContext = p.code
    }

    private func resetContext() {
        if let p = ContextProfile.load(code: "df") { applyProfile(p) }
        else { store.currentContext = nil }
    }

    private func copyProfile(_ p: ContextProfile) {
        guard profiles.count < ContextProfile.maxProfiles else { return }
        templateToCopy = p
        newName = p.name + " 副本"
        newIcon = p.icon
        newCode = ""
        showAdd = true
    }

    private func reload() {
        ContextProfile.createDefaults()
        profiles = ContextProfile.loadAll().sorted {
            let order = ["df", "tw", "ch", "tc"]
            let a = order.firstIndex(of: $0.code) ?? Int.max
            let b = order.firstIndex(of: $1.code) ?? Int.max
            return a == b ? $0.code < $1.code : a < b
        }
    }

    private func exportProfile() {
        guard let code = store.currentContext, let p = ContextProfile.load(code: code),
              let data = try? JSONEncoder().encode(p) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "yabomish_語境_\(p.name).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }

    private func importProfile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let p = try? JSONDecoder().decode(ContextProfile.self, from: data) else { return }
        // #12：code 直接拼路徑；匯入路徑也要過消毒＋保留碼檢查
        guard ContextProfile.isValidCode(p.code) else {
            importAlert = "命令碼「\(p.code)」無效（需 2 個小寫字母）"; return
        }
        if ContextProfile.reservedCodes.contains(p.code) {
            importAlert = "命令碼「\(p.code)」為系統保留，不可使用"; return
        }
        if profiles.contains(where: { $0.code == p.code }) {
            importAlert = "命令碼「\(p.code)」已存在，請先刪除再匯入"; return
        }
        if profiles.count >= ContextProfile.maxProfiles {
            importAlert = "已達上限 \(ContextProfile.maxProfiles) 組"; return
        }
        p.save(); reload()
        importAlert = "已匯入「\(p.name)」"
    }
}
#endif
