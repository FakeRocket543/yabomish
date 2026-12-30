import SwiftUI
import AppKit

/// 關於：版本、回報、語料來源與授權、原始碼連結。
struct AboutTab: View {
    @Bindable var store: PrefsStore

    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        SettingsPage {
            SettingsGroupBox {
                HStack(spacing: 12) {
                    Image(systemName: "character.textbox")
                        .font(.system(size: 28))
                        .foregroundStyle(Typo.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Yabomish").font(Typo.h2)
                        Text(versionLine)
                            .font(Typo.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link("回報問題",
                         destination: URL(string: "https://github.com/FakeRocket543/yabomish/issues/new")!)
                        .font(Typo.body)
                }
                .padding(.horizontal, 12).padding(.vertical, 12)
            }

            // ── 語料來源與授權 ──
            #if MINIMAL
            creditSection("核心資料", items: [
                ("繁簡對照表", "OpenCC", "Apache 2.0"),
                ("台灣用語對照", "OpenCC TWPhrases／TWVariants", "Apache 2.0"),
                ("英文常用詞", "Tatoeba 口語句頻率統計", "CC BY 2.0"),
            ])
            #else
            creditSection("核心資料", items: [
                ("注音對照表", "威注音 VanguardLexicon", "MIT"),
                ("繁簡對照表", "OpenCC", "Apache 2.0"),
                ("萌典字頻", "萌典（教育部辭典）", "CC0"),
                ("Emoji", "Unicode CLDR", "Unicode License"),
            ])
            creditSection("語料統計", items: [
                ("維基語料", "中文維基百科 zhwiki dump", "CC-BY-SA 3.0"),
                ("新聞詞頻", "國家教育研究院 新聞語料庫", "政府開放資料"),
                ("英文常用詞", "Tatoeba 口語句頻率統計", "CC BY 2.0"),
                ("英文詞組聯想", "Leipzig Corpora(© Univ. Leipzig/SAW/InfAI, LREC 2012)+ Tatoeba", "CC BY 4.0 / CC BY 2.0"),
            ])
            creditSection("一般詞庫", items: [
                ("成語", "教育部成語典", "政府開放資料"),
                ("歇後語", "chinese-xinhua", "MIT"),
                ("台灣俗諺", "教育部閩南語常用詞辭典", "政府開放資料"),
                ("客語辭典（六腔）", "教育部臺灣客語辭典", "政府開放資料"),
                ("台灣地名", "教育部本土語言地名", "CC-BY 3.0 TW"),
                ("台語學科", "教育部台語學科術語", "CC-BY 3.0 TW"),
                ("韓語漢字詞", "Kengdic", "MPL 2.0"),
                ("兩岸用詞對照", "國家教育研究院 樂詞網", "政府開放資料"),
            ])
            creditSection("專業詞典", items: [
                ("專業詞典 ×28", "國家教育研究院 樂詞網（NAER）", "政府開放資料"),
                ("外國地名", "國家教育研究院 譯名", "政府開放資料"),
            ])
            #endif
            creditSection("圖示", items: [
                ("App 圖示・炸蝦", "Twemoji（鏡像・加深底改作）", "CC-BY 4.0"),
            ])
            creditSection("音效", items: [
                ("打字機（BigSoundBank／Freesound／Chosic）", "Joseph SARDIN／nvmbky／Chosic", "CC0 1.0"),
                ("音效前處理（SoundType）", "M3RCU3Y", "MIT"),
                ("錯誤提示（OpenGameArt）", "EZduzziteh", "CC0 1.0"),
            ])

            // ── 資料同步 ──
            SettingsSection(title: "同步資料夾",
                            footnote: "留空＝不同步。選了資料夾後，字頻/查字歷史會同步進去（放 iCloud Drive/Dropbox 內就多機共用）。") {
                HStack(spacing: 8) {
                    Text(store.syncFolder ?? "未設定（本機 Application Support）")
                        .font(Typo.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("選擇…") { pickSyncFolder() }
                    if store.syncFolder != nil {
                        Button("清除") { store.syncFolder = nil }.foregroundStyle(Typo.warning)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            Text("本程式碼以 MIT 授權釋出。各語料依其原始授權條款使用。")
                .font(Typo.caption).foregroundStyle(.secondary)

            HStack(spacing: 4) {
                Text("原始碼：").font(Typo.caption).foregroundStyle(.secondary)
                Link("github.com/FakeRocket543/yabomish",
                     destination: URL(string: "https://github.com/FakeRocket543/yabomish")!)
                    .font(Typo.caption)
            }
        }
    }

    private func pickSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇同步資料夾"
        if panel.runModal() == .OK, let url = panel.url {
            store.syncFolder = url.path
        }
    }

    // MARK: - Credit section (name / source / license)

    @ViewBuilder
    private func creditSection(_ title: String, items: [(String, String, String)]) -> some View {
        SettingsSection(title: title) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                if i > 0 { InsetDivider() }
                HStack(spacing: 0) {
                    Text(item.0)
                        .font(Typo.bodyMono)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(item.1)
                        .font(Typo.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(item.2)
                        .font(Typo.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
    }
}
