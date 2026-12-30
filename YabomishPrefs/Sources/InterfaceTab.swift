import SwiftUI
import AppKit

/// 介面外觀：深淺色模式、輸入法選單顯示名稱、除錯記錄。
struct InterfaceTab: View {
    @Bindable var store: PrefsStore

    var body: some View {
        let _ = store.generation
        SettingsPage {
            SettingsSection(title: "介面外觀",
                            footnote: "套用對象：候選字窗、固定模式列與切換提示。設為「自動」時跟隨系統深淺色。") {
                SegmentedRow("模式", selection: $store.appearanceMode,
                             options: [("auto", "自動"), ("light", "淺色"), ("dark", "深色")])
            }

            SettingsSection(title: "視覺效果",
                            footnote: "「完整」在 macOS 26 以上為 HUD 中央提示、候選窗與語境膠囊啟用 Liquid Glass；舊系統自動回落。「無」把這些表層改為純色不透明，不含玻璃效果。") {
                SegmentedRow("效果等級", selection: $store.visualEffects,
                             options: [("full", "完整"), ("none", "無")])
            }

            SettingsSection(title: "打字機音效",
                            footnote: "按鍵落下即播放（每個按鍵一次，包含組字碼與選字鍵；不是送字才播）。同一鍵固定音色：字母與數字依實體鍵碼固定對應敲擊音，不輪播、不隨機；標點符號有獨立短音，空白、退格、換行各有獨立聲音，不計數、不播行尾鈴。音效以背景預載的低延遲音訊引擎播放，按鍵呼叫僅約 0.06 ms；啟用期間引擎常駐（實測閒置約 2.5%、打字時約 2.8% 單核 CPU，關閉後停止），且輸出裝置有延遲（藍牙更明顯）。音效是附加回饋，追求最低打字延遲或高速打字者建議關閉。Cmd／Control／Option 組合鍵、修飾鍵、功能鍵、Esc／Tab／方向鍵、自動重複與安全輸入欄位不播放。預設關閉；音量仍受系統靜音與輸出音量控制。AAC 素材為 CC0，出處見「關於」與 App 內 Sounds/ATTRIBUTION.md。") {
                ToggleRow(label: "打字機按鍵音", icon: "keyboard",
                          desc: "打字時播放機械敲擊聲；同一鍵固定音色，標點、空白、退格、換行各有不同聲音",
                          on: $store.typewriterSoundEnabled)
                if store.typewriterSoundEnabled {
                    InsetDivider()
                    soundVolumeRow(label: "音量", value: $store.typewriterSoundVolume) {
                        SoundPreviewPlayer.shared.previewTypewriter(volume: store.typewriterSoundVolume)
                    }
                }
            }

            SettingsSection(title: "錯誤提示音",
                            footnote: "只在需要提醒的失敗時播放（翻譯／OCR 失敗、,,V 系列剪貼簿無文字或無圖片、,,AI／一鍵指令與 commands.json 自訂指令失敗）；不針對一般打字錯誤、未知命令或組字中按鍵。同一錯誤 0.9 秒內不重複；安全輸入欄位與系統靜音下不出聲，HUD 文字提示仍保留。按鈕試聽一次錯誤音。") {
                ToggleRow(label: "錯誤提示音", icon: "exclamationmark.triangle",
                          desc: "需要提醒的失敗時播放短促提示音；不影響一般打字錯誤",
                          on: $store.errorSoundEnabled)
                if store.errorSoundEnabled {
                    InsetDivider()
                    soundVolumeRow(label: "音量", value: $store.errorSoundVolume) {
                        SoundPreviewPlayer.shared.previewError(volume: store.errorSoundVolume)
                    }
                }
            }

            SettingsSection(title: "除錯",
                            footnote: "記錄輸入法操作日誌至 debug.log（安全輸入期間一律靜音）。") {
                ToggleRow(label: "除錯記錄", icon: "ladybug",
                          desc: "記錄操作日誌",
                          on: $store.debugMode)
                InsetDivider()
                HStack {
                    Text("記錄檔").font(Typo.body)
                    Spacer()
                    Button {
                        let url = URL(fileURLWithPath: NSHomeDirectory())
                            .appendingPathComponent("Library/Application Support/\(store.dataDirName)/debug.log")
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("打開 debug.log⋯", systemImage: "doc.text.magnifyingglass")
                    }
                    .disabled(!store.debugMode)
                    .help(store.debugMode ? "" : "先開啟上方的除錯記錄開關")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }

    private func soundVolumeRow(label: String, value: Binding<Double>, onPreview: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(label).font(Typo.body).frame(width: 80, alignment: .leading)
            Slider(value: value, in: 0...1, step: 0.05)
                .accessibilityLabel(label)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .font(Typo.bodyMono)
                .frame(minWidth: 44, alignment: .trailing)
            Button("試聽") { onPreview() }
                .accessibilityLabel("試聽\(label)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
