import AppKit
import SwiftUI

/// 候選窗預覽 cell：以 NSViewRepresentable 重用與 CandidatePanel 相同的
/// NSAttributedString 屬性（字體 fallback、描邊百分比、選取色、高對比陰影），
/// 保證預覽與實機一致。對照點：CandidatePanel.rebuildLabels / updateFixedLabel。
struct CandidatePreviewCell: NSViewRepresentable {
    var text: String
    var selected: Bool
    var fontSize: Double
    var highContrast: Bool
    var fontStyle: String
    /// 使用者是否明確設過字色；未設 → .labelColor 深淺自適應
    /// （"#FFFFFF" 預設值是 HUD 深色底專用，直接套用會在淺色模式隱形）
    var textColorIsSet: Bool
    var textColorHex: String
    var strokeOn: Bool
    var strokeColorHex: String
    var strokeWidth: Double
    /// 固定模式：system 風格走一般系統字；游標模式走等寬數字字（候選對齊）
    var isFixed: Bool = false

    /// 與 CandidatePanel.hcShadow 同步：黑 60%、blur 2、向下 1pt
    private static let hcShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = .black.withAlphaComponent(0.6)
        s.shadowBlurRadius = 2
        s.shadowOffset = NSSize(width: 0, height: -1)
        return s
    }()

    func makeNSView(context: Context) -> NSTextField {
        let f = OutlinedLabel(labelWithString: text)
        f.isBezeled = false
        f.isEditable = false
        f.isSelectable = false
        f.lineBreakMode = .byClipping
        // 反白底圓角 3，對齊 CandidatePanel labels 的 wantsLayer+cornerRadius
        f.wantsLayer = true
        f.layer?.cornerRadius = 3
        return f
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        let size = CGFloat(fontSize)
        let hc = highContrast
        let font: NSFont
        if fontStyle == "system" {
            font = hc
                ? NSFont.boldSystemFont(ofSize: size)
                : (isFixed
                    ? NSFont.systemFont(ofSize: size)
                    : NSFont.monospacedSystemFont(ofSize: size, weight: .regular))
        } else {
            font = CandidateFontStyle.nsFont(style: fontStyle, size: size, bold: hc)
        }

        // 字色：明確設過才用自訂色，否則 .labelColor（同 CandidatePanel.candidateTextColor 的 nil 回落）
        let customColor = textColorIsSet
            ? CandidateFontStyle.nsColor(textColorHex)
            : .labelColor

        // hcShadow 套用路徑與 panel 一致：
        //   cursor 模式 → label.shadow 全列套用（含反白/描邊/一般）
        //   fixed 模式 → 僅一般列的 attrs 帶 .shadow；反白列 attrs 無 shadow
        nsView.shadow = (hc && !isFixed) ? Self.hcShadow : nil

        if selected {
            // 反白列保留系統選取色——自訂色撞 accent 底會糊；不套描邊
            nsView.drawsBackground = true
            nsView.backgroundColor = .selectedContentBackgroundColor
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.selectedMenuItemTextColor,
            ]
            nsView.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        } else {
            nsView.drawsBackground = false
            nsView.backgroundColor = .clear
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: customColor,
            ]
            if hc && isFixed { attrs[.shadow] = Self.hcShadow }
            if strokeOn {
                // outer 描邊：OutlinedLabel 兩段式（置中描邊只有外側一半可見，內部 ×2）
                attrs[.strokeColor] = CandidateFontStyle.nsColor(strokeColorHex, fallback: .black)
                attrs[.strokeWidth] = strokePercent(px: strokeWidth, fontSize: size)
            }
            nsView.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        }
    }
}

extension CandidateFontStyle {
    static func nsColor(_ hex: String, fallback: NSColor = .labelColor) -> NSColor {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return fallback }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

/// px → 字號百分比（負值＝填色＋外框並存），與 IM 端 TextStyle.strokePercent 一致
private func strokePercent(px: Double, fontSize: CGFloat) -> Double {
    -(px / Double(fontSize) * 100)
}
