import SwiftUI

/// 翻譯頁：系統翻譯（,,TR）目標語言、自定義別名與內建後綴速查。
/// 原本散在「輸入」分頁，集中到獨立分頁避免和輸入功能混在一起。
struct TranslationTab: View {
    @Bindable var store: PrefsStore

    var body: some View {
        let _ = store.generation   // 外部（,,TR／CLI）改偏好時同步重繪
        let customCommands = store.translationCustomCommands
        SettingsPage {
            SettingsSection(
                title: "系統翻譯",
                footnote: "輸入 ,,TR + Space 翻譯剪貼簿文字；可在指令後接語言（,,TRen／,,TRus／,,TRtw／,,TRcn／,,TRja）單次指定目標，不改設定；下方可新增自定義別名（,,TR<別名>）。使用 macOS 26 以上的系統本機翻譯與已安裝語言包，不會自動下載或上傳。"
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "globe")
                        .font(.system(size: 15))
                        .foregroundStyle(Typo.accent)
                        .frame(width: 22)
                    Text("目標語言").font(Typo.body)
                    Spacer(minLength: 8)
                    Picker("", selection: $store.translationTargetLanguage) {
                        ForEach(TranslationSupport.targets, id: \.code) { target in
                            Text(target.label).tag(target.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    .accessibilityLabel("翻譯目標語言")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                InsetDivider()
                HStack(spacing: 10) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 15))
                        .foregroundStyle(Typo.accent)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("使用方式").font(Typo.body)
                        Text("先複製文字，再輸入 ,,TR + Space；預設翻成上方目標語言。")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            TranslationCommandsSection(store: store)

            SettingsSection(
                title: "指令後綴速查",
                footnote: "在 ,,TR 後直接接下列別名，單次指定目標語言，不改上方目標語言設定。自定義別名優先於內建別名。"
            ) {
                ForEach(Array(Self.quickSuffixes.enumerated()), id: \.element) { i, suffix in
                    if i > 0 { InsetDivider() }
                    HStack(spacing: 10) {
                        Text(suffix.isEmpty ? ",,TR" : ",,TR\(suffix)")
                            .font(Typo.bodyMono)
                            .frame(width: 86, alignment: .leading)
                        Spacer(minLength: 8)
                        Text(Self.quickSuffixLabel(suffix, customCommands: customCommands))
                            .font(Typo.body)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(suffix.isEmpty ? ",,TR 使用上方目標語言"
                                                       : ",,TR\(suffix) \(Self.quickSuffixLabel(suffix, customCommands: customCommands))")
                }
            }
        }
    }

    /// 精選常用後綴；實際解析仍由 `TranslationSupport.commandTarget` 單一負責。
    private static let quickSuffixes = ["", "tw", "cn", "en", "ja", "ko", "fr", "de", "es", "pt", "vi", "th", "id"]

    private static func quickSuffixLabel(_ suffix: String, customCommands: String) -> String {
        if suffix.isEmpty { return "使用上方目標語言" }
        let code = TranslationSupport.commandTarget(for: suffix, customCommands: customCommands) ?? suffix
        return TranslationSupport.displayName(for: code)
    }
}
