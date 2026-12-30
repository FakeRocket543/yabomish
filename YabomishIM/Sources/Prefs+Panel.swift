import Foundation
import Cocoa

// 輸入／候選窗／提示窗（toast）相關偏好。
extension YabomishPrefs {
    /// Auto-commit when single candidate and code cannot extend further
    static var autoCommit: Bool {
        get { snapshotValue(\.autoCommit) }
        set {
            defaults.set(newValue, forKey: "autoCommit")
            refreshSnapshot()
        }
    }

    /// Candidate panel position: "cursor" (near input) or "fixed" (screen bottom-center)
    static var panelPosition: String {
        get { snapshotValue(\.panelPosition) }
        set {
            defaults.set(newValue, forKey: "panelPosition")
            refreshSnapshot()
        }
    }

    /// Cursor mode layout: when true, display candidates horizontally instead of vertically
    static var cursorHorizontal: Bool {
        get { snapshotValue(\.cursorHorizontal) }
        set {
            defaults.set(newValue, forKey: "cursorHorizontal")
            refreshSnapshot()
        }
    }

    // MARK: - Fixed-mode panel settings

    /// Horizontal alignment: "center", "left", "right"
    static var fixedAlignment: String {
        get { snapshotValue(\.fixedAlignment) }
        set {
            defaults.set(newValue, forKey: "fixedAlignment")
            refreshSnapshot()
        }
    }

    /// Panel opacity 0.3–1.0
    static var fixedAlpha: CGFloat {
        get { snapshotValue(\.fixedAlpha) }
        set {
            defaults.set(Double(newValue), forKey: "fixedAlpha")
            refreshSnapshot()
        }
    }

    /// Y offset above Dock (points)
    static var fixedYOffset: CGFloat {
        get { snapshotValue(\.fixedYOffset) }
        set {
            defaults.set(Double(newValue), forKey: "fixedYOffset")
            refreshSnapshot()
        }
    }

    /// 固定窗底部碰撞迴避:"off"不迴避/"raise"自動抬升(預設)/"followCursor"隨游標
    static var fixedAvoidance: String {
        get { snapshotValue(\.fixedAvoidance) }
        set {
            defaults.set(newValue, forKey: "fixedAvoidance")
            refreshSnapshot()
        }
    }

    /// 抬升迴避時窗底與輸入行頂的間隙(px)
    static var fixedAvoidanceGap: CGFloat {
        get { snapshotValue(\.fixedAvoidanceGap) }
        set {
            defaults.set(Double(newValue), forKey: "fixedAvoidanceGap")
            refreshSnapshot()
        }
    }

    // MARK: - Font size

    /// Candidate panel font size (cursor mode)
    static var fontSize: CGFloat {
        get { snapshotValue(\.fontSize) }
        set {
            defaults.set(Double(newValue), forKey: "fontSize")
            refreshSnapshot()
        }
    }

    /// Fixed-mode font size
    static var fixedFontSize: CGFloat {
        get { snapshotValue(\.fixedFontSize) }
        set {
            defaults.set(Double(newValue), forKey: "fixedFontSize")
            refreshSnapshot()
        }
    }

    // MARK: - Learning aids

    /// Show Boshiamy code after committing a character
    static var showCodeHint: Bool {
        get { snapshotValue(\.showCodeHint) }
        set {
            defaults.set(newValue, forKey: "showCodeHint")
            refreshSnapshot()
        }
    }

    /// 中文組字字碼顯示大小寫："lower"（預設 abc）／"upper"（ABC）；只影響顯示，不改查表。
    static var composingCodeCase: String {
        get { snapshotValue(\.composingCodeCase) }
        set {
            defaults.set(ComposingCodeDisplay.normalizedPref(newValue), forKey: "composingCodeCase")
            refreshSnapshot()
        }
    }

    // MARK: - Space thumb hint

    /// 拇指提示：顯示對側拇指該按 Space 的角落色點（預設關）
    static var spaceThumbHint: Bool {
        get { snapshotValue(\.spaceThumbHint) }
        set {
            defaults.set(newValue, forKey: "spaceThumbHint")
            refreshSnapshot()
        }
    }

    /// 拇指提示透明度 0.1–1.0（預設 0.35）
    static var spaceThumbHintOpacity: CGFloat {
        get { snapshotValue(\.spaceThumbHintOpacity) }
        set {
            defaults.set(Double(newValue), forKey: "spaceThumbHintOpacity")
            refreshSnapshot()
        }
    }

