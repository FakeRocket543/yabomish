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
                    sliderRow(label: "游標模式", value: $store.fontSize, in: 10...30, step: 1, format: { "\(Int($0)) pt" })
                    sliderRow(label: "固定模式", value: $store.fixedFontSize, in: 10...30, step: 1, format: { "\(Int($0)) pt" })
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "候選字體",
                            footnote: "字體、字色與描邊同時套用於候選窗與模式提示；反白列保留系統選取色。") {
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
                    Text("描邊").font(Typo.body)
                    Spacer()
                    if store.toastStroke {
                        ColorPicker("", selection: $store.toastStrokeColor.asColor(), supportsOpacity: false)
                            .labelsHidden()
                    }
                    Toggle("", isOn: $store.toastStroke)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                if store.toastStroke {
                    InsetDivider()
                    sliderRow(label: "描邊粗細", value: $store.toastStrokeWidth, in: 0.5...4.0, step: 0.5, format: { "\($0) px" })
                }
            }

            SettingsSection(title: "固定窗背景") {
                VStack(spacing: 10) {
                    sliderRow(label: "透明度", value: $store.fixedAlpha, in: 0.3...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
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
                    }
                    HStack {
                        Text("垂直偏移").font(Typo.body)
                        Spacer()
                        Stepper("\(Int(store.fixedYOffset)) pt", value: $store.fixedYOffset, in: 0...64, step: 2)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }

            SettingsSection(title: "顯示") {
                ToggleRow(label: "橫向候選", icon: "rectangle.grid.1x2",
                          desc: "游標模式下候選橫排（預設直排）",
                          on: $store.cursorHorizontal)
                InsetDivider()
                ToggleRow(label: "高對比", icon: "bold",
                          desc: "候選字加粗＋陰影",
                          on: $store.highContrast)
            }

            SettingsSection(title: "拇指提示",
                            footnote: "組字時候選窗角落顯示色點，提示用對側拇指按 Space。顏色：左下＝橘黃（左手碼）、右下＝青綠（右手碼）；僅組字中且候選窗顯示時出現。") {
                ToggleRow(label: "顯示拇指提示", icon: "hand.thumbsup",
                          desc: "對側拇指按 Space 的角落色點",
                          on: $store.spaceThumbHint)
                if store.spaceThumbHint {
                    InsetDivider()
                    VStack(spacing: 10) {
                        sliderRow(label: "透明度", value: $store.spaceThumbHintOpacity, in: 0.1...1.0, step: 0.05, format: { "\(Int($0 * 100))%" })
                        sliderRow(label: "大小", value: $store.spaceThumbHintSize, in: 4...16, step: 1, format: { "\(Int($0)) pt" })
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
        }
    }

    // MARK: - Previews

    private var cursorPreview: some View {
        let font = Font(CandidateFontStyle.nsFont(style: store.toastFontStyle,
                                                 size: CGFloat(store.fontSize),
                                                 bold: store.highContrast))
        let fg = CandidateFontStyle.color(store.toastTextColor)
        let strokeColor = CandidateFontStyle.color(store.toastStrokeColor)
        let strokePx = store.toastStroke ? CGFloat(store.toastStrokeWidth) : 0
        return Group {
            if store.cursorHorizontal {
                HStack(spacing: 8) {
                    previewCell("1蝦", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: true)
                    previewCell("2米", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
                    previewCell("3蟹", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Typo.accent.opacity(0.7), lineWidth: 1.5))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    previewCell("1蝦", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: true)
                    previewCell("2米", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
                    previewCell("3蟹", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Typo.accent.opacity(0.7), lineWidth: 1.5))
            }
        }
    }

    @ViewBuilder
    private func previewCell(_ text: String, font: Font, fg: Color, stroke: Color, strokePx: CGFloat, selected: Bool) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(selected ? Color.white : fg)
            .background(selected ? RoundedRectangle(cornerRadius: 4).fill(Typo.accent.opacity(0.85)) : nil)
            .modifier(StrokeOutline(color: stroke, width: strokePx, enabled: !selected))
    }

    private struct StrokeOutline: ViewModifier {
        let color: Color
        let width: CGFloat
        let enabled: Bool
        func body(content: Content) -> some View {
            if enabled && width > 0 {
                content
                    .shadow(color: color, radius: 0, x: -width, y: 0)
                    .shadow(color: color, radius: 0, x: width, y: 0)
                    .shadow(color: color, radius: 0, x: 0, y: -width)
                    .shadow(color: color, radius: 0, x: 0, y: width)
            } else {
                content
            }
        }
    }

    private var fixedPreview: some View {
        let font = Font(CandidateFontStyle.nsFont(style: store.toastFontStyle,
                                                 size: CGFloat(store.fixedFontSize),
                                                 bold: store.highContrast))
        let fg = CandidateFontStyle.color(store.toastTextColor)
        let strokeColor = CandidateFontStyle.color(store.toastStrokeColor)
        let strokePx = store.toastStroke ? CGFloat(store.toastStrokeWidth) : 0
        return ZStack {
            CheckerPreview()
            HStack(spacing: 12) {
                previewCell("1蝦", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: true)
                previewCell("2米", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
                previewCell("3蟹", font: font, fg: fg, stroke: strokeColor, strokePx: strokePx, selected: false)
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
    private func sliderRow(label: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String) -> some View {
        HStack {
            Text(label).font(Typo.body).frame(width: 80, alignment: .leading)
            Slider(value: value, in: range, step: step)
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
            Text(format(value.wrappedValue)).font(Typo.bodyMono)
                .frame(minWidth: 48, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(format(value.wrappedValue))
    }
}

/// 固定窗透明度預覽的棋盤底（獨立 struct：避免寫在 body 裡每幀重算）
private struct CheckerPreview: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 8
            for row in 0..<Int(size.height / s) + 1 {
                for col in 0..<Int(size.width / s) + 1 {
                    if (row + col) % 2 == 0 {
                        ctx.fill(Path(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)),
                                 with: .color(.primary.opacity(0.08)))
                    }
                }
            }
        }
        .cornerRadius(8)
    }
}
