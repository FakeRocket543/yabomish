import SwiftUI

/// 候選窗外觀：位置、字型大小、固定模式背景、預覽。
struct CandidateTab: View {
    @Bindable var store: PrefsStore

    var body: some View {
        SettingsPage {
            SettingsSection(title: "選字窗位置") {
                ChoiceRow(label: "游標跟隨", icon: "cursorarrow.click",
                          desc: "選字窗跟游標",
                          selected: store.panelPosition == "cursor") { store.panelPosition = "cursor" }
                InsetDivider()
                ChoiceRow(label: "固定位置", icon: "rectangle.bottomhalf.filled",
                          desc: "選字窗固定底部",
                          selected: store.panelPosition == "fixed") { store.panelPosition = "fixed" }
            }

            // 預覽 — 只顯示選中的模式
            VStack(alignment: .leading, spacing: 6) {
                Text("預覽").font(Typo.caption).foregroundStyle(.secondary)
                Group {
                    if store.panelPosition == "cursor" {
                        cursorPreview
                    } else {
                        fixedPreview
                    }
                }
                .frame(maxWidth: .infinity)
            }

            SettingsSection(title: "字型大小") {
                VStack(spacing: 10) {
                    sliderRow(label: "游標模式", value: $store.fontSize, in: 10...30, step: 1, format: { "\(Int($0)) pt" },
                              disabledReason: store.panelPosition == "cursor" ? nil : "需選擇跟隨游標")
                    sliderRow(label: "固定模式", value: $store.fixedFontSize, in: 10...30, step: 1, format: { "\(Int($0)) pt" },
                              disabledReason: store.panelPosition == "cursor" ? "需選擇固定位置" : nil)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "候選字體",
                            footnote: "字體、字色與描邊同時套用於候選窗與中央模式提示；反白列保留系統選取色。") {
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
                        .accessibilityLabel("字色")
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
                        .accessibilityLabel("描邊色")
                    Toggle("", isOn: $store.toastStroke)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("描邊")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .accessibilityHint(store.toastStroke ? "" : "需開啟候選字描邊")
                InsetDivider()
                sliderRow(label: "描邊粗細", value: $store.toastStrokeWidth, in: 0.5...4.0, step: 0.5, format: { "\($0) px" },
                          disabledReason: store.toastStroke ? nil : "需開啟候選字描邊")
            }

            SettingsSection(title: "英文候選",
                            footnote: "鎖定時英文候選（聯想與 AFM 續寫）全跟中文樣式；解鎖後可逐項覆寫，未覆寫的項目仍沿用中文設定。") {
                HStack {
                    Text("中英樣式一致").font(Typo.body)
                    Spacer()
                    Toggle("", isOn: $store.englishStyleLinked)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("中英樣式一致")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                if !store.englishStyleLinked {
                    InsetDivider()
                    HStack {
                        Text("字色").font(Typo.body)
                        Spacer()
                        if !store.engTextColor.isEmpty {
                            ColorPicker("", selection: $store.engTextColor.asColor(), supportsOpacity: false)
                                .labelsHidden()
                                .accessibilityLabel("英文字色")
                        }
                        Toggle("", isOn: Binding(
                            get: { !store.engTextColor.isEmpty },
                            set: { store.engTextColor = $0 ? "#007AFF" : "" }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .accessibilityLabel("自訂英文字色")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    InsetDivider()
                    HStack {
                        Text("字體").font(Typo.body)
                        Spacer()
                        Picker("", selection: $store.engFontName) {
                            Text("沿用中文").tag("")
                            Text("Helvetica Neue").tag("Helvetica Neue")
                            Text("Avenir Next").tag("Avenir Next")
                            Text("Menlo").tag("Menlo")
                            Text("Georgia").tag("Georgia")
                            Text("Times New Roman").tag("Times New Roman")
                            Text("Monaco").tag("Monaco")
                        }
                        .labelsHidden()
                        .frame(width: 170)
                        .accessibilityLabel("英文字體")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    InsetDivider()
                    HStack {
                        Text("固定窗透明度").font(Typo.body)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.engPanelAlpha > 0 },
                            set: { store.engPanelAlpha = $0 ? 0.85 : 0 }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .accessibilityLabel("自訂固定窗透明度")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    if store.engPanelAlpha > 0 {
                        InsetDivider()
                        sliderRow(label: "透明度", value: $store.engPanelAlpha, in: 0.3...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
                    }
                }
            }

            SettingsSection(title: "組字顯示",
                            footnote: "只改變中文組字字碼的顯示：游標模式的底線組字與固定窗的 [abc] 前綴；不影響實際輸入、選字、查表、字頻學習或英文大小寫。") {
                SegmentedRow("字碼大小寫", selection: $store.composingCodeCase,
                             options: [("lower", "小寫 abc"), ("upper", "大寫 ABC")])
                InsetDivider()
                HStack(spacing: 8) {
                    Text("預覽").font(Typo.body)
                    Spacer()
                    Text(store.composingCodeCase == "upper" ? "ABC" : "abc")
                        .font(.system(size: 15, design: .monospaced))
                        .underline()
                        .foregroundStyle(.secondary)
                    Text("／").foregroundStyle(.secondary)
                    Text(store.composingCodeCase == "upper" ? "[ABC]" : "[abc]")
                        .font(.system(size: 15, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("組字字碼預覽")
                .accessibilityValue(store.composingCodeCase == "upper" ? "大寫 ABC" : "小寫 abc")
            }

            SettingsSection(title: "固定窗背景",
                            disabledReason: store.panelPosition == "cursor" ? "需選擇固定位置" : nil) {
                VStack(spacing: 10) {
                    sliderRow(label: "透明度", value: $store.fixedAlpha, in: 0.3...1.0, step: 0.05, format: { "\(Int($0 * 100))%" },
                              disabledReason: store.panelPosition == "cursor" ? "需選擇固定位置" : nil)
                    HStack {
                        Text("對齊").font(Typo.body)
                        Spacer()
                        Picker("", selection: $store.fixedAlignment) {
                            Text("左").tag("left")
                            Text("中").tag("center")
                            Text("右").tag("right")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                        .accessibilityLabel("對齊")
                    }
                    HStack {
                        Text("垂直偏移").font(Typo.body)
                        Spacer()
                        Stepper("\(Int(store.fixedYOffset)) pt", value: $store.fixedYOffset, in: 0...64, step: 2)
                    }
                    InsetDivider()
                    HStack {
                        Text("碰撞迴避").font(Typo.body)
                        Spacer()
                        Picker("", selection: $store.fixedAvoidance) {
                            Text("不迴避").tag("off")
                            Text("自動抬升").tag("raise")
                            Text("隨游標").tag("followCursor")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                        .accessibilityLabel("碰撞迴避")
                    }
                    HStack {
                        Text("抬升間隙").font(Typo.body)
                        Spacer()
                        Stepper("\(Int(store.fixedAvoidanceGap)) pt", value: $store.fixedAvoidanceGap, in: 0...40, step: 2)
                    }
                    .disabled(store.fixedAvoidance != "raise")
                    .opacity(store.fixedAvoidance == "raise" ? 1 : 0.5)
                    .accessibilityHint(store.fixedAvoidance == "raise" ? "" : "需選擇自動抬升")
                    Text("輸入位置貼近螢幕底部時（如終端機），固定窗會遮住正在輸入的那一行。碰撞時自動抬升到輸入行上方，或暫時改為跟隨游標。打字中隨時可用 ,,RP 指令讓固定窗歸位中央。注意:手動拖拉固定窗後會自動關閉迴避(手動定位優先),要恢復請回這裡重新開啟。")
                        .font(Typo.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "顯示") {
                ToggleRow(label: "橫向候選", icon: "rectangle.grid.1x2",
                          desc: "游標模式下候選橫排（預設直排）",
                          disabledReason: store.panelPosition == "cursor" ? nil : "需選擇跟隨游標",
                          on: $store.cursorHorizontal)
                InsetDivider()
                ToggleRow(label: "高對比", icon: "bold",
                          desc: "候選字加粗＋陰影",
                          on: $store.highContrast)
            }

            SettingsSection(title: "拇指提示",
                            footnote: "組字時候選窗底部角落顯示色點，位置＝這次該按的拇指：右手打完（右手碼）→ 左下＝左手拇指；左手打完（左手碼）→ 右下＝右手拇指。底部自動留條帶，色點不會蓋到候選字。") {
                ToggleRow(label: "顯示拇指提示", icon: "hand.thumbsup",
                          desc: "對側拇指按 Space 的角落色點",
                          on: $store.spaceThumbHint)
                if store.spaceThumbHint {
                    InsetDivider()
                    SegmentedRow("顯示時機", selection: $store.spaceThumbHintMode,
                                 options: [("cursor", "僅隨游標"), ("always", "固定窗也顯示")])
                    InsetDivider()
                    VStack(spacing: 10) {
                        sliderRow(label: "透明度", value: $store.spaceThumbHintOpacity, in: 0.1...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
                        sliderRow(label: "大小", value: $store.spaceThumbHintSize, in: 4...16, step: 1, format: { "\(Int($0)) pt" })
                        HStack {
                            Text("左手色").font(Typo.body)
                            Spacer()
                            ColorPicker("", selection: $store.spaceThumbHintLeftColor.asColor(), supportsOpacity: false)
                                .labelsHidden()
                                .accessibilityLabel("左手色")
                        }
                        HStack {
                            Text("右手色").font(Typo.body)
                            Spacer()
                            ColorPicker("", selection: $store.spaceThumbHintRightColor.asColor(), supportsOpacity: false)
                                .labelsHidden()
                                .accessibilityLabel("右手色")
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
        }
    }

    private var cursorPreview: some View {
        Group {
            if store.cursorHorizontal {
                HStack(spacing: 8) {
                    CandidatePreviewCell(text: "1蝦", selected: true,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                    CandidatePreviewCell(text: "2米", selected: false,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                    CandidatePreviewCell(text: "3蟹", selected: false,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Typo.accent.opacity(0.7), lineWidth: 1.5))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    CandidatePreviewCell(text: "1蝦", selected: true,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                    CandidatePreviewCell(text: "2米", selected: false,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                    CandidatePreviewCell(text: "3蟹", selected: false,
                        fontSize: store.fontSize, highContrast: store.highContrast,
                        fontStyle: store.toastFontStyle,
                        textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                        strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                        strokeWidth: store.toastStrokeWidth)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Typo.accent.opacity(0.7), lineWidth: 1.5))
            }
        }
    }

    private var fixedPreview: some View {
        ZStack {
            CheckerPreview()
            HStack(spacing: 12) {
                Text(store.composingCodeCase == "upper" ? "[ABC]" : "[abc]")
                    .font(.system(size: store.fixedFontSize, design: .monospaced))
                    .foregroundStyle(.secondary)
                CandidatePreviewCell(text: "1蝦", selected: true,
                    fontSize: store.fixedFontSize, highContrast: store.highContrast,
                    fontStyle: store.toastFontStyle,
                    textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                    strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                    strokeWidth: store.toastStrokeWidth, isFixed: true)
                CandidatePreviewCell(text: "2米", selected: false,
                    fontSize: store.fixedFontSize, highContrast: store.highContrast,
                    fontStyle: store.toastFontStyle,
                    textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                    strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                    strokeWidth: store.toastStrokeWidth, isFixed: true)
                CandidatePreviewCell(text: "3蟹", selected: false,
                    fontSize: store.fixedFontSize, highContrast: store.highContrast,
                    fontStyle: store.toastFontStyle,
                    textColorIsSet: store.hasToastTextColor, textColorHex: store.toastTextColor,
                    strokeOn: store.toastStroke, strokeColorHex: store.toastStrokeColor,
                    strokeWidth: store.toastStrokeWidth, isFixed: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(store.fixedAlpha))
            )
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.15)))
    }

    /// 字級／透明度列：Slider＋Stepper 共用同一 binding（鍵盤可操作），右側值 mono 顯示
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

/// 固定窗透明度預覽的棋盤底（獨立 struct：避免寫在 body 裡每幀重算）
private struct CheckerPreview: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 8
            for y in stride(from: CGFloat(0), to: size.height, by: s) {
                for x in stride(from: CGFloat(0), to: size.width, by: s) {
                    let dark = (Int(x / s) + Int(y / s)) % 2 == 0
                    ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)),
                             with: .color(dark ? Color.gray.opacity(0.25) : Color.clear))
                }
            }
        }
        .cornerRadius(8)
    }
}