    /// 拇指提示色點直徑（pt，預設 8）
    static var spaceThumbHintSize: CGFloat {
        get { snapshotValue(\.spaceThumbHintSize) }
        set {
            defaults.set(Double(newValue), forKey: "spaceThumbHintSize")
            refreshSnapshot()
        }
    }

    /// 拇指提示顯示時機：「cursor」僅隨游標模式（預設）；「always」固定模式也顯示
    static var spaceThumbHintMode: String {
        get { snapshotValue(\.spaceThumbHintMode) }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintMode")
            refreshSnapshot()
        }
    }

    /// 左手拇指提示色（左下點），"#RRGGBB"
    static var spaceThumbHintLeftColor: String {
        get { snapshotValue(\.spaceThumbHintLeftColor) }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintLeftColor")
            refreshSnapshot()
        }
    }

    /// 右手拇指提示色（右下點），"#RRGGBB"
    static var spaceThumbHintRightColor: String {
        get { snapshotValue(\.spaceThumbHintRightColor) }
        set {
            defaults.set(newValue, forKey: "spaceThumbHintRightColor")
            refreshSnapshot()
        }
    }

    // MARK: - Mode toast

    /// Toast font size
    static var toastFontSize: CGFloat {
        get { snapshotValue(\.toastFontSize) }
        set {
            defaults.set(Double(newValue), forKey: "toastFontSize")
            refreshSnapshot()
        }
    }

    /// Toast 視窗透明度 0.3–1.0
    static var toastOpacity: CGFloat {
        get { snapshotValue(\.toastOpacity) }
        set {
            defaults.set(Double(newValue), forKey: "toastOpacity")
            refreshSnapshot()
        }
    }

    /// Toast 字體風格: "system" / "rounded" / "serif"
    static var toastFontStyle: String {
        get { snapshotValue(\.toastFontStyle) }
        set {
            defaults.set(newValue, forKey: "toastFontStyle")
            refreshSnapshot()
        }
    }

    /// 視覺效果等級: "full"（Liquid Glass）/ "none"（純色無效果）
    static var visualEffects: String {
        get { snapshotValue(\.visualEffects) }
        set {
            defaults.set(newValue, forKey: "visualEffects")
            refreshSnapshot()
        }
    }

    /// Toast 文字色（#RRGGBB hex）
    static var toastTextColor: String {
        get { snapshotValue(\.toastTextColor) }
        set {
            defaults.set(newValue, forKey: "toastTextColor")
            refreshSnapshot()
        }
    }

    /// Toast 文字描邊（字幕式外框，亮背景可讀）
    static var toastStroke: Bool {
        get { snapshotValue(\.toastStroke) }
        set {
            defaults.set(newValue, forKey: "toastStroke")
            refreshSnapshot()
        }
    }

    /// Toast 描邊色（#RRGGBB hex）
    static var toastStrokeColor: String {
        get { snapshotValue(\.toastStrokeColor) }
        set {
            defaults.set(newValue, forKey: "toastStrokeColor")
            refreshSnapshot()
        }
    }

    /// 描邊粗細（px），套用到 strokeWidth 時換算為字號百分比
    static var toastStrokeWidth: Double {
        get { snapshotValue(\.toastStrokeWidth) }
        set {
            defaults.set(newValue, forKey: "toastStrokeWidth")
            refreshSnapshot()
        }
    }

    /// 切換進 Yabomish 時顯示模式 toast
    static var showActivateToast: Bool {
        get { snapshotValue(\.showActivateToast) }
        set {
            defaults.set(newValue, forKey: "showActivateToast")
            refreshSnapshot()
        }
    }

    // MARK: - Appearance

    /// 介面外觀（候選字窗／提示窗）: "auto"（跟隨系統）/ "light" / "dark"
    static var appearanceMode: String {
        get { snapshotValue(\.appearanceMode) }
        set {
            defaults.set(newValue, forKey: "appearanceMode")
            refreshSnapshot()
        }
    }

    /// 浮動視窗套用的 NSAppearance；nil = 跟隨系統
    static var resolvedAppearance: NSAppearance? {
        switch appearanceMode {
        case "light": return NSAppearance(named: .aqua)
        case "dark":  return NSAppearance(named: .darkAqua)
        default:      return nil
        }
    }
}
