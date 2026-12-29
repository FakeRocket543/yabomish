import SwiftUI

/// 模式提示（中央 HUD）：模式提示總開關（含 Caps 大小寫與切入提示）＋字級／透明度。
/// 字體／字色／描邊已移到「候選窗」頁——與候選字共用同一組偏好。
struct ToastTab: View {
    @Bindable var store: PrefsStore

    var body: some View {
        SettingsPage {
            SettingsSection(title: "模式提示",
                            footnote: "切換中／英模式、進出特殊模式或切入輸入法時，螢幕中央短暫顯示大字提示；英文模式按 Caps Lock 切換大小寫時顯示 abc／ABC（Caps Lock 被設為中英切換鍵時不顯示）。指令回饋與錯誤訊息不受此開關影響。") {
                ToggleRow(label: "顯示模式提示", icon: "bell.badge",
                          desc: "模式切換顯示「中／A」；英文 Caps Lock 大小寫顯示 abc／ABC",
                          on: $store.showActivateToast)
            }

            SettingsSection(title: "常駐模式指示器",
                            footnote: "兩個位置可獨立勾選、可同時開啟（預設皆關）。只反映 Yabomish 內部中英模式，不會改變系統 menu bar 的炸蝦圖示；切到 ABC／其他輸入法時自動隱藏；不受上方「顯示模式提示」影響。") {
                ToggleRow(label: "選單列指示器", icon: "menubar.rectangle",
                          desc: "在 macOS 選單列右側（狀態列區）新增獨立的中／英指示器；點擊切換中英。macOS 官方稱整條為「選單列」，右側圖示區俗稱「狀態列」。",
                          on: Binding(
                              get: { ModeIndicatorPolicy.showsMenubar(style: store.modeIndicatorStyle) },
                              set: { store.setModeIndicatorMenubar($0) }))
                InsetDivider()
                ToggleRow(label: "右下狀態窗", icon: "rectangle.bottomhalf.filled",
                          desc: "在畫面右下顯示可拖曳的「蝦 中」／「蝦 英」浮動藥丸；可調外觀，閒置 4 秒變淡、滑過或打字恢復。",
                          on: Binding(
                              get: { ModeIndicatorPolicy.showsFloating(style: store.modeIndicatorStyle) },
                              set: { store.setModeIndicatorFloating($0) }))
                if ModeIndicatorPolicy.showsFloating(style: store.modeIndicatorStyle) {
                    InsetDivider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("右下狀態窗位置").font(Typo.body)
                            Text("可拖曳移動；閒置 4 秒變淡，滑過或打字恢復。右鍵也可重設／關閉。")
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("重設位置") { store.resetModeIndicatorPosition() }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }

            if ModeIndicatorPolicy.showsFloating(style: store.modeIndicatorStyle) {
                SettingsSection(title: "右下狀態窗外觀",
                                footnote: "字型、字色與描邊和候選窗／模式提示共用同一組設定（也可在候選窗頁調整）；字級與背景透明度只影響右下狀態窗。背景透明度只套用底色、文字保持不透明；閒置 4 秒仍會淡到 35%。") {
                    sliderRow(label: "字級", value: $store.modeIndicatorFontSize, in: 10...24, step: 1,
                              format: { "\(Int($0)) pt" })
                    InsetDivider()
                    SegmentedRow("字型", selection: $store.toastFontStyle,
                                 options: [("system", "系統"), ("rounded", "圓體"),
                                           ("serif", "明體"), ("heiti", "黑體"),
                                           ("kaiti", "楷體")])
                    InsetDivider()
                    HStack {
                        Text("字色").font(Typo.body)
                        Spacer()
                        ColorPicker("", selection: $store.toastTextColor.asColor(), supportsOpacity: false)
                            .labelsHidden()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    InsetDivider()
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("描邊").font(Typo.body)
                            if !store.toastStroke {
                                Text("需開啟候選字描邊").font(Typo.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        ColorPicker("", selection: $store.toastStrokeColor.asColor(), supportsOpacity: false)
                            .labelsHidden()
                            .disabled(!store.toastStroke)
                            .opacity(store.toastStroke ? 1 : 0.5)
                        Toggle("", isOn: $store.toastStroke)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .accessibilityHint(store.toastStroke ? "" : "需開啟候選字描邊")
                    InsetDivider()
                    sliderRow(label: "描邊粗細", value: $store.toastStrokeWidth, in: 0.5...4.0, step: 0.5,
                              format: { "\($0) px" },
                              disabledReason: store.toastStroke ? nil : "需開啟候選字描邊")
                    InsetDivider()
                    sliderRow(label: "背景透明度", value: $store.modeIndicatorBgOpacity, in: 0.3...1.0, step: 0.05,
                              format: { "\(Int($0 * 100))%" })
                }
            }

            SettingsSection(title: "顯示",
                            footnote: "中央 HUD 顯示時的提示字級與透明度；字體、字色與描邊與候選窗／右下狀態窗外觀共用。") {
                VStack(spacing: 10) {
                    sliderRow(label: "字級", value: $store.toastFontSize, in: 20...72, step: 2, format: { "\(Int($0)) pt" })
                    sliderRow(label: "透明度", value: $store.toastOpacity, in: 0.3...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private func sliderRow(label: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String, disabledReason: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(Typo.body).frame(width: 80, alignment: .leading)
                if let disabledReason {
                    Text(disabledReason).font(Typo.caption).foregroundStyle(.secondary)
                }
            }
            Slider(value: value, in: range, step: step)
                .disabled(disabledReason != nil)
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
                .disabled(disabledReason != nil)
            Text(format(value.wrappedValue)).font(Typo.bodyMono)
                .frame(minWidth: 48, alignment: .trailing)
        }
        .opacity(disabledReason != nil ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(format(value.wrappedValue))
        .accessibilityHint(disabledReason ?? "")
    }
}
