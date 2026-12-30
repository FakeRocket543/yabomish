import Cocoa

/// 中央 HUD 提示（模式提示、任務狀態與拆碼提示）的呈現器。
/// 從 `YabomishInputController` 抽出的 UI 協調器：控制器只決定文字與顯示時機。
final class HUDToastPresenter {
    static let shared = HUDToastPresenter()

    private var modeWindow: NSPanel?
    private var statusWindow: NSPanel?
    private var codeHintWindow: NSPanel?

    /// 提示視窗的獨立槽位：模式提示、任務狀態與查碼提示互不覆蓋。
    private enum ToastSlot {
        case mode
        case status
        case codeHint
    }

    /// 垂直位置：模式提示置中；查碼提示固定在中線上方 60pt。
    private enum Vertical {
        case centered
        case fixedOffset(CGFloat)
    }

    /// 三種提示僅以下外觀參數不同（模式／狀態沿用中央樣式，查碼提示為固定偏移）。
    private struct Style {
        let font: NSFont
        let horizontalPadding: CGFloat
        let minWidth: CGFloat
        let verticalPadding: CGFloat
        let vertical: Vertical
        let cornerRadius: CGFloat
        let labelYOffset: CGFloat
    }

    private func toastPanel(for slot: ToastSlot) -> NSPanel? {
        switch slot {
        case .mode: return modeWindow
        case .status: return statusWindow
        case .codeHint: return codeHintWindow
        }
    }

    private func storeToastPanel(_ win: NSPanel?, for slot: ToastSlot) {
        switch slot {
        case .mode: modeWindow = win
        case .status: statusWindow = win
        case .codeHint: codeHintWindow = win
        }
    }

    /// 依偏好組合 toast 字體：system／rounded（SF Rounded）／serif（宋體系）／heiti（黑體系）
    private func labelFont(size: CGFloat) -> NSFont {
        switch YabomishPrefs.toastFontStyle {
        case "rounded":
            if let desc = NSFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor.withDesign(.rounded),
               let f = NSFont(descriptor: desc, size: size) { return f }
            return .systemFont(ofSize: size, weight: .semibold)
        case "serif":
            // 名稱是「Songti TC」（空格）；「Songti-TC」在系統上不存在會靜默回退
            return NSFont(name: "Songti TC", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case "heiti":
            return NSFont(name: "PingFang TC", size: size)
                ?? NSFont(name: "Heiti TC", size: size)
                ?? .systemFont(ofSize: size, weight: .medium)
        default:
            return .systemFont(ofSize: size, weight: .medium)
        }
    }

    /// #RRGGBB → NSColor（解析失敗回 fallback）；實作與候選窗共用 TextStyle
    private func color(_ hex: String, fallback: NSColor) -> NSColor {
        TextStyle.color(hex, fallback: fallback)
    }

    /// 建立並顯示 HUD 提示：先收起同槽位舊窗，淡出後僅在仍是同窗時清空槽位。
    private func showToast(_ text: String, style: Style, duration: Double?, slot: ToastSlot) {
        toastPanel(for: slot)?.orderOut(nil)
        guard let screen = NSScreen.main else { return }
        let label = OutlinedLabel(labelWithString: text)
        label.font = style.font
        let fill = color(YabomishPrefs.toastTextColor, fallback: .white)
        if YabomishPrefs.toastStroke {
            // 字幕式 outer 描邊：strokeWidth 傳正值（OutlinedLabel 兩段式，
            // 內部 ×2 補回外側半邊），px→% 走 TextStyle.strokePercent
            label.attributedStringValue = NSAttributedString(string: text, attributes: [
                .font: style.font,
                .foregroundColor: fill,
                .strokeColor: color(YabomishPrefs.toastStrokeColor, fallback: .black),
                .strokeWidth: -TextStyle.strokePercent(px: YabomishPrefs.toastStrokeWidth,
                                                       fontSize: style.font.pointSize),
            ])
        } else {
            label.textColor = fill
        }
        label.alignment = .center
        label.sizeToFit()
        let w = max(label.frame.width + style.horizontalPadding, style.minWidth)
        let h = label.frame.height + style.verticalPadding
        let y: CGFloat
        switch style.vertical {
        case .centered: y = screen.frame.midY - h/2
        case .fixedOffset(let offset): y = screen.frame.midY + offset
        }
        let rect = NSRect(x: screen.frame.midX - w/2, y: y, width: w, height: h)
        let win = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        win.level = .popUpMenu
        win.isOpaque = false
        win.backgroundColor = .clear
        win.alphaValue = YabomishPrefs.toastOpacity
        win.appearance = YabomishPrefs.resolvedAppearance
        label.frame = NSRect(x: 0, y: style.labelYOffset, width: rect.width, height: label.frame.height)
        let effects = YabomishPrefs.visualEffects
        if effects == "none" {
            // 無視覺效果：純色不透明底，無材質無玻璃
            let bg = FlatBackdropView(frame: NSRect(origin: .zero, size: rect.size))
            bg.radius = style.cornerRadius
            bg.addSubview(label)
            win.contentView = bg
        } else if effects == "full", #available(macOS 26.0, *) {
            // 完整效果：Liquid Glass——邊緣折射＋果凍質感
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: rect.size))
            glass.cornerRadius = style.cornerRadius
            let container = NSView(frame: NSRect(origin: .zero, size: rect.size))
            container.addSubview(label)
            glass.contentView = container
            win.contentView = glass
        } else {
            // 舊系統回落：hudWindow 毛玻璃
            let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
            bg.material = .hudWindow; bg.state = .active; bg.wantsLayer = true; bg.layer?.cornerRadius = style.cornerRadius
            bg.addSubview(label)
            win.contentView = bg
        }
        win.orderFront(nil)
        storeToastPanel(win, for: slot)
        guard let duration else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.3; win.animator().alphaValue = 0 }) {
                win.orderOut(nil)
                if self?.toastPanel(for: slot) === win { self?.storeToastPanel(nil, for: slot) }
            }
        }
    }

    /// 中央模式提示使用的字體／間距；任務狀態沿用同一視覺語言。
    private var centeredStyle: Style {
        Style(
            font: labelFont(size: YabomishPrefs.toastFontSize),
            horizontalPadding: 32, minWidth: 56, verticalPadding: 20,
            vertical: .centered, cornerRadius: 12, labelYOffset: 10
        )
    }

    func showModeToast(_ text: String) {
        showToast(text, style: centeredStyle, duration: 0.6, slot: .mode)
    }

    /// 非同步剪貼簿動作的進度／結果提示（`duration == nil` 表示持續顯示，
    /// 直到下一次 `showStatusToast` 或 `dismissStatusToast` 取代）。
    func showStatusToast(_ text: String, duration: Double? = nil) {
        showToast(text, style: centeredStyle, duration: duration, slot: .status)
    }

    func dismissStatusToast() {
        statusWindow?.orderOut(nil)
        statusWindow = nil
    }

    func showCodeHintToast(_ text: String, duration: Double = 1.2) {
        showToast(text, style: Style(
            font: .systemFont(ofSize: 14, weight: .regular),
            horizontalPadding: 24, minWidth: 0, verticalPadding: 12,
            vertical: .fixedOffset(60), cornerRadius: 8, labelYOffset: 4
        ), duration: duration, slot: .codeHint)
    }
}
