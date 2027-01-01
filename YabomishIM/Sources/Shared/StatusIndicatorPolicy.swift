import Foundation
import CoreGraphics

/// Optional persistent Chinese/English mode indicator (issue #50 / #51).
///
/// This is a **Yabomish-internal mode** indicator, not the macOS Input Source
/// menu bar icon. The system menu bar icon always represents the whole
/// Yabomish Input Source and cannot be changed per internal mode.
///
/// Pure policy lives in Shared so both the IM and the settings app (and the
/// headless test runner) use the same normalization, labels, and geometry.
enum ModeIndicatorPolicy {
    static let off = "off"
    static let menubar = "menubar"
    static let floating = "floating"
    static let both = "both"
    static let allStyles = [off, menubar, floating, both]

    static let floatingMargin: CGFloat = 16
    static let floatingMinWidth: CGFloat = 68
    static let floatingHeight: CGFloat = 32
    static let idleDelay: TimeInterval = 4.0
    static let activeAlpha: CGFloat = 1.0
    static let idleAlpha: CGFloat = 0.35
    static let floatingFontSizeMin: CGFloat = 10
    static let floatingFontSizeMax: CGFloat = 24
    static let floatingFontSizeDefault: CGFloat = 13
    static let floatingBgOpacityMin: CGFloat = 0.3
    static let floatingBgOpacityMax: CGFloat = 1.0
    static let floatingBgOpacityDefault: CGFloat = 0.85

    static func normalizedFloatingFontSize(_ raw: CGFloat) -> CGFloat {
        min(max(raw, floatingFontSizeMin), floatingFontSizeMax)
    }

    static func normalizedFloatingBgOpacity(_ raw: CGFloat) -> CGFloat {
        min(max(raw, floatingBgOpacityMin), floatingBgOpacityMax)
    }

    /// Unknown/legacy values always fall back to the default off.
    static func normalizedStyle(_ raw: String?) -> String {
        guard let raw, allStyles.contains(raw) else { return off }
        return raw
    }

    /// Combine the two independent switches into the persisted style value.
    static func combinedStyle(menubar: Bool, floating: Bool) -> String {
        switch (menubar, floating) {
        case (true, true): return ModeIndicatorPolicy.both
        case (true, false): return ModeIndicatorPolicy.menubar
        case (false, true): return ModeIndicatorPolicy.floating
        case (false, false): return ModeIndicatorPolicy.off
        }
    }

    static func showsMenubar(style: String) -> Bool {
        let s = normalizedStyle(style)
        return s == menubar || s == both
    }

    static func showsFloating(style: String) -> Bool {
        let s = normalizedStyle(style)
        return s == floating || s == both
    }

    static func shouldShow(style: String, yabomishSelected: Bool) -> Bool {
        normalizedStyle(style) != off && yabomishSelected
    }

    /// 常駐指示器一律使用品牌炸蝦標，不以文字顯示「中／英／蝦」。
    /// 彩色＝中文模式；單色 template（跟隨選單列深淺）＝英文模式。
    static func indicatorUsesTemplateIcon(english: Bool) -> Bool {
        english
    }

    /// 全型模式時在指示器旁顯示「全」；半形維持原圖示，不加多餘視覺。
    static func fullWidthBadge(fullWidth: Bool) -> String {
        fullWidth ? "全" : ""
    }

    /// 浮動指示器整體（含背景、留白與「全」badge）隨字體級距等比放大；
    /// 小於等於預設 13pt 時維持原本最小點擊尺寸 68×32。
    static func floatingSize(iconSize rawIconSize: CGFloat, fullWidth: Bool) -> CGSize {
        let iconSize = normalizedFloatingFontSize(rawIconSize)
        let scale = max(1, iconSize / floatingFontSizeDefault)
        let width = max(iconSize + 24, ceil(floatingMinWidth * scale))
            + (fullWidth ? ceil(24 * scale) : 0)
        let height = max(iconSize + 8, ceil(floatingHeight * scale))
        return CGSize(width: width, height: height)
    }

    static func indicatorAccessibilityLabel(english: Bool, fullWidth: Bool = false) -> String {
        "Yabomish 模式：\(english ? "英文" : "中文")・\(fullWidth ? "全型" : "半形")"
    }

    static func menubarTooltip(english: Bool, fullWidth: Bool = false) -> String {
        "Yabomish 模式：\(english ? "英文" : "中文")・\(fullWidth ? "全型" : "半形")（點擊切換中文／英文）"
    }

    static func floatingTooltip(english: Bool, fullWidth: Bool = false) -> String {
        "Yabomish 模式：\(english ? "英文" : "中文")・\(fullWidth ? "全型" : "半形")（點擊切換中文／英文；拖曳可移動；右鍵可重設或關閉）"
    }

    /// TIS current input source ID may be the base bundle id or an input mode
    /// id such as `…YabomishIM.English`; an unrelated source (ABC, another IM)
    /// must not match a prefix-only accident.
    static func isYabomishInputSourceID(_ id: String?, bundleID: String) -> Bool {
        guard let id, !bundleID.isEmpty else { return false }
        return id == bundleID || id.hasPrefix(bundleID + ".")
    }

    /// Default position: bottom-right inside the screen's visible frame (above
    /// the Dock and below the menu bar), leaving a small margin.
    static func defaultFloatingOrigin(size: CGSize, visibleFrame: CGRect,
                                      margin: CGFloat = floatingMargin) -> CGPoint {
        clampFloatingOrigin(CGPoint(x: visibleFrame.maxX - size.width - margin,
                                    y: visibleFrame.minY + margin),
                            size: size, visibleFrame: visibleFrame, margin: margin)
    }

    /// Keep the pill fully inside the visible frame with a margin. When the
    /// screen is smaller than the pill, pin to the top-left margin instead of
    /// letting min > max invert.
    static func clampFloatingOrigin(_ origin: CGPoint, size: CGSize,
                                    visibleFrame: CGRect, margin: CGFloat = floatingMargin) -> CGPoint {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - margin - size.width)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - margin - size.height)
        return CGPoint(x: min(max(origin.x, minX), maxX),
                       y: min(max(origin.y, minY), maxY))
    }
}
