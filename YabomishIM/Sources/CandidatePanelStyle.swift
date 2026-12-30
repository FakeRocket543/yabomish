import Cocoa

/// 候選窗字體／陰影／背景快取與共用解析。
/// 靜態樣式層：不持有面板狀態，只依偏好回傳快取元件。
enum CandidatePanelStyle {
    // MARK: - Font & attribute caches

    private static var fontCache: [CGFloat: NSFont] = [:]
    private static var monoFontCache: [CGFloat: NSFont] = [:]
    private static var styledFontCache: [String: NSFont] = [:]

    static let hcShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = .black.withAlphaComponent(0.6)
        s.shadowBlurRadius = 2
        s.shadowOffset = NSSize(width: 0, height: -1)
        return s
    }()

    static func cachedFont(size: CGFloat) -> NSFont {
        if let f = fontCache[size] { return f }
        let f = NSFont.systemFont(ofSize: size)
        fontCache[size] = f
        return f
    }

    static func cachedMonoFont(size: CGFloat) -> NSFont {
        if let f = monoFontCache[size] { return f }
        let f = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        monoFontCache[size] = f
        return f
    }

    /// 個性化字體（toastFontStyle 驅動）——圓體/明體/黑體；style=="system" 不該走到這裡
    static func cachedStyledFont(style: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = "\(style)|\(size)|\(weight.rawValue)"
        if let f = styledFontCache[key] { return f }
        let f = TextStyle.font(style: style, size: size, weight: weight)
        styledFontCache[key] = f
        return f
    }

    private static var namedFontCache: [String: NSFont] = [:]
    /// 指名字體快取（英文候選字型開放）；字體名不存在時回落系統字，不炸面板。
    static func cachedNamedFont(name: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = "\(name)|\(size)|\(weight.rawValue)"
        if let f = namedFontCache[key] { return f }
        let f: NSFont
        if let named = NSFont(name: name, size: size) {
            f = weight == .bold ? NSFontManager.shared.convert(named, toHaveTrait: .boldFontMask) : named
        } else {
            f = weight == .bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        }
        namedFontCache[key] = f
        return f
    }

    /// 使用者明確設過字色才回傳自訂色；否則 nil（走 .labelColor 深淺自適應）。
    /// 預設值 "#FFFFFF" 是 HUD 深色底專用色，直接套用到候選窗會在淺色模式隱形。
    static func candidateTextColor() -> NSColor? {
        guard YabomishPrefs.defaults.object(forKey: "toastTextColor") != nil else { return nil }
        return TextStyle.color(YabomishPrefs.toastTextColor, fallback: .labelColor)
    }

    // MARK: - Backdrop

    /// 依 (模式, visualEffects) 建立背景層：
    /// none→純色不透明、full+macOS26→玻璃、其餘→原材質。
    static func makeBackdrop(fixed: Bool) -> NSView {
        if YabomishPrefs.visualEffects == "none" {
            let v = FlatBackdropView()
            v.radius = fixed ? 8 : 6
            return v
        } else if #available(macOS 26.0, *), YabomishPrefs.visualEffects == "full" {
            let g = NSGlassEffectView()
            g.cornerRadius = fixed ? 8 : 6
            return g
        } else {
            let v = NSVisualEffectView()
            v.material = fixed ? .hudWindow : .popover
            v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = fixed ? 8 : 6
            return v
        }
    }
}

// MARK: - English style resolution

extension CandidatePanel {
    /// 英文覆寫生效條件：內容是英文 且 使用者解鎖中英樣式。
    var englishStyleOn: Bool {
        englishContentActive && !YabomishPrefs.englishStyleLinked
    }

    /// 字體覆寫：英文覆寫且 engFontName 非空 → 指名字體；否則回傳 base（原 toastFontStyle 邏輯產物）。
    func applyingEnglishFont(base: NSFont, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        guard englishStyleOn, !YabomishPrefs.engFontName.isEmpty else { return base }
        return CandidatePanelStyle.cachedNamedFont(name: YabomishPrefs.engFontName, size: size, weight: weight)
    }

    /// 字色解析：英文覆寫且 engTextColor 非空 → 該色；否則沿用中文候選色邏輯（含未設色回 nil 自適應）。
    func resolveTextColor() -> NSColor? {
        if englishStyleOn, !YabomishPrefs.engTextColor.isEmpty {
            return TextStyle.color(YabomishPrefs.engTextColor, fallback: .labelColor)
        }
        return CandidatePanelStyle.candidateTextColor()
    }
}
