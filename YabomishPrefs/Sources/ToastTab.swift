import SwiftUI

/// 模式提示：中央 HUD（模式切換／Caps 大小寫）＋可選常駐模式指示器。
/// 常駐指示器固定使用品牌炸蝦標（彩色＝中文／單色＝英文），不再顯示「中」「英」「蝦」文字；
/// 文字用到的字體／字色／描邊仍只屬候選窗與中央 HUD，集中放在「候選窗」頁。
struct ToastTab: View {
    @Bindable var store: PrefsStore

    var body: some View {
        let _ = store.generation   // 外部（IM 右鍵選單／CLI）改偏好時跟著重繪
        SettingsPage {
            SettingsSection(title: "模式提示",
                            footnote: "切換中文／英文模式、進出特殊模式或切入輸入法時，螢幕中央短暫顯示大字提示；英文模式按 Caps Lock 切換大小寫時顯示 abc／ABC（Caps Lock 被設為中英切換鍵時不顯示）。指令回饋與錯誤訊息不受此開關影響。") {
                ToggleRow(label: "顯示模式提示", icon: "bell.badge",
                          desc: "模式切換顯示「Yabo／A」；英文 Caps Lock 大小寫顯示 abc／ABC",
                          on: $store.showActivateToast)
                InsetDivider()
                VStack(spacing: 10) {
                    sliderRow(label: "字級", value: $store.toastFontSize, in: 20...72, step: 2, format: { "\(Int($0)) pt" })
                    sliderRow(label: "透明度", value: $store.toastOpacity, in: 0.3...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "常駐模式指示器",
                            footnote: "兩個位置可獨立勾選、可同時開啟（預設皆關）。以炸蝦標示模式：彩色為中文、單色為英文；全型模式時旁顯示「全」，半形不顯示額外標記。只反映 Yabomish 內部中英／全半形模式，不會改變系統 menu bar 的炸蝦圖示；切到 ABC／其他輸入法時自動隱藏；不受上方「顯示模式提示」影響。") {
                ToggleRow(label: "選單列指示器", icon: "menubar.rectangle",
                          desc: "在 macOS 選單列右側（狀態列區）新增獨立的炸蝦標：彩色為中文、單色為英文，全型模式時旁顯示「全」；點擊切換中文／英文。macOS 官方稱整條為「選單列」，右側圖示區俗稱「狀態列」。",
                          on: Binding(
                              get: { ModeIndicatorPolicy.showsMenubar(style: store.modeIndicatorStyle) },
                              set: { store.setModeIndicatorMenubar($0) }))
                InsetDivider()
                ToggleRow(label: "右下狀態窗", icon: "rectangle.bottomhalf.filled",
                          desc: "在畫面右下顯示可拖曳的炸蝦標：彩色為中文、單色為英文，全型模式時旁顯示「全」；閒置 4 秒變淡、滑過或打字恢復。",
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
                                footnote: "只影響右下狀態窗。背景透明度只套用底色，閒置 4 秒仍會淡到 35%。") {
                    sliderRow(label: "圖示大小", value: $store.modeIndicatorFontSize, in: 10...24, step: 1,
                              format: { "\(Int($0)) pt" })
                    InsetDivider()
                    sliderRow(label: "背景透明度", value: $store.modeIndicatorBgOpacity, in: 0.3...1.0, step: 0.05,
                              format: { "\(Int($0 * 100))%" })
                }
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
