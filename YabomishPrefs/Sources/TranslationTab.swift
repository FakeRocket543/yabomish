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
                footnote: "設定 ,,TR 翻譯剪貼簿文字（剪貼簿只有圖片時會先以 Apple Vision OCR 辨識再翻譯）時使用的預設目標語言。需要 macOS 26 以上與系統已安裝的語言包；不自動下載、不上傳。"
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
            }

            SettingsSection(
                title: "使用說明",
                footnote: "文字上限 1500 字、逾時 30 秒；長文（超過 400 字）分段翻譯並持續顯示進度。來源 ≤200 字且 1 秒內完成、焦點／游標（選取範圍）／剪貼簿未變且不在組字中才自動貼上；完成／失敗提示停留 3 秒。"
            ) {
                usageRow(icon: "clipboard", title: "翻譯文字",
                         detail: "先複製文字，再輸入 ,,TR + Space；預設翻成上方目標語言。剪貼簿只有圖片時會先以 Apple Vision OCR 辨識再翻譯；文字與圖片同時存在時文字優先。")
                InsetDivider()
                usageRow(icon: "globe", title: "單次指定語言",
                         detail: "在 ,,TR 後接語言後綴（如 ,,TRen、,,TRtw、,,TRja），或使用自定義 ,,TR<別名>；不改動上方目標語言設定。")
                InsetDivider()
                usageRow(icon: "command", title: "貼上結果",
                         detail: "來源 ≤200 字且 1 秒內完成、焦點／游標（選取範圍）／剪貼簿未變且不在組字中時會自動貼上；超過 200 字、耗時較久或任一狀態變更時，結果放入剪貼簿，按 Cmd+V 貼上（或 ,,V）。")
                InsetDivider()
                usageRow(icon: "exclamationmark.triangle", title: "剪貼簿變更保護",
                         detail: "翻譯途中若剪貼簿已變更，保留新內容、不覆寫也不貼上；請重新複製文字後再執行 ,,TR。")
                InsetDivider()
                usageRow(icon: "text.viewfinder", title: "圖片 OCR",
                         detail: "剪貼簿只有圖片時，輸入 ,,VA + Space 以 Apple Vision 辨識，再套用簡繁／台灣用語轉換；,,TR 遇到只有圖片的剪貼簿時也會先 OCR 再翻譯。辨識期間顯示進度，完成／失敗提示停留 3 秒；結果放入剪貼簿時同樣按 Cmd+V 貼上（或 ,,V）。")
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

    @ViewBuilder
    private func usageRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(Typo.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.body)
                Text(detail)
                    .font(Typo.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// 精選常用後綴；實際解析仍由 `TranslationSupport.commandTarget` 單一負責。
    private static let quickSuffixes = ["", "tw", "cn", "en", "ja", "ko", "fr", "de", "es", "pt", "vi", "th", "id"]

    private static func quickSuffixLabel(_ suffix: String, customCommands: String) -> String {
        if suffix.isEmpty { return "使用上方目標語言" }
        let code = TranslationSupport.commandTarget(for: suffix, customCommands: customCommands) ?? suffix
        return TranslationSupport.displayName(for: code)
    }
}
